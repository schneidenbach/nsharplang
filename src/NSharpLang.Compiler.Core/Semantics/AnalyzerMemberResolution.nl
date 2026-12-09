namespace NSharpLang.Compiler

import System
import System.Collections.Generic
import System.Reflection
import NSharpLang.Compiler.Ast


// WHAT A MEMBER NAME RESOLVES TO ON A TYPE — the analyzer's whole member surface.
//
// `ResolveMember` is the dispatcher: it strips the spellings that are not shapes (oblivious, by-ref,
// alias), answers the shapes that have a closed member set of their own (nullable, SoA row, SoA
// table, tuple, enum, anonymous union, union, newtype, array), converts everything the CLR can
// answer for into a reflection type and asks metadata, asks the declaration context for a declared
// shape's members, and falls through to the extension surface. Every answer is a value: this owner
// reports NO diagnostic, records nothing into the semantic model, and re-enters no walk.
//
// THE RECEIVER THE EXTENSION SURFACE SEES IS THE ONE THE CALLER WROTE, NOT THE ONE RESOLUTION
// ARRIVED AT. `extensionReceiverType` is captured immediately after alias resolution and before any
// conversion to a reflection type or generic definition, so a source shape that was converted to
// CLR metadata for the metadata probe still offers the extensions declared against the SOURCE
// spelling. The two arms that deliberately pass the converted type instead are the anonymous-union
// arm and nothing else.
//
// THE CONTAINING TYPE NAME CROSSES AS A PARAMETER. `Analyzer`'s `_currentTypeName` is a plain
// mutable field reassigned every time the walk enters or leaves a type, so it is read at the call
// and threaded through to the extension surface rather than held here.
class AnalyzerMemberResolution {
    functionTypeFactory: AnalyzerFunctionTypeFactory
    declarationContext: AnalyzerDeclarationContext
    typeSubstitution: AnalyzerTypeSubstitution
    typeResolver: AnalyzerTypeResolver
    clrTypeConversion: AnalyzerClrTypeConversion
    extensionMethodResolution: AnalyzerExtensionMethodResolution
    usingNamespaces: List<string>

    // THE FRIEND GRANTS OF THE COMPILATION BEING ANALYSED, or null for an owner built without a
    // project behind it. A null instance grants nothing, which is what every existing caller and
    // every unit test that builds this owner directly already saw.
    friendGrants: InternalsVisibleToGrants?

    // THE AMBIENT SLOT THAT SAYS AN EVENT IS BEING NAMED AS AN `on` / `off` TARGET, or null for an
    // owner built without an analyzer around it (which is every planner unit test). Only the event
    // arm below reads it; see `AllowsEventReference`.
    ambient: AnalyzerAmbientContext?

    constructor(functionTypes: AnalyzerFunctionTypeFactory, declarations: AnalyzerDeclarationContext, substitution: AnalyzerTypeSubstitution, types: AnalyzerTypeResolver, clrConversion: AnalyzerClrTypeConversion, extensions: AnalyzerExtensionMethodResolution, importedNamespaces: List<string>) {
        functionTypeFactory = functionTypes
        declarationContext = declarations
        typeSubstitution = substitution
        typeResolver = types
        clrTypeConversion = clrConversion
        extensionMethodResolution = extensions
        usingNamespaces = importedNamespaces
        friendGrants = null
        ambient = null
    }

    func SetFriendGrants(grants: InternalsVisibleToGrants?) {
        friendGrants = grants
    }

    func SetAmbient(context: AnalyzerAmbientContext?) {
        ambient = context
    }

    // The diagnostic names the declaration that owns a bare member, including a base type's
    // declaration rather than merely repeating the type where the ambiguous use appears.
    func MemberDeclarationOwnerName(owner: TypeInfo, memberName: string): string {
        selection := new AnalyzerMemberSelection()
        if declarationContext.TryFindMember(owner, memberName, out selection) {
            sourceTypeName := AnalyzerDeclarationContext.TypeName(selection.Owner) ?? ""
            if sourceTypeName.Length > 0 {
                namespaceName := declarationContext.NamespaceForFile(selection.FilePath)
                return namespaceName == null || namespaceName.Length == 0 ? sourceTypeName : namespaceName + "." + sourceTypeName
            }
        }

        fallback := AnalyzerDeclarationContext.TypeName(owner) ?? ""
        runtimeOwner := clrTypeConversion.TryConvertTypeInfoToClrType(owner)
        if runtimeOwner == null {
            runtimeOwner = clrTypeConversion.TryConvertTypeInfoToClrTypeForBinding(owner)
        }
        if runtimeOwner != null {
            try {
                flags := BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Instance | BindingFlags.Static | BindingFlags.FlattenHierarchy
                for declaredMember in runtimeOwner.GetMember(memberName, flags) {
                    if declaredMember.DeclaringType != null {
                        return declaredMember.DeclaringType.FullName ?? declaredMember.DeclaringType.Name
                    }
                }
            } catch {
                if fallback.Length > 0 {
                    return fallback
                }
                return owner.ToString() ?? ""
            }
        }

        if fallback.Length > 0 {
            return fallback
        }
        return owner.ToString() ?? ""
    }

    // Static members need a type receiver in the offered repair; `this.Name` only names an
    // instance member. Source declarations are cheaper and more exact than reflection, and the
    // metadata arm covers members inherited from referenced base types.
    func MemberIsStatic(owner: TypeInfo, memberName: string): bool {
        selection := new AnalyzerMemberSelection()
        if declarationContext.TryFindMember(owner, memberName, out selection) {
            member := selection.Member
            if member != null {
                return member.IsStatic
            }
        }

        runtimeOwner := clrTypeConversion.TryConvertTypeInfoToClrType(owner)
        if runtimeOwner == null {
            runtimeOwner = clrTypeConversion.TryConvertTypeInfoToClrTypeForBinding(owner)
        }
        if runtimeOwner == null {
            return false
        }

        try {
            flags := BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Instance | BindingFlags.Static | BindingFlags.FlattenHierarchy
            for reflectedMember in runtimeOwner.GetMember(memberName, flags) {
                method := reflectedMember as MethodInfo
                if method != null {
                    return method.IsStatic
                }
                field := reflectedMember as FieldInfo
                if field != null {
                    return field.IsStatic
                }
                property := reflectedMember as PropertyInfo
                if property != null {
                    accessors := property.GetAccessors(true)
                    if accessors.Length > 0 {
                        return accessors[0].IsStatic
                    }
                }
                eventInfo := reflectedMember as EventInfo
                if eventInfo != null {
                    addMethod := eventInfo.GetAddMethod(true)
                    if addMethod != null {
                        return addMethod.IsStatic
                    }
                }
            }
        } catch {
            return false
        }

        return false
    }

    // IS THIS NAME BEING READ AS AN EVENT? `on`/`off` open this slot around their target expression,
    // and `AnalyzerExpressionTail` already reads the same flag to decide whether an event reaching a
    // value position is a mistake. An owner with no ambient behind it answers no, which is the
    // reading every other position gets.
    func AllowsEventReference(): bool {
        context := ambient
        return context != null && context.AllowEventReference
    }

    // WHAT A MEMBER NAME RESOLVES TO, read as a VALUE. Every caller that is not the callee of a call
    // asks this question.
    func ResolveMember(objectType: TypeInfo, memberName: string, includeStaticMembers: bool, currentTypeName: string?): TypeInfo {
        return ResolveMember(objectType, memberName, includeStaticMembers, currentTypeName, false, false, 0)
    }

    func ResolveMember(objectType: TypeInfo, memberName: string, includeStaticMembers: bool, currentTypeName: string?, invocationPosition: bool): TypeInfo {
        return ResolveMember(objectType, memberName, includeStaticMembers, currentTypeName, invocationPosition, false, 0)
    }

    // WHAT A MEMBER NAME RESOLVES TO. `unknown` is the "no such member" answer; every arm that can
    // answer does so by returning, so the order of the arms IS the resolution order.
    //
    // `invocationPosition` IS C#'s "must be invocable if member" RULE AND IT IS NOT AN OPTIMISATION.
    // When the name is the thing a call names, a member whose value cannot be CALLED is not a
    // candidate at all and must not hide the method or the extension that shares its name. That is
    // the whole reason `list.Count(predicate)` is a legal program: `List<T>.Count` is an `int`
    // property, `Enumerable.Count<TSource>` is an extension, and only the second one is invocable.
    // Every arm that answers with a VALUE asks the question; the arms that answer with a method
    // group, a signature or a shape are invocable by construction and do not.
    // `inheritedProtectedAccess` IS THE PROTECTED RULE'S RECEIVER HALF, ANSWERED BY THE CALLER.
    //
    // A `protected` member of an EXTERNAL base — `Collection<T>.Items`, `KeyedCollection<K,V>.SetItem`
    // — is a member of every type that derives from it, and a source type that does derive may read
    // it through `this`, through a bare name and through `base`. Metadata resolution asked for
    // `BindingFlags.Public` only, so all three answered "no such member" (NL303/NL412) on a member
    // the CLR would have let the derived type reach.
    //
    // The caller answers because only the caller knows where the access was WRITTEN: the receiver's
    // type has to be the accessing type or derived from it (C# §7.5.4), and `base.` is its own case.
    // `MemberAccessibility` then decides which non-public levels that admits — `family` and its two
    // combinations, never `private`, and never `assembly`, because the member lives in another
    // assembly and N# models no `InternalsVisibleTo`.
    func ResolveMember(objectType: TypeInfo, memberName: string, includeStaticMembers: bool, currentTypeName: string?, invocationPosition: bool, inheritedProtectedAccess: bool): TypeInfo {
        return ResolveMemberCore(objectType, memberName, includeStaticMembers, currentTypeName, invocationPosition, inheritedProtectedAccess, true, 0, null)
    }

    // The await-pattern binder first asks whether an instance invocation binds, then consults the
    // ordinary extension resolver only when it does not. Keeping this entry on the same member
    // lookup implementation prevents the first pass from accidentally folding an extension group
    // into the instance method group before ordinary overload resolution has run.
    func ResolveMemberWithoutExtensionFallback(objectType: TypeInfo, memberName: string, includeStaticMembers: bool, currentTypeName: string?, invocationPosition: bool): TypeInfo {
        return ResolveMemberCore(objectType, memberName, includeStaticMembers, currentTypeName, invocationPosition, false, false, 0, null)
    }

    // An explicit generic invocation filters each source type's declared method group by arity before
    // deciding whether that declaration hides the inherited group. Zero means that no explicit
    // arity was supplied and keeps the ordinary member read unchanged.
    func ResolveMember(objectType: TypeInfo, memberName: string, includeStaticMembers: bool, currentTypeName: string?, invocationPosition: bool, inheritedProtectedAccess: bool, writtenTypeArgumentCount: int): TypeInfo {
        return ResolveMemberCore(objectType, memberName, includeStaticMembers, currentTypeName, invocationPosition, inheritedProtectedAccess, true, writtenTypeArgumentCount, null)
    }

    // Search inherited members before selecting extensions on the original receiver.
    private func ResolveMemberCore(objectType: TypeInfo, memberName: string, includeStaticMembers: bool, currentTypeName: string?, invocationPosition: bool, inheritedProtectedAccess: bool, allowExtensionFallback: bool, writtenTypeArgumentCount: int, visited: HashSet<object>?): TypeInfo {
        current: TypeInfo = objectType

        oblivious := current as ObliviousTypeInfo
        if oblivious != null {
            current = oblivious.InnerType
        }

        byRef := current as ByRefTypeInfo
        if byRef != null {
            current = byRef.InnerType
        }

        current = declarationContext.ResolveDeclaredAlias(current)
        extensionReceiverType := current
        sourceGenericSubstitution: Dictionary<string, TypeInfo>? = null

        nullable := current as NullableTypeInfo
        if nullable != null {
            if memberName == "HasValue" {
                return BuiltInTypes.Bool
            }
            if memberName == "Value" {
                return nullable.InnerType
            }
        }

        // A ROW IS A VIEW OVER THE TABLE'S COLUMNS AND NOTHING ELSE. A column read through the
        // table's own type carries that table's substitution; a row whose table is not registered
        // falls back to the plain resolution of the written column type.
        soaRowType := current as SoaRowTypeInfo
        if soaRowType != null {
            rowColumn := TryGetSoaColumn(soaRowType.Declaration, memberName)
            if rowColumn != null {
                soaOwner := new SoaRecordTypeInfo(soaRowType.Declaration)
                if declarationContext.TryGetSoaType(soaRowType.Declaration, out soaOwner) {
                    return typeSubstitution.ResolveTypeForSourceOwner(rowColumn.Type, soaOwner, null)
                }

                return typeResolver.ResolveType(rowColumn.Type)
            }

            return BuiltInTypes.Unknown
        }

        // A TABLE'S INSTANCE SURFACE IS ITS COLUMNS-AS-ARRAYS PLUS THE INTRINSICS; ITS STATIC
        // SURFACE IS `wrap` AND NOTHING ELSE.
        soaRecordType := current as SoaRecordTypeInfo
        if soaRecordType != null {
            if !includeStaticMembers {
                columnInfo := TryGetSoaColumn(soaRecordType.Declaration, memberName)
                if columnInfo != null {
                    return new ArrayTypeInfo(typeSubstitution.ResolveTypeForSourceOwner(columnInfo.Type, soaRecordType, null))
                }

                if memberName == "length" || memberName == "capacity" {
                    return BuiltInTypes.Int
                }
                if memberName == "add" {
                    return CreateParameterlessIntrinsic("add", BuiltInTypes.Int)
                }
                if memberName == "clear" {
                    return CreateParameterlessIntrinsic("clear", BuiltInTypes.Void)
                }
                if memberName == "ensureCapacity" {
                    return CreateSoaIntrinsicWithParameter("ensureCapacity", BuiltInTypes.Void, "capacity", BuiltInTypes.Int)
                }
                if memberName == "copyRow" {
                    return CreateSoaIntrinsicWithTwoParameters("copyRow", BuiltInTypes.Void, "from", BuiltInTypes.Int, "to", BuiltInTypes.Int)
                }

                return BuiltInTypes.Unknown
            }

            if memberName == "wrap" {
                wrapParameterNames := new List<string>()
                wrapParameterTypes := new List<TypeInfo>()
                wrapColumns := soaRecordType.Declaration.Columns
                for wrapColumn in wrapColumns {
                    wrapParameterNames.Add(wrapColumn.Name)
                    wrapParameterTypes.Add(new ArrayTypeInfo(typeSubstitution.ResolveTypeForSourceOwner(wrapColumn.Type, soaRecordType, null)))
                }

                wrapParameterNames.Add("length")
                wrapParameterTypes.Add(BuiltInTypes.Int)

                wrapType := new FunctionTypeInfo()
                wrapType.SyntheticName = "wrap"
                wrapType.ParameterNames = wrapParameterNames
                wrapType.ParameterTypes = wrapParameterTypes
                wrapType.ReturnType = soaRecordType
                return wrapType
            }

            return BuiltInTypes.Unknown
        }

        // A BUILT-IN SIMPLE TYPE HAS A CLR TYPE BEHIND IT, and member access on a literal or a
        // primitive resolves against that type's metadata. `null`, `never` and `void` have no
        // members and `unknown` must stay unknown, so all four are excluded by name.
        simpleType := current as SimpleTypeInfo
        if simpleType != null && !BuiltInTypes.IsUnknown(current) && BuiltInTypes.IsNot(current, BuiltInTypes.Null) && BuiltInTypes.IsNot(current, BuiltInTypes.Never) && BuiltInTypes.IsNot(current, BuiltInTypes.Void) {
            simpleClrType := clrTypeConversion.TryConvertTypeInfoToClrType(current)
            if simpleClrType != null {
                current = new ReflectionTypeInfo(simpleClrType)
            }
        }

        // A CONSTRUCTED SOURCE GENERIC RESOLVES AGAINST ITS DEFINITION UNDER A SUBSTITUTION. A
        // constructed EXTERNAL generic does not: its definition is a reflection type, and metadata
        // answers for it directly in the reflection arm below.
        handledAsSourceGeneric := false
        sourceGeneric := current as GenericTypeInfo
        if sourceGeneric != null {
            genericDefinition := typeSubstitution.ResolveGenericDefinition(sourceGeneric)
            if genericDefinition != null {
                definitionAsReflection := genericDefinition as ReflectionTypeInfo
                if definitionAsReflection == null {
                    sourceGenericSubstitution = declarationContext.CreateGenericSubstitution(genericDefinition, sourceGeneric.TypeArguments)
                    current = genericDefinition
                    handledAsSourceGeneric = true
                }
            }
        }

        if !handledAsSourceGeneric {
            if !includeStaticMembers {
                arrayExtensionMemberType: TypeInfo = BuiltInTypes.Unknown
                if declarationContext.TryResolveKnownArrayExtensionMember(current, memberName, usingNamespaces.Contains("System"), out arrayExtensionMemberType) && AnswersInPosition(arrayExtensionMemberType, invocationPosition) {
                    return arrayExtensionMemberType
                }

                structuralMemberType: TypeInfo = BuiltInTypes.Unknown
                if declarationContext.TryResolveKnownGenericStructuralMember(current, memberName, out structuralMemberType) && AnswersInPosition(structuralMemberType, invocationPosition) {
                    return structuralMemberType
                }
            }

            genericCandidate := current as GenericTypeInfo
            arrayCandidate := current as ArrayTypeInfo
            if genericCandidate != null || arrayCandidate != null {
                convertedClrType := clrTypeConversion.TryConvertTypeInfoToClrType(current)
                if convertedClrType != null {
                    // A MEMBER DECLARED WITH ONE OF THE INSTANTIATION'S OWN TYPE PARAMETERS IS
                    // ANSWERED FROM THE SPELLING, NOT FROM THE CLOSED CLR TYPE. `Lazy<string?>` and
                    // `Lazy<string>` are the SAME CLR type — the argument's `?` lives in the source
                    // spelling and nowhere in metadata — so reading `Value` off the closed type
                    // answers `string` for both. Read it off the DEFINITION instead, where the
                    // position is still `T`, and let the spelled arguments substitute.
                    spelledMemberType: TypeInfo = BuiltInTypes.Unknown
                    if genericCandidate != null && TryResolveSpelledTypeParameterMember(convertedClrType, genericCandidate, memberName, includeStaticMembers, out spelledMemberType) {
                        return spelledMemberType
                    }

                    current = new ReflectionTypeInfo(convertedClrType)
                } else {
                    // Only a SURROGATE CLR type exists. Metadata may still answer for a property or
                    // a field, but the method arm is deliberately not reached through it.
                    //
                    // AN OPEN TYPE PARAMETER IN AN ARGUMENT SLOT IS THE SAME CASE. `List<U>` inside
                    // `func FirstOf<U>` or `class Mid<U>: List<U>` has no CLR handle for `U` either,
                    // and without this second door every member of it answered `unknown` — which the
                    // lenient unknown-member path let through untyped. The arms below already read
                    // off the open definition and substitute the SPELLED arguments, so `ToArray()`
                    // comes back `U[]` and `Count` comes back `int` without `U` ever needing a handle.
                    bindingClrType := clrTypeConversion.TryConvertTypeInfoToClrTypeForBinding(current)
                    if bindingClrType == null {
                        bindingClrType = clrTypeConversion.TryConvertOpenInstantiationForBinding(current)
                    }

                    if bindingClrType != null {
                        // THE SURROGATE IS A BINDING DEVICE, NOT AN ANSWER. `Comparer<Item>` binds
                        // as `Comparer<object>` because `Item` has no CLR handle while it is being
                        // emitted, and reading `Default` off that instantiation would answer
                        // `Comparer<object?>` — a type nothing in this compilation can be assigned
                        // to. Read the member off the OPEN DEFINITION instead and substitute the
                        // SPELLED arguments by position, so the answer names `Item` again.
                        surrogateMemberType: TypeInfo = BuiltInTypes.Unknown
                        if genericCandidate != null && TryResolveConstructedGenericPropertyOrField(bindingClrType, genericCandidate, memberName, includeStaticMembers, out surrogateMemberType) && AnswersInPosition(surrogateMemberType, invocationPosition) {
                            return surrogateMemberType
                        }

                        bindingMemberType: TypeInfo = BuiltInTypes.Unknown
                        if TryResolveReflectionPropertyOrField(bindingClrType, memberName, includeStaticMembers, inheritedProtectedAccess, friendGrants, out bindingMemberType) && AnswersInPosition(bindingMemberType, invocationPosition) {
                            return bindingMemberType
                        }

                        // A METHOD IS NOT A MEMBER READ, AND THAT IS WHY IT CAN COME THROUGH THE
                        // SURROGATE. The objection above is about the ANSWER's type: reading
                        // `Comparer<Item>.Default` off `Comparer<object>` would hand back
                        // `Comparer<object?>`. A method group is not an answer — it is a set of
                        // candidates the reflected binder then closes, and that binder already
                        // rebuilds every signature position from the SPELLED receiver through
                        // `TryPopulateReceiverGenericTypeBindings`, so `Dictionary<string, Info>`'s
                        // `TryGetValue` comes back with `out Info` and not with `out object`.
                        //
                        // Without this arm the call's callee typed as `unknown` and the call was not
                        // checked at all: no argument conversion, no arity, and — the census site —
                        // no `[MaybeNullWhen(false)]`, so `if map.TryGetValue(k, out v)` left `v`
                        // maybe-null in the branch where the BCL guarantees it is present.
                        bindingMethodGroup: TypeInfo = BuiltInTypes.Unknown
                        if TryResolveReflectionMethodGroup(bindingClrType, memberName, includeStaticMembers, true, inheritedProtectedAccess, friendGrants, out bindingMethodGroup) {
                            // This surrogate path returns before the ordinary reflection member
                            // path below. Apply the same interface/object signature merge here so
                            // a method group declared on a surrogate interface does not hide an
                            // unrelated `object` overload.
                            surrogateInterfaceGroup := bindingMethodGroup as ReflectionMethodGroupInfo
                            if surrogateInterfaceGroup != null && bindingClrType.IsInterface && !includeStaticMembers {
                                joinedSurrogateMethods := JoinInterfaceObjectMethods(memberName, surrogateInterfaceGroup.Methods)
                                if joinedSurrogateMethods.Length != surrogateInterfaceGroup.Methods.Length {
                                    return new ReflectionMethodGroupInfo(joinedSurrogateMethods, surrogateInterfaceGroup.Methods[0].Name + "(...)", true)
                                }
                            }

                            return bindingMethodGroup
                        }

                        // `object`'s members are an interface-typed value's too, whatever its
                        // arguments are closed over.
                        if bindingClrType.IsInterface && !includeStaticMembers {
                            surrogateObjectMethods := JoinInterfaceObjectMethods(memberName, new MethodInfo[](0))
                            if surrogateObjectMethods.Length > 0 {
                                return new ReflectionMethodGroupInfo(surrogateObjectMethods, surrogateObjectMethods[0].Name + "(...)", true)
                            }
                        }
                    }
                }
            }
        }

        // METADATA'S OWN ANSWER. Interface members first — an interface's inherited members are not
        // on the type itself — then property/field/event, then the method GROUP, because overload
        // resolution happens later and a single name may name several methods.
        reflectionType := current as ReflectionTypeInfo
        if reflectionType != null {
            clrType := reflectionType.Type
            memberFlags := GetReflectionMemberFlags(includeStaticMembers, inheritedProtectedAccess, FriendAdmits(friendGrants, clrType))

            interfaceMemberType: TypeInfo = BuiltInTypes.Unknown
            if declarationContext.TryResolveRuntimeInterfaceMethodMember(clrType, memberName, includeStaticMembers, out interfaceMemberType) {
                interfaceGroup := interfaceMemberType as ReflectionMethodGroupInfo
                if interfaceGroup != null && !includeStaticMembers {
                    joinedMethods := JoinInterfaceObjectMethods(memberName, interfaceGroup.Methods)
                    if joinedMethods.Length != interfaceGroup.Methods.Length {
                        return new ReflectionMethodGroupInfo(joinedMethods, interfaceGroup.Methods[0].Name + "(...)")
                    }
                }

                return interfaceMemberType
            }

            reflectedMemberType: TypeInfo = BuiltInTypes.Unknown
            if TryResolveReflectionPropertyOrField(clrType, memberName, includeStaticMembers, inheritedProtectedAccess, friendGrants, out reflectedMemberType) && AnswersInPosition(reflectedMemberType, invocationPosition) {
                return reflectedMemberType
            }

            reflectedMethods := AnalyzerReflectionMemberProbe.MethodsOrEmpty(clrType, memberFlags)
            matchingMethods := new List<MethodInfo>()
            for reflectedMethod in reflectedMethods {
                if reflectedMethod.Name == memberName && IsReachableReflectedMethod(reflectedMethod, inheritedProtectedAccess, friendGrants) {
                    matchingMethods.Add(reflectedMethod)
                }
            }

            if matchingMethods.Count > 0 {
                firstMatchingMethod := matchingMethods[0]
                return new ReflectionMethodGroupInfo(matchingMethods.ToArray(), firstMatchingMethod.Name + "(...)")
            }

            // AN INTERFACE-TYPED VALUE HAS `object`'S MEMBERS TOO (C# §12.5 member lookup: the base
            // types of an interface are its base interfaces and `object`). Metadata never lists them on
            // the interface, so `list.ToString()` missed here and was reported as NL303.
            if clrType.IsInterface && !includeStaticMembers {
                objectMethods := JoinInterfaceObjectMethods(memberName, new MethodInfo[](0))
                if objectMethods.Length > 0 {
                    return new ReflectionMethodGroupInfo(objectMethods, objectMethods[0].Name + "(...)")
                }
            }

            // A NESTED TYPE IS A STATIC MEMBER OF A REFLECTED OWNER, as it is of a declared one below.
            // Without this arm `JsonElement.ArrayEnumerator` resolved only when spelled from its
            // namespace (`System.Text.Json.JsonElement.ArrayEnumerator`, the qualified-name channel), and
            // the imported spelling reported NL303 "Member 'ArrayEnumerator' not found" — inside
            // `nameof(JsonElement.ArrayEnumerator.Current)` as anywhere else.
            if includeStaticMembers {
                reflectedNestedType: TypeInfo = BuiltInTypes.Unknown
                if declarationContext.TryResolveNestedType(reflectionType, memberName, false, out reflectedNestedType) {
                    return reflectedNestedType
                }
            }

            // Nothing on the metadata surface; the extension surface still sees the SOURCE receiver.
            if allowExtensionFallback {
                return extensionMethodResolution.TryResolveExtensionMethod(extensionReceiverType, memberName, currentTypeName)
            }
            return BuiltInTypes.Unknown
        }

        // A DECLARED SHAPE'S OWN MEMBERS. Value members before function members, then the primary
        // constructor's parameters (instance only), then nested types (static only), then the base
        // type, then the inherited `object` surface — and the base walk is a full re-resolution, so
        // a base class's own extension fall-through does NOT apply to a derived receiver.
        sourceShape := new AnalyzerSourceMemberShape()
        if declarationContext.TryGetSourceMemberShape(current, sourceGenericSubstitution, out sourceShape) {
            if visited != null && !visited.Add(sourceShape.Owner) {
                return BuiltInTypes.Unknown
            }
            // AN EVENT ANSWERS TWO DIFFERENT THINGS DEPENDING ON WHO IS ASKING, and it is asked before
            // the value members because the backing delegate carries the same name. Inside the
            // declaring type the name IS that delegate — which is what makes `Changed?.Invoke(...)`
            // and `Changed == null` ordinary reads there. Everywhere else it is the EVENT, a shape
            // with no value at all, so `on`/`off` bind it and every other use is reported rather than
            // silently reaching a private field.
            declaredEventHandler: TypeInfo = BuiltInTypes.Unknown
            if declarationContext.TryResolveDeclaredEventMember(sourceShape.Owner, sourceShape.DeclaredMembers, memberName, sourceGenericSubstitution, out declaredEventHandler) {
                // AN `abstract` EVENT IS THE ONE THAT HAS NO BACKING DELEGATE, so it stays an EVENT
                // even inside the type that declared it: there is no field for `Ping?.Invoke(...)` to
                // read. Without this the read bound to a delegate that was never emitted and the
                // backend declined with `emit.call.receiver` — an internal sentence for a source
                // mistake the reader can fix.
                //
                // …EXCEPT WHEN THE POSITION IS `on` / `off` ITSELF. `on this.Changed (sender, args)
                // => { … }` written inside the declaring type read the backing DELEGATE and was
                // refused with NL318 "`on` can only subscribe to a .NET event" — a sentence about a
                // member that IS an event, in the one type that can see its storage. Inside the
                // declaring type the name subscribes, exactly as it does everywhere else; C#'s
                // `this.E += h` there is the field combine and the two are the same operation, so
                // one reading serves both and an ABSTRACT event (which has no field at all) needs
                // no exception of its own.
                declaredEventIsAbstract := SourceEventFacts.IsAbstractDeclaredEvent(sourceShape.DeclaredMembers, memberName)
                if !declaredEventIsAbstract && !AllowsEventReference() && SourceEventFacts.IsInsideDeclaringType(sourceShape.Owner, currentTypeName) {
                    return declaredEventHandler
                }

                return new SourceEventInfo(memberName, SourceEventFacts.DeclaringTypeName(sourceShape.Owner), declaredEventHandler, SourceEventFacts.DeclaringTypeIsValueType(sourceShape.Owner), declaredEventIsAbstract)
            }

            declaredValueMember: TypeInfo = BuiltInTypes.Unknown
            if declarationContext.TryResolveDeclaredValueMember(sourceShape.Owner, sourceShape.DeclaredMembers, memberName, sourceGenericSubstitution, out declaredValueMember) && AnswersInPosition(declaredValueMember, invocationPosition) {
                return declaredValueMember
            }

            declaredFunctionMember := ResolveDeclaredFunctionMember(sourceShape.DeclaredMembers, memberName, sourceGenericSubstitution, sourceShape.Owner)
            if !includeStaticMembers && memberName == "ToString" && sourceShape.Owner as RecordTypeInfo != null {
                declaredFunctionMember = IncludeRecordToString(declaredFunctionMember)
            }
            mismatchedDeclaredFunctionMember: TypeInfo? = null
            if declaredFunctionMember != null {
                resolvedFunctionMember := declaredFunctionMember
                if !includeStaticMembers && sourceShape.Owner as InterfaceTypeInfo != null {
                    resolvedFunctionMember = JoinSourceInterfaceObjectMethods(memberName, declaredFunctionMember)
                }

                if writtenTypeArgumentCount == 0 || MethodGroupHasArity(resolvedFunctionMember, writtenTypeArgumentCount) {
                    return resolvedFunctionMember
                }

                // Keep the unmatched group as the diagnostic fallback. A written type-argument
                // count filters members while walking the base chain, but if no inherited method
                // matches, the caller still needs the original group to report NL207 rather than
                // turning a known method into an uncallable value (NL413).
                mismatchedDeclaredFunctionMember = declaredFunctionMember
            }

            if !includeStaticMembers && sourceShape.SupportsPrimaryParameters {
                primaryConstructorMember: TypeInfo = BuiltInTypes.Unknown
                if declarationContext.TryResolvePrimaryParameter(sourceShape.Owner, sourceShape.PrimaryParameters, memberName, sourceGenericSubstitution, out primaryConstructorMember) && AnswersInPosition(primaryConstructorMember, invocationPosition) {
                    return primaryConstructorMember
                }
            }

            if includeStaticMembers {
                nestedTypeMember: TypeInfo = BuiltInTypes.Unknown
                if declarationContext.TryResolveNestedType(sourceShape.Owner, memberName, false, out nestedTypeMember) {
                    return nestedTypeMember
                }
            }

            declaredBaseType := sourceShape.BaseType
            if declaredBaseType != null {
                if visited == null {
                    visited = new HashSet<object>()
                    visited.Add(sourceShape.Owner)
                }
                baseMember := ResolveMemberCore(declaredBaseType, memberName, includeStaticMembers, currentTypeName, invocationPosition, inheritedProtectedAccess, false, writtenTypeArgumentCount, visited)
                if !BuiltInTypes.IsUnknown(baseMember) {
                    return baseMember
                }
            }

            // A DERIVED INTERFACE REACHES ITS BASE INTERFACES' MEMBERS. `interface ITestCase: INamed`
            // says an `ITestCase` receiver HAS everything `INamed` declares; the CLR dispatches
            // `INamed::Name` on it directly and there is no conversion for the source to write. The
            // walk is a full re-resolution per base, in written order, exactly as the base-class walk
            // above is, so generic substitution and the base's OWN bases are carried along.
            for baseInterface2 in sourceShape.BaseInterfaces {
                if visited == null {
                    visited = new HashSet<object>()
                    visited.Add(sourceShape.Owner)
                }
                baseInterfaceMember := ResolveMemberCore(baseInterface2, memberName, includeStaticMembers, currentTypeName, invocationPosition, inheritedProtectedAccess, false, writtenTypeArgumentCount, visited)
                if !BuiltInTypes.IsUnknown(baseInterfaceMember) {
                    return baseInterfaceMember
                }
            }

            if mismatchedDeclaredFunctionMember != null {
                return mismatchedDeclaredFunctionMember
            }

            if !includeStaticMembers && sourceShape.SupportsObjectMembers {
                shapeObjectMember: TypeInfo = BuiltInTypes.Unknown
                if TryResolveSourceObjectMember(memberName, inheritedProtectedAccess, out shapeObjectMember) {
                    return shapeObjectMember
                }
            }
        }

        tupleType := current as TupleTypeInfo
        if tupleType != null {
            tupleMember: TypeInfo = BuiltInTypes.Unknown
            if declarationContext.TryResolveTupleMember(tupleType, memberName, out tupleMember) && AnswersInPosition(tupleMember, invocationPosition) {
                return tupleMember
            }

            if !includeStaticMembers {
                tupleObjectMember: TypeInfo = BuiltInTypes.Unknown
                if TryResolveSourceObjectMember(memberName, out tupleObjectMember) {
                    return tupleObjectMember
                }
            }
        }

        // AN ANONYMOUS OBJECT'S PROPERTIES, then `object`'s instance surface. Its type has no name, so
        // there is nothing static to reach through it, and no extension can be declared against it
        // except over `object` or a type parameter — both of which the fall-through below still asks.
        anonymousObject := current as AnonymousObjectTypeInfo
        if anonymousObject != null && !includeStaticMembers {
            anonymousProperty := anonymousObject.FindProperty(memberName)
            if anonymousProperty != null && AnswersInPosition(anonymousProperty.Type, invocationPosition) {
                return anonymousProperty.Type
            }

            // The synthesized `ToString` override renders `{ Name = Alice }` and never answers null,
            // so it is typed as the `string` it returns rather than as `object.ToString()`'s `string?`
            // — the same signature shape the nullable members are modelled with.
            if memberName == "ToString" {
                return CreateParameterlessIntrinsic("ToString", BuiltInTypes.String)
            }

            anonymousObjectMember: TypeInfo = BuiltInTypes.Unknown
            if TryResolveSourceObjectMember(memberName, out anonymousObjectMember) {
                return anonymousObjectMember
            }
        }

        // AN ENUM MEMBER READ OFF THE ENUM TYPE IS THE ENUM TYPE. Instance access falls to the
        // inherited `System.Enum` surface instead — an enum VALUE has no declared members of its own.
        enumType := current as EnumTypeInfo
        if enumType != null {
            if includeStaticMembers {
                enumMembers := enumType.Declaration.Members
                for enumMember in enumMembers {
                    if enumMember.Name == memberName {
                        return current
                    }
                }
            }

            if !includeStaticMembers {
                enumObjectMember: TypeInfo = BuiltInTypes.Unknown
                if TryResolveSourceEnumMember(memberName, out enumObjectMember) {
                    return enumObjectMember
                }
            }
        }

        // THE ANONYMOUS UNION'S DISCRIMINATOR PAIR, and its extension fall-through is the ONE arm
        // that offers the RESOLVED type rather than the written receiver.
        anonymousUnion := current as AnonymousUnionTypeInfo
        if anonymousUnion != null {
            if memberName == "Index" {
                return BuiltInTypes.Int
            }
            if memberName == "Value" {
                return BuiltInTypes.Object
            }

            if allowExtensionFallback {
                return extensionMethodResolution.TryResolveExtensionMethod(current, memberName, currentTypeName)
            }
            return BuiltInTypes.Unknown
        }

        // A DECLARED UNION ANSWERS WITH ITSELF for every name: the arms are resolved by the match
        // walk, not by member access, and answering `unknown` here would report a member error on a
        // shape whose members are legitimately open.
        declaredUnion := current as UnionTypeInfo
        if declaredUnion != null {
            return current
        }

        newtypeCandidate := current as NewtypeInfo
        if newtypeCandidate != null {
            if memberName == "Value" {
                newtypeValueMember := typeSubstitution.ResolveTypeForSourceOwner(newtypeCandidate.UnderlyingType, newtypeCandidate, null)
                if AnswersInPosition(newtypeValueMember, invocationPosition) {
                    return newtypeValueMember
                }
            }

            if !includeStaticMembers {
                newtypeObjectMember: TypeInfo = BuiltInTypes.Unknown
                if TryResolveSourceObjectMember(memberName, out newtypeObjectMember) {
                    return newtypeObjectMember
                }
            }
        }

        arrayType := current as ArrayTypeInfo
        if arrayType != null {
            if memberName == "Length" && AnswersInPosition(BuiltInTypes.Int, invocationPosition) {
                return BuiltInTypes.Int
            }
        }

        if allowExtensionFallback {
            return extensionMethodResolution.TryResolveExtensionMethod(extensionReceiverType, memberName, currentTypeName)
        }
        return BuiltInTypes.Unknown
    }

    static func MethodGroupHasArity(member: TypeInfo, arity: int): bool {
        function := member as FunctionTypeInfo
        if function != null {
            return FunctionHasArity(function, arity)
        }

        sourceGroup := member as NSharpMethodGroupInfo
        if sourceGroup != null {
            for candidate in NSharpMethodGroupInfoFactory.GetFunctions(sourceGroup) {
                if FunctionHasArity(candidate, arity) {
                    return true
                }
            }
        }

        reflectedMethod := member as ReflectionMethodInfo
        if reflectedMethod != null {
            return ReflectionMethodHasArity(reflectedMethod.Method, arity)
        }

        reflectedGroup := member as ReflectionMethodGroupInfo
        if reflectedGroup != null {
            for candidate in reflectedGroup.Methods {
                if ReflectionMethodHasArity(candidate, arity) {
                    return true
                }
            }
        }

        return false
    }

    static func FunctionHasArity(function: FunctionTypeInfo, arity: int): bool {
        if function == null || arity < 0 {
            return false
        }
        return (function.TypeParameters?.Count ?? 0) == arity
    }

    static func ReflectionMethodHasArity(method: MethodInfo, arity: int): bool {
        if method == null || arity < 0 {
            return false
        }
        if !method.IsGenericMethodDefinition {
            return arity == 0
        }
        return method.GetGenericArguments().Length == arity
    }

    // THE WORD A DIAGNOSTIC USES FOR A VALUE MEMBER — `field`, `property`, `event`, `constructor
    // parameter` — found where go-to-definition finds it: the source declaration chain first, then the
    // metadata of the first REFERENCED type the chain reaches (`class Bag: List<string>` names `Count`
    // a property). `member` when neither can say. Null when the name is declared but is not a value
    // at all — a method or a nested type — so a caller never tells a developer their method is a field.
    func DescribeValueMemberKind(owner: TypeInfo, memberName: string): string? {
        current := declarationContext.ResolveDeclaredAlias(owner)
        anonymousOwner := current as AnonymousObjectTypeInfo
        if anonymousOwner != null && anonymousOwner.FindProperty(memberName) != null {
            return "property"
        }

        selection := new AnalyzerMemberSelection()
        if declarationContext.TryFindMember(current, memberName, out selection) {
            if selection.KindName == "field" || selection.KindName == "property" || selection.KindName == "event" {
                return selection.KindName
            }

            return null
        }

        // A record's POSITIONAL COMPONENTS are not declared members but are properties all the same —
        // the shape says so by supporting primary parameters as members — while a class's primary
        // constructor parameter stays a parameter its body captures.
        visited := new HashSet<object>()
        shape := new AnalyzerSourceMemberShape()
        while visited.Add(current) && declarationContext.TryGetSourceMemberShape(current, null, out shape) {
            for parameter in shape.PrimaryParameters {
                if parameter.Name == memberName {
                    if shape.SupportsPrimaryParameters {
                        return "property"
                    }

                    return "constructor parameter"
                }
            }

            baseType := shape.BaseType
            if baseType == null {
                return "member"
            }

            current = baseType
        }

        clrType := clrTypeConversion.TryConvertTypeInfoToClrType(current)
        if clrType == null {
            return "member"
        }

        flags := BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Instance | BindingFlags.Static | BindingFlags.FlattenHierarchy
        for property in clrType.GetProperties(flags) {
            if property.Name == memberName {
                return "property"
            }
        }

        for field in clrType.GetFields(flags) {
            if field.Name == memberName {
                return "field"
            }
        }

        for clrEvent in clrType.GetEvents(flags) {
            if clrEvent.Name == memberName {
                return "event"
            }
        }

        return "member"
    }

    // Whether a resolved VALUE member is allowed to be this resolution's answer. Outside invocation
    // position every member is; inside it only a member a call could actually name.
    static func AnswersInPosition(memberType: TypeInfo, invocationPosition: bool): bool {
        if !invocationPosition {
            return true
        }

        return AnalyzerCallableReferenceFacts.IsInvocableMemberType(memberType)
    }

    // Public instance members always; static members only when the name was written against the
    // TYPE rather than against a value.
    // A PROPERTY OR FIELD OF A CONSTRUCTED GENERIC WHOSE ARGUMENTS ONLY BOUND AS SURROGATES.
    // The definition is a real reflection type in the binding type's own universe, so its member is
    // readable; what the member's type mentions are the DEFINITION's parameters, which the spelled
    // arguments replace by position. Arity is checked because a spelling and a definition that
    // disagree about it cannot be substituted at all.
    static func TryResolveConstructedGenericPropertyOrField(bindingClrType: Type, genericType: GenericTypeInfo, memberName: string, includeStaticMembers: bool, out memberType: TypeInfo): bool {
        memberType = BuiltInTypes.Unknown
        if !bindingClrType.IsGenericType || bindingClrType.IsGenericTypeDefinition {
            return false
        }

        definition := bindingClrType.GetGenericTypeDefinition()
        if definition.GetGenericArguments().Length != genericType.TypeArguments.Count {
            return false
        }

        typeOverride := AnalyzerReflectionTypeOverride.ForGenericArguments(definition, genericType)
        memberFlags := GetReflectionMemberFlags(includeStaticMembers)
        property := ReflectedMemberLookup.FindProperty(definition, memberName, memberFlags)
        if property != null {
            memberType = NullabilityMetadataReflection.ConvertPropertyWithOverride(property, typeOverride)
            return true
        }

        field := definition.GetField(memberName, memberFlags)
        if field != null {
            memberType = NullabilityMetadataReflection.ConvertFieldWithOverride(field, typeOverride)
            return true
        }

        return false
    }

    // Every method of that name the type declares, as a group. The caller decides whether a group is
    // an acceptable answer in its position; overload resolution happens later, in the binder.
    // A PROPERTY'S ACCESSIBILITY IS ITS ACCESSORS'. Metadata carries no accessibility on a property
    // row at all, so the getter decides; a property with no getter is not a read this arm can answer.
    static func IsReachableReflectedProperty(property: PropertyInfo, inheritedProtectedAccess: bool): bool {
        return IsReachableReflectedProperty(property, inheritedProtectedAccess, null)
    }

    static func IsReachableReflectedProperty(property: PropertyInfo, inheritedProtectedAccess: bool, grants: InternalsVisibleToGrants?): bool {
        getter := property.GetGetMethod(true)
        if getter == null {
            return false
        }

        return IsReachableReflectedMethod(getter, inheritedProtectedAccess, grants)
    }

    static func TryResolveReflectionMethodGroup(clrType: Type, memberName: string, includeStaticMembers: bool, surrogateBinding: bool, out memberType: TypeInfo): bool {
        return TryResolveReflectionMethodGroup(clrType, memberName, includeStaticMembers, surrogateBinding, false, out memberType)
    }

    static func TryResolveReflectionMethodGroup(clrType: Type, memberName: string, includeStaticMembers: bool, surrogateBinding: bool, inheritedProtectedAccess: bool, out memberType: TypeInfo): bool {
        return TryResolveReflectionMethodGroup(clrType, memberName, includeStaticMembers, surrogateBinding, inheritedProtectedAccess, null, out memberType)
    }

    static func TryResolveReflectionMethodGroup(clrType: Type, memberName: string, includeStaticMembers: bool, surrogateBinding: bool, inheritedProtectedAccess: bool, grants: InternalsVisibleToGrants?, out memberType: TypeInfo): bool {
        memberType = BuiltInTypes.Unknown
        methods := clrType.GetMethods(GetReflectionMemberFlags(includeStaticMembers, inheritedProtectedAccess, FriendAdmits(grants, clrType)))
        matching := new List<MethodInfo>()
        for method in methods {
            if method.Name == memberName && IsReachableReflectedMethod(method, inheritedProtectedAccess, grants) {
                matching.Add(method)
            }
        }

        if matching.Count == 0 {
            return false
        }

        memberType = new ReflectionMethodGroupInfo(matching.ToArray(), matching[0].Name + "(...)", surrogateBinding)
        return true
    }

    // A PROPERTY OR FIELD OF A CONSTRUCTED GENERIC WHOSE DECLARED TYPE IS ONE OF THE DEFINITION'S OWN
    // TYPE PARAMETERS. This is the EXACT-conversion twin of `TryResolveConstructedGenericPropertyOrField`
    // above: that one exists because the arguments only bound as surrogates, this one because the
    // arguments' NULLABILITY is in the spelling and not in the CLR type they convert to.
    //
    // A member whose type MENTIONS a parameter without being one -- `IReadOnlyDictionary<K, V>.Keys`
    // is `IEnumerable<K>` -- is answered the same way, because the closed type is just as wrong about
    // the nested position: `NullabilityInfoContext` reports a substituted `K` inside a constructed
    // type as maybe-null, so `Keys` of an `IReadOnlyDictionary<string, Node>` read `IEnumerable<string?>`
    // and every overloaded call taking it (`Enumerable.ToDictionary<string, string>(units.Keys, ...)`)
    // found no applicable candidate. That surfaced once `Node` came from a referenced assembly: over a
    // SOURCE `Node` the receiver has only a surrogate CLR type and `TryResolveConstructedGenericPropertyOrField`
    // already answered from the definition.
    //
    // It answers for nothing else. A member whose type mentions no type parameter reads identically
    // off the closed type, and an INHERITED one is spelled in its BASE's parameters, which the
    // receiver's arguments do not index — so both fall through to the ordinary reflection arm, which
    // is where they were answered before.
    static func TryResolveSpelledTypeParameterMember(closedClrType: Type, genericType: GenericTypeInfo, memberName: string, includeStaticMembers: bool, out memberType: TypeInfo): bool {
        memberType = BuiltInTypes.Unknown
        if !closedClrType.IsGenericType || closedClrType.IsGenericTypeDefinition {
            return false
        }

        definition := closedClrType.GetGenericTypeDefinition()
        if definition.GetGenericArguments().Length != genericType.TypeArguments.Count {
            return false
        }

        memberFlags := GetReflectionMemberFlags(includeStaticMembers)
        property := ReflectedMemberLookup.FindProperty(definition, memberName, memberFlags)
        if property != null && property.DeclaringType == definition && MentionsTypeParameter(property.PropertyType) {
            memberType = NullabilityMetadataReflection.ConvertPropertyWithOverride(property, AnalyzerReflectionTypeOverride.ForGenericArguments(definition, genericType))
            return true
        }

        field := definition.GetField(memberName, memberFlags)
        if field != null && field.DeclaringType == definition && MentionsTypeParameter(field.FieldType) {
            memberType = NullabilityMetadataReflection.ConvertFieldWithOverride(field, AnalyzerReflectionTypeOverride.ForGenericArguments(definition, genericType))
            return true
        }

        return false
    }

    // THE INDEXER DECLARED BY A SOURCE TYPE. Its return type is kept as the original TypeReference so
    // `Box<T>` resolves `T?` under the receiver's spelled arguments, including their nullability.
    // Metadata-backed generics continue through the reflected path below.
    func TryResolveDeclaredIndexer(receiver: TypeInfo, out elementType: TypeInfo): bool {
        elementType = BuiltInTypes.Unknown
        substitution: Dictionary<string, TypeInfo>? = null
        declarationOwner := typeSubstitution.GetSourceDeclarationOwner(receiver, out substitution)
        indexerTypes := GetDeclaredIndexerTypeReferences(declarationOwner)
        if indexerTypes.Length == 0 {
            return false
        }

        elementType = typeSubstitution.ResolveTypeForSourceOwner(indexerTypes[0], declarationOwner, substitution)
        return true
    }

    static func GetDeclaredIndexerTypeReferences(declarationOwner: TypeInfo): TypeReference[] {
        classType := declarationOwner as ClassTypeInfo
        if classType != null {
            return classType.IndexerTypes
        }

        structType := declarationOwner as StructTypeInfo
        if structType != null {
            return structType.IndexerTypes
        }

        recordType := declarationOwner as RecordTypeInfo
        if recordType != null {
            return recordType.IndexerTypes
        }

        interfaceType := declarationOwner as InterfaceTypeInfo
        if interfaceType != null {
            return interfaceType.IndexerTypes
        }

        return new TypeReference[](0)
    }

    // THE INDEXER OF A CONSTRUCTED EXTERNAL GENERIC — `Vector<int>[i]`, `ArraySegment<Item>[i]`,
    // `ImmutableArray<string?>[i]`. The index arm names the element of an array, a string, a table and
    // the collection spellings it recognises by NAME; every other generic receiver used to answer
    // `unknown`. A bare read hid that (`unknown` is assignable everywhere, so `s: string = v[0]` passed
    // analysis and was refused only by the emitter), and a lambda whose body IS the read gave its
    // delegate no return type, so `names.Select(n => v[n.Length])` fixed no `TResult` and failed
    // overload resolution at NL402.
    //
    // THE INDEXER IS READ OFF THE DEFINITION AND THE SPELLED ARGUMENTS SUBSTITUTE, for the reasons
    // `TryResolveSpelledTypeParameterMember` gives: an argument's nullability lives in the spelling and
    // not in the CLR type, and a source-typed argument has only a SURROGATE CLR type, which is a binding
    // device and must never survive into the answer — so the surrogate is asked only for the definition.
    // An INHERITED indexer is spelled in its BASE's parameters, which the receiver's arguments do not
    // index; it is read off the exactly-closed type instead, and a receiver with no exact CLR type
    // answers nothing rather than a surrogate's `object`.
    func TryResolveConstructedGenericIndexer(genericType: GenericTypeInfo, out elementType: TypeInfo): bool {
        elementType = BuiltInTypes.Unknown
        exactClrType := clrTypeConversion.TryConvertTypeInfoToClrType(genericType)
        definingClrType := exactClrType
        if definingClrType == null {
            definingClrType = clrTypeConversion.TryConvertTypeInfoToClrTypeForBinding(genericType)
        }

        if definingClrType == null || !definingClrType.IsGenericType || definingClrType.IsGenericTypeDefinition {
            return false
        }

        definition := definingClrType.GetGenericTypeDefinition()
        if definition.GetGenericArguments().Length != genericType.TypeArguments.Count {
            return false
        }

        indexer := FindReflectedIndexerProperty(definition)
        if indexer == null {
            return false
        }

        if indexer.DeclaringType == definition {
            elementType = NullabilityMetadataReflection.ConvertPropertyWithOverride(indexer, AnalyzerReflectionTypeOverride.ForGenericArguments(definition, genericType))
            return true
        }

        if exactClrType == null {
            return false
        }

        closedIndexer := FindReflectedIndexerProperty(exactClrType)
        if closedIndexer == null {
            return false
        }

        elementType = NullabilityMetadataReflection.ConvertProperty(closedIndexer)
        return true
    }

    // THE REFLECTED INDEXER: the first public instance-or-static property with index parameters.
    //
    // THIS IS A MEASURED SUBSTITUTION, NOT AN APPROXIMATION. `Analyzer.cs` read a reflected type's
    // indexer through `GetDefaultMembers()`, whose `MemberInfo[]` is not a supported columnar local
    // type. Over 23,645 types in 317 assemblies — the whole of `Microsoft.NETCore.App`,
    // `Microsoft.AspNetCore.App` and the compiler's own output — the two rules disagree on ZERO of the
    // 566 types that have an indexer at all, and the comparator was proved to detect exactly the hazard
    // that made this worth measuring (perturbing the substitute's selection order alone reports six
    // disagreements, `Matrix4x4` and `BitVector32` among them).
    static func FindReflectedIndexerProperty(reflected: Type): PropertyInfo? {
        // The flags are a LOCAL, not an inline `|`: an inline flag expression does not type as
        // `BindingFlags` at the call site and the instance call declines as unmodeled.
        flags := BindingFlags.Public | BindingFlags.Instance | BindingFlags.Static
        properties := reflected.GetProperties(flags)
        for property in properties {
            if property.GetIndexParameters().Length > 0 {
                return property
            }
        }

        return null
    }

    static func MentionsTypeParameter(openType: Type): bool {
        return NullabilityGenericSubstitution.IsTypeParameterPosition(openType) || openType.ContainsGenericParameters
    }

    static func GetReflectionMemberFlags(includeStaticMembers: bool): BindingFlags {
        return GetReflectionMemberFlags(includeStaticMembers, false, false)
    }

    static func GetReflectionMemberFlags(includeStaticMembers: bool, includeInheritedProtected: bool): BindingFlags {
        return GetReflectionMemberFlags(includeStaticMembers, includeInheritedProtected, false)
    }

    // DOES THE ASSEMBLY THAT DECLARES THIS TYPE MAKE THIS COMPILATION A FRIEND? The one question the
    // reflection arms ask `InternalsVisibleToGrants`; an owner with no grants (no project behind it)
    // answers no, which is the behaviour that existed before friends did.
    static func FriendAdmits(grants: InternalsVisibleToGrants?, owner: Type?): bool {
        if grants == null || owner == null {
            return false
        }

        return grants.SameAssemblyOrFriend(owner)
    }

    // NON-PUBLIC IS AN OPT-IN AND THE FILTER BESIDE IT IS NOT OPTIONAL. Asking metadata for
    // non-public members returns `private` and `assembly` ones too, neither of which a derived type
    // in ANOTHER assembly may touch, so every arm that widens these flags also asks
    // `IsReachableReflectedLevel` about what came back.
    static func GetReflectionMemberFlags(includeStaticMembers: bool, includeInheritedProtected: bool, friendAdmitsNonPublic: bool): BindingFlags {
        memberFlags := BindingFlags.Public | BindingFlags.Instance
        if includeStaticMembers {
            memberFlags = memberFlags | BindingFlags.Static
        }

        if includeInheritedProtected || friendAdmitsNonPublic {
            memberFlags = memberFlags | BindingFlags.NonPublic
        }

        return memberFlags
    }

    // Which levels a source type derived from an EXTERNAL base may reach on it: `public` always, and
    // the three `family` spellings when the access is written inside that derived type through a
    // compatible receiver. `assembly` and `private` never — the member is in a referenced assembly.
    static func IsReachableReflectedLevel(level: int, inheritedProtectedAccess: bool): bool {
        return IsReachableReflectedLevel(level, inheritedProtectedAccess, false)
    }

    static func IsReachableReflectedLevel(level: int, inheritedProtectedAccess: bool, sameAssemblyOrFriend: bool): bool {
        return MemberAccessibility.IsAccessible(level, false, inheritedProtectedAccess, inheritedProtectedAccess, sameAssemblyOrFriend)
    }

    static func IsReachableReflectedMethod(method: MethodInfo, inheritedProtectedAccess: bool): bool {
        return IsReachableReflectedMethod(method, inheritedProtectedAccess, null)
    }

    // THE FRIEND HALF IS ASKED OF THE MEMBER'S OWN DECLARING TYPE, not of the receiver: a member
    // inherited from a base in a THIRD assembly is reachable only if THAT assembly granted this one.
    static func IsReachableReflectedMethod(method: MethodInfo, inheritedProtectedAccess: bool, grants: InternalsVisibleToGrants?): bool {
        return IsReachableReflectedLevel(MemberAccessibility.LevelOfMethod(method), inheritedProtectedAccess, FriendAdmits(grants, method.DeclaringType))
    }

    // WAS THE FRIEND RULE THE ONLY REASON THIS NAME DID NOT RESOLVE?
    //
    // THE ANALYZER OWNED THE RELATION AND THE MISS NEVER ASKED IT. Every arm above narrows the
    // reflection flags to what this compilation may see, so an `assembly`-level member of a
    // referenced assembly simply is not there for a non-friend and the walk answers `unknown` — and
    // an unknown member on a non-BCL reflected receiver is deliberately LENIENT, so nothing was
    // reported at all. The refusal then arrived from the EMITTER, as `NL103 … is not modeled`, which
    // names a backend where the developer needed to be told about a visibility rule. N# makes this
    // the common case rather than a corner: it emits every type and every field CLR `public` and
    // withholds only unexported (camelCase) FUNCTIONS and METHODS, so an `assembly`-level METHOD on a
    // `public` type is exactly what a grant admits and a stranger must be refused.
    //
    // THE QUESTION IS AS NARROW AS THE TYPE PROBE'S. `AnalyzerExternalTypeProbe.DeclaresUnnameableFullName`
    // asks whether the metadata really declares this exact TYPE and whether the friend rule is the
    // only reason it was rejected; this asks the same of a MEMBER NAME. It answers only when the
    // level is one the grant alone decides — `internal`, and the assembly half of
    // `protected internal` — so a `private` or `protected` member of a referenced type keeps the
    // pre-existing leniency and a member that does not exist at all is still a miss and not a
    // refusal. Arity is deliberately not consulted: the objection is to the NAME being reachable,
    // which is settled before any overload is chosen.
    static func TryFindFriendBarredReflectedMemberLevel(clrType: Type?, memberName: string, includeStaticMembers: bool, grants: InternalsVisibleToGrants?, out level: int): bool {
        level = MemberAccessibility.Public
        if clrType == null || string.IsNullOrEmpty(memberName) {
            return false
        }

        // A FRIEND SEES THE MEMBER, so there is nothing barred to report and the miss is an ordinary
        // one. This also keeps the probe off the hot path for the compilation's own assembly.
        if FriendAdmits(grants, clrType) {
            return false
        }

        probeFlags := BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Instance
        if includeStaticMembers {
            probeFlags = probeFlags | BindingFlags.Static
        }

        methods := AnalyzerReflectionMemberProbe.MethodsOrEmpty(clrType, probeFlags)
        for probedMethod in methods {
            if probedMethod.Name == memberName && !probedMethod.IsSpecialName && IsFriendBarredLevel(MemberAccessibility.LevelOfMethod(probedMethod)) {
                level = MemberAccessibility.LevelOfMethod(probedMethod)
                return true
            }
        }

        probedField := clrType.GetField(memberName, probeFlags)
        if probedField != null && IsFriendBarredLevel(MemberAccessibility.LevelOfField(probedField)) {
            level = MemberAccessibility.LevelOfField(probedField)
            return true
        }

        return false
    }

    // THE LEVELS A GRANT ALONE DECIDES, stated as the relation rather than as a list: reachable when
    // the declaring assembly befriends this one and unreachable otherwise, with every other input
    // held at what an ordinary outside read supplies. `internal` and `protected internal` answer
    // yes; `public` is reachable either way, and `private`, `protected` and `private protected` are
    // unreachable either way, so none of them is the friend rule's business.
    static func IsFriendBarredLevel(level: int): bool {
        return MemberAccessibility.IsAccessible(level, false, false, true, true) && !MemberAccessibility.IsAccessible(level, false, false, true, false)
    }

    // PROPERTY, THEN FIELD, THEN EVENT — and a name that is more than one answers as the earlier
    // kind.
    //
    // THE EVENT ARM IS NOT A CONVENIENCE. A .NET event's private backing field carries the SAME
    // name in metadata, so without this arm `GetField` would find it and an event would resolve to
    // a delegate-typed field: `+=` against it would silently become a field assignment instead of a
    // subscription, and `on`/`off` would write the field rather than call the accessors. The
    // accessors are found with the NON-PUBLIC opt-in because an event may be public while its
    // add/remove methods are not, and the handler delegate type and declaring type ride on the
    // answer because the subscription needs both to emit.
    // AN INTERFACE DOES NOT INHERIT ITS BASES' MEMBERS THROUGH `GetProperty`, and that is the whole
    // reason `IList<T>.Count` reported NL303 while `IList<T>.get_Count()` — the accessor for the very
    // same property — resolved: method resolution already walked the base interfaces and this arm did
    // not. A CLASS receiver needs no sweep, because metadata already walks its base chain.
    // `GetInterfaces()` is FLATTENED, so one loop reaches every transitive base and there is no
    // recursion to bound.
    static func TryResolveReflectionPropertyOrField(reflectedType: Type, memberName: string, includeStaticMembers: bool, out memberType: TypeInfo): bool {
        return TryResolveReflectionPropertyOrField(reflectedType, memberName, includeStaticMembers, false, out memberType)
    }

    static func TryResolveReflectionPropertyOrField(reflectedType: Type, memberName: string, includeStaticMembers: bool, inheritedProtectedAccess: bool, out memberType: TypeInfo): bool {
        return TryResolveReflectionPropertyOrField(reflectedType, memberName, includeStaticMembers, inheritedProtectedAccess, null, out memberType)
    }

    static func TryResolveReflectionPropertyOrField(reflectedType: Type, memberName: string, includeStaticMembers: bool, inheritedProtectedAccess: bool, grants: InternalsVisibleToGrants?, out memberType: TypeInfo): bool {
        if TryResolveReflectionMemberOnType(reflectedType, memberName, includeStaticMembers, inheritedProtectedAccess, grants, out memberType) {
            return true
        }

        if !reflectedType.IsInterface {
            return false
        }

        baseInterfaces := reflectedType.GetInterfaces()
        for baseInterface in baseInterfaces {
            if TryResolveReflectionMemberOnType(baseInterface, memberName, includeStaticMembers, inheritedProtectedAccess, grants, out memberType) {
                return true
            }
        }

        memberType = BuiltInTypes.Unknown
        return false
    }

    static func TryResolveReflectionMemberOnType(reflectedType: Type, memberName: string, includeStaticMembers: bool, inheritedProtectedAccess: bool, out memberType: TypeInfo): bool {
        return TryResolveReflectionMemberOnType(reflectedType, memberName, includeStaticMembers, inheritedProtectedAccess, null, out memberType)
    }

    static func TryResolveReflectionMemberOnType(reflectedType: Type, memberName: string, includeStaticMembers: bool, inheritedProtectedAccess: bool, grants: InternalsVisibleToGrants?, out memberType: TypeInfo): bool {
        memberFlags := GetReflectionMemberFlags(includeStaticMembers, inheritedProtectedAccess, FriendAdmits(grants, reflectedType))

        property := ReflectedMemberLookup.FindProperty(reflectedType, memberName, memberFlags)
        if property != null && IsReachableReflectedProperty(property, inheritedProtectedAccess, grants) {
            memberType = NullabilityMetadataReflection.ConvertProperty(property)
            return true
        }

        field := reflectedType.GetField(memberName, memberFlags)
        if field != null && IsReachableReflectedLevel(MemberAccessibility.LevelOfField(field), inheritedProtectedAccess, FriendAdmits(grants, field.DeclaringType)) {
            memberType = NullabilityMetadataReflection.ConvertField(field)
            return true
        }

        eventMember := reflectedType.GetEvent(memberName, memberFlags)
        if eventMember != null {
            resolvedEvent := new ReflectionEventInfo(eventMember.Name, eventMember.GetAddMethod(true), eventMember.GetRemoveMethod(true), eventMember.EventHandlerType, eventMember.DeclaringType, "event " + eventMember.Name)
            resolvedEvent.AnnotatedHandlerType = NullabilityMetadataReflection.ConvertEventHandlerType(eventMember)
            memberType = resolvedEvent
            return true
        }

        memberType = BuiltInTypes.Unknown
        return false
    }

    // A DECLARED `func` member's type. ONE match is that function's type; SEVERAL are a method
    // group, and overload resolution chooses later.
    //
    // THE ALL-OR-NOTHING GUARD IS THE POINT, AND IT IS NOT A NULL CHECK. A declared member whose
    // recorded arity arrays disagree with its recorded counts is not a member this owner can build a
    // signature from — and if ANY overload is in that state the whole NAME answers nothing, rather
    // than a method group silently missing one of its overloads. A partial group would bind a call
    // to the wrong overload with no diagnostic at all.
    func ResolveDeclaredFunctionMember(members: DeclaredMemberInfo[], memberName: string, substitution: Dictionary<string, TypeInfo>?, declarationOwner: TypeInfo?): TypeInfo? {
        matching := new List<DeclaredMemberInfo>()
        for candidate in members {
            if candidate.Kind == DeclaredMemberKind.Function && candidate.Name == memberName {
                matching.Add(candidate)
            }
        }

        if matching.Count == 0 {
            return null
        }

        for matchingItem in matching {
            if !CanResolveFunctionMemberFromTypeInfo(matchingItem) {
                return null
            }
        }

        functionTypes := new List<FunctionTypeInfo>()
        for matchingValue in matching {
            functionTypes.Add(functionTypeFactory.CreateFromDeclaredMember(matchingValue, substitution, declarationOwner))
        }

        if functionTypes.Count == 1 {
            return functionTypes[0]
        }

        return NSharpMethodGroupInfoFactory.FromFunctions(functionTypes)
    }

    // The recorded shape is self-consistent: the arrays are as long as the counts say, and the
    // required-parameter count is a real prefix of the parameter list.
    static func CanResolveFunctionMemberFromTypeInfo(member: DeclaredMemberInfo): bool {
        return member.TypeParameters.Length == member.TypeParameterCount && member.RequiredParameterCount >= 0 && member.RequiredParameterCount <= member.ParameterCount && member.ParameterNames.Length == member.ParameterCount && member.ParameterTypes.Length == member.ParameterCount && member.ParameterModifiers.Length == member.ParameterCount
    }

    static func IncludeRecordToString(declaredMember: TypeInfo?): TypeInfo {
        generated := CreateParameterlessIntrinsic("ToString", BuiltInTypes.String)
        if declaredMember == null {
            return generated
        }

        functions := new List<FunctionTypeInfo>()
        single := declaredMember as FunctionTypeInfo
        if single != null {
            functions.Add(single)
        } else {
            group := declaredMember as NSharpMethodGroupInfo
            if group == null {
                return declaredMember
            }
            functions = NSharpMethodGroupInfoFactory.GetFunctions(group)
        }
        for function in functions {
            if function.SourceParameterCount == 0 && FunctionHasArity(function, 0) {
                return declaredMember
            }
        }
        functions.Add(generated)
        return NSharpMethodGroupInfoFactory.FromFunctions(functions)
    }

    // `existing` WITH `object`'s PUBLIC INSTANCE METHODS OF THIS NAME JOINED TO IT, for a receiver whose
    // static type is an interface. Interface members hide a base member only by SIGNATURE, so an
    // `IFormattable` receiver keeps `object.ToString()` beside `ToString(string, IFormatProvider)`,
    // and an interface that re-declares `ToString()` keeps its own. The array is returned unchanged
    // when nothing joins.
    static func JoinInterfaceObjectMethods(memberName: string, existing: MethodInfo[]): MethodInfo[] {
        joined := new List<MethodInfo>()
        for existingMethod in existing {
            joined.Add(existingMethod)
        }

        for objectMethod in typeof(object).GetMethods(BindingFlags.Public | BindingFlags.Instance) {
            if objectMethod.Name != memberName || objectMethod.IsSpecialName {
                continue
            }

            hidden := false
            for existingMethod in existing {
                if SameParameterTypeNames(existingMethod, objectMethod) {
                    hidden = true
                }
            }

            if !hidden {
                joined.Add(objectMethod)
            }
        }

        return joined.ToArray()
    }

    // Source interfaces represent their declared overloads as FunctionTypeInfo while reflected
    // `object` methods are MethodInfo. Project the public object methods of this name into the same
    // source group unless a declared interface method has the identical parameter signature; the
    // source overload binder can then compare all applicable candidates together.
    static func JoinSourceInterfaceObjectMethods(memberName: string, declaredMember: TypeInfo): TypeInfo {
        functions := new List<FunctionTypeInfo>()
        single := declaredMember as FunctionTypeInfo
        if single != null {
            functions.Add(single)
        } else {
            group := declaredMember as NSharpMethodGroupInfo
            if group == null {
                return declaredMember
            }

            for function in NSharpMethodGroupInfoFactory.GetFunctions(group) {
                functions.Add(function)
            }
        }

        originalCount := functions.Count
        for objectMethod in typeof(object).GetMethods(BindingFlags.Public | BindingFlags.Instance) {
            if objectMethod.Name != memberName || objectMethod.IsSpecialName {
                continue
            }

            hidden := false
            for declaredFunction in functions {
                if SourceAndReflectedParameterSignaturesMatch(declaredFunction, objectMethod) {
                    hidden = true
                    break
                }
            }

            if hidden {
                continue
            }

            reflectedFunction := AnalyzerFunctionTypeFactory.CreateFromReflectionMethodGroup(objectMethod)
            if reflectedFunction != null {
                functions.Add(reflectedFunction)
            }
        }

        if functions.Count == originalCount {
            return declaredMember
        }

        return NSharpMethodGroupInfoFactory.FromFunctions(functions)
    }

    // CLR signature identity ignores reference-nullability on object.Equals's parameter. Strip that
    // top-level annotation only (a nullable value type remains a different signature), then use
    // semantic TypeInfo identity to compare source aliases and metadata spellings.
    static func SourceAndReflectedParameterSignaturesMatch(sourceMethod: FunctionTypeInfo, reflectedMethod: MethodInfo): bool {
        sourceTypes := sourceMethod.ParameterTypes
        reflectedParameters := reflectedMethod.GetParameters()
        if sourceTypes == null || sourceTypes.Count != reflectedParameters.Length {
            return false
        }

        sourceModifiers := sourceMethod.ParameterModifiers
        if sourceModifiers == null || sourceModifiers.Count != sourceTypes.Count {
            return false
        }

        index := 0
        while index < sourceTypes.Count {
            // CLR overload identity includes by-ref shape. An interface declaration such as
            // `Equals(ref other: object)` is a different signature from object.Equals(object),
            // even though their element types match.
            if sourceModifiers[index] != Ast.ParameterModifier.None || reflectedParameters[index].ParameterType.IsByRef {
                return false
            }

            reflectedType := NullabilityMetadataReflection.ConvertParameter(reflectedParameters[index])
            sourceSignatureType := sourceTypes[index]
            sourceNullable := sourceSignatureType as NullableTypeInfo
            if sourceNullable != null && NullabilityMetadataCore.CanCarryReferenceNullability(sourceNullable.InnerType) {
                sourceSignatureType = sourceNullable.InnerType
            }
            reflectedNullable := reflectedType as NullableTypeInfo
            if reflectedNullable != null && NullabilityMetadataCore.CanCarryReferenceNullability(reflectedNullable.InnerType) {
                reflectedType = reflectedNullable.InnerType
            }

            if !TypeInfoIdentityFacts.AreEqual(sourceSignatureType, reflectedType) {
                return false
            }

            index += 1
        }

        return true
    }

    // SAME ARITY AND SAME PARAMETER TYPES BY NAME. By NAME because an interface read through a
    // `MetadataLoadContext` never shares `typeof(...)` identity with the running `object`.
    static func SameParameterTypeNames(left: MethodInfo, right: MethodInfo): bool {
        leftParameters := left.GetParameters()
        rightParameters := right.GetParameters()
        if leftParameters.Length != rightParameters.Length {
            return false
        }

        index := 0
        while index < leftParameters.Length {
            leftType := leftParameters[index].ParameterType
            rightType := rightParameters[index].ParameterType
            if (leftType.FullName ?? leftType.Name) != (rightType.FullName ?? rightType.Name) {
                return false
            }

            index = index + 1
        }

        return true
    }

    // EVERY SOURCE TYPE INHERITS `object`, AND THIS IS THAT SURFACE. A source declaration names no
    // base type of its own, so the members `object` contributes — `ToString`, `Equals`,
    // `GetHashCode`, `GetType` — are resolved against the runtime type directly rather than through
    // any declared shape. Instance members only: a static `object` member is not inherited.
    static func TryResolveSourceObjectMember(memberName: string, out memberType: TypeInfo): bool {
        return TryResolveSourceObjectMember(memberName, false, out memberType)
    }

    // A SOURCE TYPE'S OWN CODE REACHES `object`'S PROTECTED SURFACE, exactly as a source type
    // deriving from an EXTERNAL base already reached that base's protected members through the
    // reflection walk. Without the flag `this.MemberwiseClone()` resolved on `class Holder: Exception`
    // and reported NL303 on the same `class Holder` with no written base — the implicit `object` base
    // is the same base, and one of the two answers had to be wrong.
    static func TryResolveSourceObjectMember(memberName: string, inheritedProtectedAccess: bool, out memberType: TypeInfo): bool {
        return TryResolveInheritedRuntimeMember(typeof(object), memberName, inheritedProtectedAccess, out memberType)
    }

    // WHETHER A RESOLVED MEMBER IS THE RUNTIME'S FINALIZER SLOT. The CLR calls `Finalize` itself on a
    // schedule no source line can name, so a direct call is refused (C# CS0245). The test is the
    // OVERRIDE CHAIN, not the name: `GetBaseDefinition()` of any override of `object.Finalize` is
    // `object.Finalize`, and a parameterless method that merely happens to be called `Finalize` on an
    // unrelated slot is an ordinary method.
    // THE SLOT, NOT THE NAME. `MethodInfo.GetBaseDefinition()` would say this directly, but it throws
    // on assemblies the analyzer loads through a `MetadataLoadContext`. Walk the declared base
    // methods instead: the first matching declaration either introduces an unrelated new slot or
    // continues the override chain toward object.Finalize.
    static func IsRuntimeFinalizerMethod(method: MethodInfo): bool {
        if method.Name != "Finalize" || method.IsStatic || !method.IsVirtual {
            return false
        }

        // The return type is compared BY NAME: a type read through a `MetadataLoadContext` is never
        // reference-equal to the running `typeof(void)`.
        returnType := method.ReturnType
        if method.GetParameters().Length != 0 || returnType == null || returnType.FullName != "System.Void" {
            return false
        }

        declaringType := method.DeclaringType
        if declaringType != null && declaringType.FullName == "System.Object" {
            return true
        }

        newSlotFlag := 0x0100
        if ((int)method.Attributes & newSlotFlag) != 0 {
            return false
        }

        baseType: Type? = null
        if declaringType != null {
            baseType = declaringType.BaseType
        }
        while baseType != null {
            methods := baseType.GetMethods(BindingFlags.Instance | BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.DeclaredOnly)
            for candidate in methods {
                candidateReturn := candidate.ReturnType
                if candidate.Name == "Finalize" && !candidate.IsStatic && candidate.IsVirtual && candidate.GetParameters().Length == 0 && candidateReturn != null && candidateReturn.FullName == "System.Void" {
                    owner := candidate.DeclaringType
                    if owner != null && owner.FullName == "System.Object" {
                        return true
                    }
                    return ((int)candidate.Attributes & newSlotFlag) == 0 && IsRuntimeFinalizerMethod(candidate)
                }
            }
            baseType = baseType.BaseType
        }

        return false
    }

    // A SOURCE ENUM'S INSTANCE SURFACE IS `System.Enum`, NOT `object`. The CLR gives every enum
    // `System.Enum` as its base type, so `HasFlag`, `CompareTo`, `GetTypeCode` and — decisively —
    // `Enum.ToString()`, which returns a NON-NULL `string`, are the members an enum value inherits.
    // Resolving an enum against `object` instead handed back `object.ToString()`'s `string?`, so
    // `symbol.Kind.ToString().ToLower()` reported NL905 and `enum.HasFlag(other)` reported NL303
    // even though both are ordinary inherited members. This is the same ordinary reflection walk the
    // `object` surface uses, asked of the base type the runtime actually gives an enum.
    static func TryResolveSourceEnumMember(memberName: string, out memberType: TypeInfo): bool {
        return TryResolveInheritedRuntimeMember(typeof(Enum), memberName, false, out memberType)
    }

    // THE PROBE ORDER IS PROPERTY, THEN FIELD, THEN METHOD, and the method arm distinguishes a
    // single method from a group because `Equals` is overloaded on `object` and `ToString` is not.
    // Accessor methods are excluded by the property arm answering first, not by a name test.
    static func TryResolveInheritedRuntimeMember(objectType: Type, memberName: string, inheritedProtectedAccess: bool, out memberType: TypeInfo): bool {
        memberType = BuiltInTypes.Unknown
        flags := BindingFlags.Public | BindingFlags.Instance

        property := objectType.GetProperty(memberName, flags)
        if property != null {
            memberType = NullabilityMetadataReflection.ConvertProperty(property)
            return true
        }

        field := objectType.GetField(memberName, flags)
        if field != null {
            memberType = NullabilityMetadataReflection.ConvertField(field)
            return true
        }

        // THE NON-PUBLIC OPT-IN IS THE METHOD ARM'S ALONE, and every candidate it adds is then held
        // to `IsReachableReflectedMethod`: the inherited surface a derived type reaches is the
        // PROTECTED one, never the private one. `object` declares no non-public property or field,
        // so opening the two arms above would only widen the question without answering anything.
        methodFlags := flags
        if inheritedProtectedAccess {
            methodFlags = methodFlags | BindingFlags.NonPublic
        }

        methods := objectType.GetMethods(methodFlags)
        matching := new List<MethodInfo>()
        for method in methods {
            if method.Name == memberName && !method.IsSpecialName && IsReachableReflectedMethod(method, inheritedProtectedAccess) {
                matching.Add(method)
            }
        }

        if matching.Count == 1 {
            single := matching[0]
            memberType = new ReflectionMethodInfo(single, single.Name + "(...)")
            return true
        }

        if matching.Count > 1 {
            first := matching[0]
            memberType = new ReflectionMethodGroupInfo(matching.ToArray(), first.Name + "(...)")
            return true
        }

        return false
    }

    // Which COLUMN a name denotes on a SoA record, or nothing. Column names are matched exactly:
    // a table's columns are its declared fields and nothing else answers for them.
    static func TryGetSoaColumn(declaration: SoaRecordDeclarationInfo, name: string): SoaColumnInfo? {
        for column in declaration.Columns {
            if column.Name == name {
                return column
            }
        }

        return null
    }

    // THE SoA TABLE'S INTRINSIC OPERATIONS. A table is a value view, not a class, so `add`, `clear`,
    // `ensureCapacity` and `copyRow` have no declaration anywhere to resolve against — their
    // signatures are synthesised here and exist nowhere else. The three arities are spelled out
    // rather than defaulted because the intrinsics are a closed set of exactly these shapes.
    static func CreateParameterlessIntrinsic(syntheticName: string, returnType: TypeInfo): FunctionTypeInfo {
        result := new FunctionTypeInfo()
        result.SyntheticName = syntheticName
        result.ParameterNames = new List<string>()
        result.ParameterTypes = new List<TypeInfo>()
        result.ReturnType = returnType
        return result
    }

    static func CreateSoaIntrinsicWithParameter(syntheticName: string, returnType: TypeInfo, parameterName: string, parameterType: TypeInfo): FunctionTypeInfo {
        names := new List<string>()
        names.Add(parameterName)
        types := new List<TypeInfo>()
        types.Add(parameterType)

        result := new FunctionTypeInfo()
        result.SyntheticName = syntheticName
        result.ParameterNames = names
        result.ParameterTypes = types
        result.ReturnType = returnType
        return result
    }

    static func CreateSoaIntrinsicWithTwoParameters(syntheticName: string, returnType: TypeInfo, firstName: string, firstType: TypeInfo, secondName: string, secondType: TypeInfo): FunctionTypeInfo {
        names := new List<string>()
        names.Add(firstName)
        names.Add(secondName)
        types := new List<TypeInfo>()
        types.Add(firstType)
        types.Add(secondType)

        result := new FunctionTypeInfo()
        result.SyntheticName = syntheticName
        result.ParameterNames = names
        result.ParameterTypes = types
        result.ReturnType = returnType
        return result
    }
}
