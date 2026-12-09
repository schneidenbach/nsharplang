namespace NSharpLang.Compiler.Columnar

import System
import System.Collections.Generic
import System.Reflection
import System.Reflection.Emit


// PASS 0e — the synthesized record value members: `Equals(object)`, `GetHashCode()` and `<Clone>$`.
//
// THESE ARE THE PLAN-ROW IR's FIRST `this`-BEARING METHOD BODIES. B1 planned the one non-iterator body
// that needed no argument row at all (a static parameterless shim); every body here begins `ldarg.0`,
// which is why it had to wait for the emitter's modeled `OpCodes` surface to admit the short-form
// argument loads and for the toolset carrying that surface to be republished. `Emit(OpCode, short)`
// never narrows `Ldarg`, so before the widening a planned body would have been three bytes larger per
// load than the hand-written IL it replaces.
//
// The bodies are SYNTHESIZED rather than parsed, so coverage is total by construction: there is no user
// syntax to decline and the planner claims a whole body or nothing.
//
// Equals/GetHashCode enter a plan type pool only when no field type is builder-bound, so each
// EqualityComparer<T> instantiation closes over a runtime type. `<Clone>$` touches no field type and
// is synthesized for generic records too; its small generic body is emitted directly because the
// plan type pool deliberately refuses an open generic record TypeBuilder.
class ColumnarRecordValueMemberPlanner {

    private static cachedTypeEqualityOperator: MethodInfo? = null
    private static cachedStringBuilderCtor: ConstructorInfo? = null
    private static cachedStringBuilderAppendString: MethodInfo? = null
    private static cachedStringBuilderAppendObject: MethodInfo? = null
    private static cachedStaticObjectEquals: MethodInfo? = null
    private static cachedObjectGetType: MethodInfo? = null
    private static cachedObjectEquals: MethodInfo? = null
    private static cachedObjectToString: MethodInfo? = null
    private static cachedMemberwiseClone: MethodInfo? = null
    private static cachedEqualityComparerDef: Type? = null

    // PASS 0e owns the complete record value-member decision and emission sequence. The input row
    // remains the declaration selector, while the parallel definition row supplies the live builders
    // and registries populated by the preceding declaration passes.
    static func EmitRecordValueMembers(structs: IReadOnlyList<ColumnarStructInput>, definitions: ColumnarStructDef[], table: ColumnarStructuralTypeReferenceTable) {
        s := 0
        while s < structs.Count {
            input := structs[s]
            if input.IsRecord {
                def := definitions[s]
                if def.GenericParameters == null {
                    fieldsBaked := true
                    fieldNames := def.FieldOrder
                    fieldIndex := 0
                    while fieldIndex < fieldNames.Length {
                        fieldName := fieldNames[fieldIndex]
                        field := def.Fields[fieldName]
                        fieldType := field.FieldType
                        if RuntimeTypeShapeFacts.ContainsBuilderBoundType(fieldType) {
                            fieldsBaked = false
                            break
                        }
                        fieldIndex = fieldIndex + 1
                    }

                    if fieldsBaked {
                        if !def.Methods.ContainsKey("Equals") {
                            equals := def.DefineSynthesizedRecordEquals()
                            equalsPlan := BuildEqualsPlan(def, table)
                            equalsIl := equals.GetILGenerator()
                            ColumnarCodePlanExecutor.Execute(equalsPlan, equalsIl)
                        }

                        if !def.Methods.ContainsKey("GetHashCode") {
                            hash := def.DefineSynthesizedRecordGetHashCode()
                            hashPlan := BuildGetHashCodePlan(def, table)
                            hashIl := hash.GetILGenerator()
                            ColumnarCodePlanExecutor.Execute(hashPlan, hashIl)
                        }
                    }
                }

                // Only a reference record carries the public clone wrapper used by `with`. Generic
                // records need it as well: the body copies the runtime object and casts to this
                // record, without reading any field whose type is still a builder.
                if def.IsReference && def.RecordClone == null {
                    recordType := def.Builder
                    cloneReturnType: System.Type = recordType
                    if def.GenericParameters != null {
                        genericArguments := new Type[def.GenericParameterNames.Length]
                        for i := 0; i < genericArguments.Length; i++ {
                            genericArguments[i] = def.GenericParameters[def.GenericParameterNames[i]]
                        }
                        // A member on Box<T> has the constructed self type Box<!0> in its signature;
                        // the open TypeBuilder itself is only the generic definition.
                        cloneReturnType = recordType.MakeGenericType(genericArguments)
                    }
                    clone := recordType.DefineMethod(
                        "<Clone>$",
                        MethodAttributes.Public | MethodAttributes.HideBySig,
                        cloneReturnType,
                        System.Type.EmptyTypes
                    )
                    if def.GenericParameters == null {
                        clonePlan := BuildClonePlan(def, table)
                        cloneIl := clone.GetILGenerator()
                        ColumnarCodePlanExecutor.Execute(clonePlan, cloneIl)
                    } else {
                        cloneIl := clone.GetILGenerator()
                        cloneIl.Emit(OpCodes.Ldarg_0)
                        cloneIl.Emit(OpCodes.Call, MemberwiseCloneMethod())
                        cloneIl.Emit(OpCodes.Castclass, cloneReturnType)
                        cloneIl.Emit(OpCodes.Ret)
                    }
                    def.RecordClone = clone
                }

                EmitRecordEqualityOperators(def)
                EmitRecordToString(def)
            }
            s = s + 1
        }
    }

    // THE RECORD'S OWN TYPE AS ITS MEMBERS SEE IT: the builder itself, or for `Box<T>` the builder
    // closed over its own type parameters, which is the type a member's signature has to name.
    static func RecordSelfType(def: ColumnarStructDef): Type {
        recordType: Type = def.Builder
        if def.GenericParameters == null {
            return recordType
        }

        genericArguments := new Type[def.GenericParameterNames.Length]
        for i := 0; i < genericArguments.Length; i++ {
            genericArguments[i] = def.GenericParameters[def.GenericParameterNames[i]]
        }
        return def.Builder.MakeGenericType(genericArguments)
    }

    // `==` AND `!=` ARE VALUE EQUALITY ON A RECORD, defined in terms of its `Equals` (C# §15.16.3:
    // `(object)left == right || (left is not null && left.Equals(right))`). Before these existed the
    // operators fell through to reference identity on a record class — `a == b` was False for two
    // records whose `a.Equals(b)` was True — and a record struct had no `==` at all.
    //
    // They are ordinary `op_Equality`/`op_Inequality` statics registered with the declaration's other
    // static members, so the source-operator resolution every user-declared operator goes through
    // selects them, and another assembly's C# sees the same operators a C# record has. A record that
    // declares its own `==` keeps it.
    //
    // A record CLASS is `left` and `right` the same reference (True), either one null (False), then —
    // unless the record declares its own `Equals` — the two runtime types the same (C#'s
    // `EqualityContract`), then the left operand's virtual `Equals(object)`. The runtime-type test keeps
    // `==` symmetric across record inheritance: a base and a derived record held as the base type are
    // never equal, in either order, whatever the left operand's `Equals` would say about a subclass.
    //
    // A record that declares its own TYPED `Equals(other: R?)` is compared by THAT method, exactly as C#
    // compiles `==` on such a record: `(object)left == right || (left is not null && left.Equals(right))`
    // for a class, and `left.Equals(right)` for a struct. `a.Equals(b)` and `a == b` therefore never
    // disagree. A record that declares only `Equals(object)` gets `object.Equals(left, right)` (class) or
    // the constrained `Equals(object)` call (struct), which reach the user's override.
    static func EmitRecordEqualityOperators(def: ColumnarStructDef) {
        selfType := RecordSelfType(def)
        typedEquals := UserTypedEquals(def, selfType)
        if typedEquals != null {
            EmitObjectEqualsForwarder(def, selfType, typedEquals)
        }

        if def.StaticMethods.ContainsKey("op_Equality") || def.StaticMethods.ContainsKey("op_Inequality") {
            return
        }

        EmitRecordEqualityOperator(def, selfType, typedEquals, "op_Equality", false)
        EmitRecordEqualityOperator(def, selfType, typedEquals, "op_Inequality", true)
    }

    static func EmitRecordEqualityOperator(def: ColumnarStructDef, selfType: Type, typedEquals: ColumnarInstanceMethodDef?, name: string, negate: bool) {
        parameterTypes := new Type[](2)
        parameterTypes[0] = selfType
        parameterTypes[1] = selfType
        method := def.Builder.DefineMethod(
            name,
            MethodAttributes.Public | MethodAttributes.Static | MethodAttributes.HideBySig | MethodAttributes.SpecialName,
            typeof(bool),
            parameterTypes
        )
        method.DefineParameter(1, ParameterAttributes.None, "left")
        method.DefineParameter(2, ParameterAttributes.None, "right")
        il := method.GetILGenerator()
        if typedEquals != null {
            EmitTypedEqualsComparison(il, def, selfType, typedEquals)
        } else if def.IsReference {
            if UserDeclaresEquals(def) {
                il.Emit(OpCodes.Ldarg_0)
                il.Emit(OpCodes.Ldarg_1)
                il.Emit(OpCodes.Call, StaticObjectEqualsMethod())
            } else {
                EmitRecordClassEqualityBody(il)
            }
        } else {
            il.Emit(OpCodes.Ldarga_S, (byte)0)
            il.Emit(OpCodes.Ldarg_1)
            il.Emit(OpCodes.Box, selfType)
            il.Emit(OpCodes.Constrained, selfType)
            il.Emit(OpCodes.Callvirt, InstanceObjectMethod("Equals", 1))
        }
        if negate {
            il.Emit(OpCodes.Ldc_I4_0)
            il.Emit(OpCodes.Ceq)
        }
        il.Emit(OpCodes.Ret)

        definition := new ColumnarStaticMethodDef(method, parameterTypes, new int[](2), typeof(bool))
        overloads := new List<ColumnarStaticMethodDef>()
        overloads.Add(definition)
        def.StaticMethods[name] = overloads
    }

    // THE RECORD'S OWN `Equals(other: R?)`, when its source declares one: the instance `Equals` taking
    // exactly one value parameter of the record's own type (`R?` on a struct is `Nullable<R>`).
    static func UserTypedEquals(def: ColumnarStructDef, selfType: Type): ColumnarInstanceMethodDef? {
        if def.RecordEquals != null {
            return null
        }
        overloads: List<ColumnarInstanceMethodDef>? = null
        if !def.MethodOverloads.TryGetValue("Equals", out overloads) || overloads == null {
            single: ColumnarInstanceMethodDef? = null
            if !def.Methods.TryGetValue("Equals", out single) || single == null {
                return null
            }
            overloads = new List<ColumnarInstanceMethodDef>()
            overloads.Add(single)
        }
        for candidate in overloads {
            if candidate.Builder == null || candidate.Builder.IsStatic || candidate.ReturnType != typeof(bool) || candidate.ParamTypes.Length != 1 {
                continue
            }
            if candidate.ParamModifierKinds.Length > 0 && candidate.ParamModifierKinds[0] != 0 {
                continue
            }
            parameterType := candidate.ParamTypes[0]
            if IsRecordSelfType(parameterType, def, selfType) || (!def.IsReference && IsNullableOfRecordSelf(parameterType, def, selfType)) {
                return candidate
            }
        }
        return null
    }

    static func IsRecordSelfType(candidate: Type, def: ColumnarStructDef, selfType: Type): bool {
        if candidate == null {
            return false
        }
        if Object.ReferenceEquals(candidate, selfType) || Object.ReferenceEquals(candidate, def.Builder) {
            return true
        }
        if def.GenericParameters == null || !candidate.IsGenericType || candidate.IsGenericTypeDefinition || !Object.ReferenceEquals(candidate.GetGenericTypeDefinition(), def.Builder) {
            return false
        }
        arguments := candidate.GetGenericArguments()
        if arguments.Length != def.GenericParameterNames.Length {
            return false
        }
        for i := 0; i < arguments.Length; i++ {
            if !Object.ReferenceEquals(arguments[i], def.GenericParameters[def.GenericParameterNames[i]]) {
                return false
            }
        }
        return true
    }

    static func IsNullableOfRecordSelf(candidate: Type, def: ColumnarStructDef, selfType: Type): bool {
        if candidate == null || !candidate.IsGenericType || candidate.IsGenericTypeDefinition || candidate.GetGenericTypeDefinition() != ColumnarTypeEquivalenceFacts.RequiredNullableDefinition() {
            return false
        }
        return IsRecordSelfType(candidate.GetGenericArguments()[0], def, selfType)
    }

    // The user's typed `Equals` as a body of `selfType` calls it: on a generic record, through the
    // record's own instantiation.
    static func TypedEqualsHandle(def: ColumnarStructDef, selfType: Type, typedEquals: ColumnarInstanceMethodDef): MethodInfo {
        if def.GenericParameters == null {
            return typedEquals.Builder
        }
        return TypeBuilder.GetMethod(selfType, typedEquals.Builder)
    }

    // Loads the operator's right operand as the typed `Equals` parameter takes it: as is, or wrapped in
    // `Nullable<R>` for a record struct whose `Equals` takes `R?`.
    static func EmitTypedEqualsArgument(il: ILGenerator, def: ColumnarStructDef, selfType: Type, typedEquals: ColumnarInstanceMethodDef) {
        parameterType := typedEquals.ParamTypes[0]
        if !def.IsReference && IsNullableOfRecordSelf(parameterType, def, selfType) {
            constructorTypes := new Type[](1)
            constructorTypes[0] = selfType
            nullableDefinition := ColumnarTypeEquivalenceFacts.RequiredNullableDefinition()
            nullableType := nullableDefinition.MakeGenericType(constructorTypes)
            nullableConstructor := TypeBuilder.GetConstructor(nullableType, nullableDefinition.GetConstructors()[0])
            il.Emit(OpCodes.Newobj, nullableConstructor)
        }
    }

    // `==` over the user's typed `Equals`, leaving the bool on the stack. Class:
    // `ldarg.0; ldarg.1; beq T; ldarg.0; brfalse F; ldarg.0; ldarg.1; callvirt Equals(R); br D;
    //  T: ldc.i4.1; br D; F: ldc.i4.0; D:`. Struct: `ldarga.s 0; ldarg.1; [newobj R?]; call Equals`.
    static func EmitTypedEqualsComparison(il: ILGenerator, def: ColumnarStructDef, selfType: Type, typedEquals: ColumnarInstanceMethodDef) {
        equalsMethod := TypedEqualsHandle(def, selfType, typedEquals)
        if !def.IsReference {
            il.Emit(OpCodes.Ldarga_S, (byte)0)
            il.Emit(OpCodes.Ldarg_1)
            EmitTypedEqualsArgument(il, def, selfType, typedEquals)
            il.Emit(OpCodes.Call, equalsMethod)
            return
        }

        returnTrue := il.DefineLabel()
        returnFalse := il.DefineLabel()
        done := il.DefineLabel()
        il.Emit(OpCodes.Ldarg_0)
        il.Emit(OpCodes.Ldarg_1)
        il.Emit(OpCodes.Beq, returnTrue)
        il.Emit(OpCodes.Ldarg_0)
        il.Emit(OpCodes.Brfalse, returnFalse)
        il.Emit(OpCodes.Ldarg_0)
        il.Emit(OpCodes.Ldarg_1)
        il.Emit(OpCodes.Callvirt, equalsMethod)
        il.Emit(OpCodes.Br, done)
        il.MarkLabel(returnTrue)
        il.Emit(OpCodes.Ldc_I4_1)
        il.Emit(OpCodes.Br, done)
        il.MarkLabel(returnFalse)
        il.Emit(OpCodes.Ldc_I4_0)
        il.MarkLabel(done)
    }

    // A RECORD WITH ITS OWN `Equals(other: R?)` ALSO ANSWERS `Equals(object)` WITH IT, the override C#
    // synthesizes for every record (§15.16.3): `Equals(object obj) => Equals(obj as R)`. Without it
    // `object.Equals(a, b)`, `List.Contains` and a dictionary key compared two such records by
    // reference while `a.Equals(b)` compared their values. A record that declares `Equals(object)`
    // itself keeps it. The override is not registered among the record's callable methods: source calls
    // `Equals` with the overloads the record declares, and this one is reached by virtual dispatch.
    static func EmitObjectEqualsForwarder(def: ColumnarStructDef, selfType: Type, typedEquals: ColumnarInstanceMethodDef) {
        overloads: List<ColumnarInstanceMethodDef>? = null
        if def.MethodOverloads.TryGetValue("Equals", out overloads) && overloads != null {
            for candidate in overloads {
                if candidate.ParamTypes.Length == 1 && candidate.ParamTypes[0] == typeof(object) {
                    return
                }
            }
        }

        parameterTypes := new Type[](1)
        parameterTypes[0] = typeof(object)
        method := def.Builder.DefineMethod("Equals", (MethodAttributes)198, typeof(bool), parameterTypes)
        method.DefineParameter(1, ParameterAttributes.None, "obj")
        il := method.GetILGenerator()
        equalsMethod := TypedEqualsHandle(def, selfType, typedEquals)
        if def.IsReference {
            il.Emit(OpCodes.Ldarg_0)
            il.Emit(OpCodes.Ldarg_1)
            il.Emit(OpCodes.Isinst, selfType)
            il.Emit(OpCodes.Callvirt, equalsMethod)
            il.Emit(OpCodes.Ret)
            return
        }

        returnFalse := il.DefineLabel()
        il.Emit(OpCodes.Ldarg_1)
        il.Emit(OpCodes.Isinst, selfType)
        il.Emit(OpCodes.Brfalse, returnFalse)
        il.Emit(OpCodes.Ldarg_0)
        il.Emit(OpCodes.Ldarg_1)
        il.Emit(OpCodes.Unbox_Any, selfType)
        EmitTypedEqualsArgument(il, def, selfType, typedEquals)
        il.Emit(OpCodes.Call, equalsMethod)
        il.Emit(OpCodes.Ret)
        il.MarkLabel(returnFalse)
        il.Emit(OpCodes.Ldc_I4_0)
        il.Emit(OpCodes.Ret)
    }

    static func UserDeclaresEquals(def: ColumnarStructDef): bool {
        if def.RecordEquals != null {
            return false
        }
        return def.Methods.ContainsKey("Equals") || def.MethodOverloads.ContainsKey("Equals")
    }

    // `ldarg.0; ldarg.1; beq T; ldarg.0; brfalse F; ldarg.1; brfalse F; ldarg.0; callvirt GetType;
    //  ldarg.1; callvirt GetType; call Type.op_Equality; brfalse F; ldarg.0; ldarg.1;
    //  callvirt Equals(object); br D; T: ldc.i4.1; br D; F: ldc.i4.0; D:` — leaves the bool on the stack.
    static func EmitRecordClassEqualityBody(il: ILGenerator) {
        returnTrue := il.DefineLabel()
        returnFalse := il.DefineLabel()
        done := il.DefineLabel()
        getType := InstanceObjectMethod("GetType", 0)
        il.Emit(OpCodes.Ldarg_0)
        il.Emit(OpCodes.Ldarg_1)
        il.Emit(OpCodes.Beq, returnTrue)
        il.Emit(OpCodes.Ldarg_0)
        il.Emit(OpCodes.Brfalse, returnFalse)
        il.Emit(OpCodes.Ldarg_1)
        il.Emit(OpCodes.Brfalse, returnFalse)
        il.Emit(OpCodes.Ldarg_0)
        il.Emit(OpCodes.Callvirt, getType)
        il.Emit(OpCodes.Ldarg_1)
        il.Emit(OpCodes.Callvirt, getType)
        il.Emit(OpCodes.Call, TypeEqualityOperator())
        il.Emit(OpCodes.Brfalse, returnFalse)
        il.Emit(OpCodes.Ldarg_0)
        il.Emit(OpCodes.Ldarg_1)
        il.Emit(OpCodes.Callvirt, InstanceObjectMethod("Equals", 1))
        il.Emit(OpCodes.Br, done)
        il.MarkLabel(returnTrue)
        il.Emit(OpCodes.Ldc_I4_1)
        il.Emit(OpCodes.Br, done)
        il.MarkLabel(returnFalse)
        il.Emit(OpCodes.Ldc_I4_0)
        il.MarkLabel(done)
    }

    static func TypeEqualityOperator(): MethodInfo {
        if cachedTypeEqualityOperator != null {
            return cachedTypeEqualityOperator
        }
        parameterTypes := new Type[](2)
        parameterTypes[0] = typeof(Type)
        parameterTypes[1] = typeof(Type)
        method := typeof(Type).GetMethod("op_Equality", parameterTypes)
        if method == null {
            throw new InvalidOperationException("System.Type.op_Equality(Type, Type) was not found.")
        }
        cachedTypeEqualityOperator = method
        return method
    }

    // A RECORD PRINTS ITS MEMBERS: `Point { X = 1, Y = 2 }`, and `Point { }` with none to print — the
    // text C# gives a record (§15.16.6, `PrintMembers`). Before this `print a`, `a.ToString()` and
    // `$"{a}"` all printed the bare type name, which is `object.ToString` and says nothing about the
    // value a record exists to carry.
    //
    // The members are the record's PUBLIC instance state, base record first: its public fields and
    // get/set auto-properties in declaration order, then its other public readable properties. A
    // private member is not printed, as in C#. Each value is appended through
    // `StringBuilder.Append(object)`, boxing a value or type-parameter member, so a nested record
    // prints through its own `ToString` and a null prints nothing. A record that declares its own
    // `ToString` keeps it, and a record with a member whose type cannot be boxed (a pointer or a
    // by-ref) keeps `object.ToString` rather than printing part of itself.
    static func EmitRecordToString(def: ColumnarStructDef) {
        existingOverloads: List<ColumnarInstanceMethodDef>? = null
        if def.MethodOverloads.TryGetValue("ToString", out existingOverloads) && existingOverloads != null {
            for candidate in existingOverloads {
                if candidate.ParamTypes.Length == 0 && !candidate.Builder.IsGenericMethod {
                    return
                }
            }
        } else {
            singleToString: ColumnarInstanceMethodDef? = null
            if def.Methods.TryGetValue("ToString", out singleToString) && singleToString != null {
                if singleToString.ParamTypes.Length == 0 && !singleToString.Builder.IsGenericMethod {
                    return
                }
            }
        }

        names := new List<string>()
        members := new List<MemberInfo>()
        memberTypes := new List<Type>()
        if !CollectPrintedMembers(def, RecordSelfType(def), names, members, memberTypes) {
            return
        }

        appendString := StringBuilderAppend(typeof(string))
        appendObject := StringBuilderAppend(typeof(object))
        method := def.Builder.DefineMethod("ToString", (MethodAttributes)198, typeof(string), new Type[](0))
        il := method.GetILGenerator()
        builderConstructor := StringBuilderConstructor()
        il.Emit(OpCodes.Newobj, builderConstructor)
        il.Emit(OpCodes.Ldstr, RecordPrintedName(def) + " { ")
        il.Emit(OpCodes.Callvirt, appendString)
        index := 0
        while index < members.Count {
            separator := ""
            if index > 0 {
                separator = ", "
            }
            il.Emit(OpCodes.Ldstr, separator + names[index] + " = ")
            il.Emit(OpCodes.Callvirt, appendString)
            il.Emit(OpCodes.Ldarg_0)
            field := members[index] as FieldInfo
            if field != null {
                il.Emit(OpCodes.Ldfld, field)
            } else {
                getter := members[index] as MethodInfo
                if def.IsReference {
                    il.Emit(OpCodes.Callvirt, getter)
                } else {
                    il.Emit(OpCodes.Call, getter)
                }
            }
            memberType := memberTypes[index]
            if memberType.IsValueType || memberType.IsGenericParameter {
                il.Emit(OpCodes.Box, memberType)
            }
            il.Emit(OpCodes.Callvirt, appendObject)
            index = index + 1
        }
        closing := " }"
        if members.Count == 0 {
            closing = "}"
        }
        il.Emit(OpCodes.Ldstr, closing)
        il.Emit(OpCodes.Callvirt, appendString)
        il.Emit(OpCodes.Callvirt, InstanceObjectMethod("ToString", 0))
        il.Emit(OpCodes.Ret)

        definition := new ColumnarInstanceMethodDef(method, new Type[](0), new int[](0), typeof(string))
        overloads := existingOverloads
        if overloads == null {
            overloads = new List<ColumnarInstanceMethodDef>()
            singleExisting: ColumnarInstanceMethodDef? = null
            if def.Methods.TryGetValue("ToString", out singleExisting) && singleExisting != null {
                overloads.Add(singleExisting)
            }
        }
        overloads.Add(definition)
        if !def.Methods.ContainsKey("ToString") {
            def.Methods["ToString"] = definition
        }
        def.MethodOverloads["ToString"] = overloads
    }

    // The members `ToString` prints, as the handles a body of `selfType` reads them through. A base
    // RECORD's members come first, read through the same `this`; a generic base is read through the
    // instantiation the derived record names. Answers false when a member's type cannot be printed.
    static func CollectPrintedMembers(def: ColumnarStructDef, selfType: Type, names: List<string>, members: List<MemberInfo>, memberTypes: List<Type>): bool {
        closed := def.GenericParameters != null
        // A generic record's members are read through `selfType`, so their types are the declared ones
        // closed over `selfType`'s arguments: `V: T` read through `Base<int>` is an `int`, and through
        // `Base<W>` inside `Mid<U, W>` it is Mid's `W`. Boxing the declared `T` instead names a type
        // parameter that does not exist in the reading body, which is invalid IL.
        typeParameters := new Type[](0)
        typeArguments := new Type[](0)
        if closed {
            genericParams := def.GenericParameters
            if genericParams == null {
                return false
            }
            typeParameters = new Type[def.GenericParameterNames.Length]
            for p := 0; p < typeParameters.Length; p++ {
                typeParameters[p] = genericParams[def.GenericParameterNames[p]]
            }
            typeArguments = selfType.GetGenericArguments()
            if typeArguments.Length != typeParameters.Length {
                return false
            }
        }
        baseDef := def.BaseDef
        if baseDef != null && baseDef.IsRecord {
            baseType := def.Builder.BaseType
            if baseType == null {
                return false
            }
            resolvedBaseType: Type = baseType
            if closed {
                closedBaseType: Type? = null
                if !ColumnarGenericConstraintPlanner.TrySubstituteGenericTypeArguments(typeParameters, typeArguments, resolvedBaseType, out closedBaseType) || closedBaseType == null {
                    return false
                }
                resolvedBaseType = closedBaseType
            }
            if !CollectPrintedMembers(baseDef, resolvedBaseType, names, members, memberTypes) {
                return false
            }
        }
        // FieldOrder is source metadata and may name a member that has no field builder of its own;
        // only a declared field is printed from this list.
        for fieldName in def.FieldOrder {
            field: FieldBuilder? = null
            if !def.Fields.TryGetValue(fieldName, out field) || field == null {
                continue
            }
            if field.IsStatic || def.AutoPropertyBackingFields.Contains(fieldName) {
                continue
            }
            if !field.IsPublic && !def.SettableAutoProperties.ContainsKey(fieldName) {
                continue
            }
            fieldType := field.FieldType
            if fieldType.IsPointer || fieldType.IsByRef {
                return false
            }
            if closed {
                closedFieldType: Type? = null
                if !ColumnarGenericConstraintPlanner.TrySubstituteGenericTypeArguments(typeParameters, typeArguments, fieldType, out closedFieldType) || closedFieldType == null {
                    return false
                }
                fieldType = closedFieldType
            }
            names.Add(fieldName)
            if closed {
                members.Add(TypeBuilder.GetField(selfType, field))
            } else {
                members.Add(field)
            }
            memberTypes.Add(fieldType)
        }

        for entry in def.Properties {
            property := entry.Value
            getter := property.Getter
            if getter == null || !getter.IsPublic || getter.IsStatic || property.GetterParameterCount != 0 {
                continue
            }
            propertyType := property.PropertyType
            if propertyType.IsPointer || propertyType.IsByRef {
                return false
            }
            if closed {
                closedPropertyType: Type? = null
                if !ColumnarGenericConstraintPlanner.TrySubstituteGenericTypeArguments(typeParameters, typeArguments, propertyType, out closedPropertyType) || closedPropertyType == null {
                    return false
                }
                propertyType = closedPropertyType
            }
            names.Add(entry.Key)
            if closed {
                members.Add(TypeBuilder.GetMethod(selfType, getter))
            } else {
                members.Add(getter)
            }
            memberTypes.Add(propertyType)
        }

        return true
    }

    // The name a record prints: its simple CLR name, without a namespace or a generic arity suffix —
    // `Box<T>` prints as `Box`, the name C# prints.
    static func RecordPrintedName(def: ColumnarStructDef): string {
        name := def.Builder.Name
        tick := name.IndexOf('`')
        if tick >= 0 {
            name = name.Substring(0, tick)
        }
        return name
    }

    static func StringBuilderConstructor(): ConstructorInfo {
        if cachedStringBuilderCtor != null {
            return cachedStringBuilderCtor
        }
        ctor := typeof(System.Text.StringBuilder).GetConstructor(new Type[](0))
        if ctor == null {
            throw new InvalidOperationException("System.Text.StringBuilder exposes no parameterless constructor.")
        }
        cachedStringBuilderCtor = ctor
        return ctor
    }

    static func StringBuilderAppend(argumentType: Type): MethodInfo {
        if argumentType == typeof(string) && cachedStringBuilderAppendString != null {
            return cachedStringBuilderAppendString
        }
        if argumentType == typeof(object) && cachedStringBuilderAppendObject != null {
            return cachedStringBuilderAppendObject
        }
        parameterTypes := new Type[](1)
        parameterTypes[0] = argumentType
        method := typeof(System.Text.StringBuilder).GetMethod("Append", parameterTypes)
        if method == null {
            throw new InvalidOperationException("System.Text.StringBuilder exposes no Append(" + argumentType.Name + ").")
        }
        if argumentType == typeof(string) {
            cachedStringBuilderAppendString = method
        } else if argumentType == typeof(object) {
            cachedStringBuilderAppendObject = method
        }
        return method
    }

    static func StaticObjectEqualsMethod(): MethodInfo {
        if cachedStaticObjectEquals != null {
            return cachedStaticObjectEquals
        }
        parameterTypes := new Type[](2)
        parameterTypes[0] = typeof(object)
        parameterTypes[1] = typeof(object)
        method := typeof(object).GetMethod("Equals", parameterTypes)
        if method == null || !method.IsStatic {
            throw new InvalidOperationException("System.Object.Equals(object, object) was not found.")
        }
        cachedStaticObjectEquals = method
        return method
    }

    static func InstanceObjectMethod(name: string, parameterCount: int): MethodInfo {
        if name == "GetType" && parameterCount == 0 && cachedObjectGetType != null {
            return cachedObjectGetType
        }
        if name == "Equals" && parameterCount == 1 && cachedObjectEquals != null {
            return cachedObjectEquals
        }
        if name == "ToString" && parameterCount == 0 && cachedObjectToString != null {
            return cachedObjectToString
        }
        candidates := typeof(object).GetMethods(BindingFlags.Instance | BindingFlags.Public)
        for candidate in candidates {
            if candidate.Name == name && candidate.GetParameters().Length == parameterCount {
                if name == "GetType" && parameterCount == 0 {
                    cachedObjectGetType = candidate
                } else if name == "Equals" && parameterCount == 1 {
                    cachedObjectEquals = candidate
                } else if name == "ToString" && parameterCount == 0 {
                    cachedObjectToString = candidate
                }
                return candidate
            }
        }
        throw new InvalidOperationException("System.Object." + name + " was not found.")
    }

    // `ldarg.1; brfalse RF; ldarg.1; isinst T; dup; brtrue CF; pop; br RF;
    //  CF: [unbox.any T]; stloc other; {per field: call Default; ldarg.0; ldfld f; ldloc other;
    //  ldfld f; callvirt Equals; brfalse RF}; ldc.i4.1; ret; RF: ldc.i4.0; ret`
    //
    // A record STRUCT unboxes the `isinst` result before the typed store; a record CLASS stores the
    // reference directly. That single arm is the whole difference between the two shapes.
    static func BuildEqualsPlan(def: ColumnarStructDef, table: ColumnarStructuralTypeReferenceTable): ColumnarCodePlan {
        RequireRecordDef(def)
        recordType := def.Builder
        isReference := def.IsReference
        fieldNames := def.FieldOrder
        plan := new ColumnarCodePlan()
        plan.PrepareMethodBody()
        recordTypeIndex := plan.AddType(table.SelectSourceDefinition(def.DeclaredTypeName, recordType), table)
        thisArgument := plan.AddArgument(0, recordTypeIndex, !isReference)
        otherArgument := plan.AddArgument(1, plan.AddType(table.SelectRuntimeType(typeof(object)), table), false)
        otherLocal := plan.DeclarePlanLocal(recordTypeIndex)
        returnFalse := plan.DefineLabel()
        compareFields := plan.DefineLabel()

        plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), otherArgument)
        plan.AppendLabelInstruction(ColumnarCodePlanContract.Brfalse(), returnFalse)
        plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), otherArgument)
        plan.AppendTypeInstruction(ColumnarCodePlanContract.Isinst(), recordTypeIndex)
        plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Dup())
        plan.AppendLabelInstruction(ColumnarCodePlanContract.Brtrue(), compareFields)
        // The `dup` kept a copy alive for the test; the failing path discards it. A body is a statement
        // sequence, so the discard has to be explicit — this is the `pop` row B1 added.
        plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Pop())
        plan.AppendLabelInstruction(ColumnarCodePlanContract.Br(), returnFalse)

        plan.AppendMarkLabel(compareFields)
        if !isReference {
            plan.AppendTypeInstruction(ColumnarCodePlanContract.UnboxAny(), recordTypeIndex)
        }
        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), otherLocal)

        for fieldName in fieldNames {
            field := def.Fields[fieldName]
            fieldType := field.FieldType
            comparerType := ComparerTypeFor(fieldType)
            fieldPool := plan.AddField(field)
            plan.AppendMethodInstruction(ColumnarCodePlanContract.Call(), plan.AddMethod(ComparerDefaultGetter(comparerType)))
            plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), thisArgument)
            plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), fieldPool)
            plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), otherLocal)
            plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), fieldPool)
            plan.AppendMethodInstruction(ColumnarCodePlanContract.Callvirt(), plan.AddMethod(ComparerEqualsMethod(comparerType, fieldType)))
            plan.AppendLabelInstruction(ColumnarCodePlanContract.Brfalse(), returnFalse)
        }

        plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.LdcI4_1())
        plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Ret())
        plan.AppendMarkLabel(returnFalse)
        plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.LdcI4_0())
        plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Ret())
        plan.CompleteMethodBody(typeof(bool))
        return plan
    }

    // `ldc.i4 17; stloc acc; {per field: ldloc acc; ldc.i4 23; mul; call Default; ldarg.0; ldfld f;
    //  callvirt GetHashCode; add; stloc acc}; ldloc acc; ret`
    //
    // The two constants take the FULL `ldc.i4` form, not `ldc.i4.s`: `ILGenerator.Emit(OpCode, int)`
    // does not narrow, so the plan reproduces the hand-written encoding exactly.
    static func BuildGetHashCodePlan(def: ColumnarStructDef, table: ColumnarStructuralTypeReferenceTable): ColumnarCodePlan {
        RequireRecordDef(def)
        recordType := def.Builder
        isReference := def.IsReference
        fieldNames := def.FieldOrder
        plan := new ColumnarCodePlan()
        plan.PrepareMethodBody()
        recordTypeIndex := plan.AddType(table.SelectSourceDefinition(def.DeclaredTypeName, recordType), table)
        thisArgument := plan.AddArgument(0, recordTypeIndex, !isReference)
        accumulator := plan.DeclarePlanLocal(plan.AddType(table.SelectRuntimeType(typeof(int)), table))

        plan.AppendInt32Instruction(ColumnarCodePlanContract.LdcI4(), plan.AddInt32(17))
        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), accumulator)

        for fieldName in fieldNames {
            field := def.Fields[fieldName]
            fieldType := field.FieldType
            comparerType := ComparerTypeFor(fieldType)
            plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), accumulator)
            plan.AppendInt32Instruction(ColumnarCodePlanContract.LdcI4(), plan.AddInt32(23))
            plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Mul())
            plan.AppendMethodInstruction(ColumnarCodePlanContract.Call(), plan.AddMethod(ComparerDefaultGetter(comparerType)))
            plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), thisArgument)
            plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), plan.AddField(field))
            plan.AppendMethodInstruction(ColumnarCodePlanContract.Callvirt(), plan.AddMethod(ComparerHashMethod(comparerType, fieldType)))
            plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Add())
            plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), accumulator)
        }

        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), accumulator)
        plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Ret())
        plan.CompleteMethodBody(typeof(int))
        return plan
    }

    // `ldarg.0; call object::MemberwiseClone; castclass T; ret`
    //
    // Only a record CLASS gets a `<Clone>$`: it is the copy source for the ReferenceClone strategy of a
    // record-class `with`. A record STRUCT is copied by plain value assignment and, exactly like a C#
    // record struct, carries none — calling an instance clone method through `callvirt` on a value is
    // unverifiable.
    static func BuildClonePlan(def: ColumnarStructDef, table: ColumnarStructuralTypeReferenceTable): ColumnarCodePlan {
        RequireRecordDef(def)
        recordType := def.Builder
        plan := new ColumnarCodePlan()
        plan.PrepareMethodBody()
        recordTypeIndex := plan.AddType(table.SelectSourceDefinition(def.DeclaredTypeName, recordType), table)
        thisArgument := plan.AddArgument(0, recordTypeIndex, false)

        plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), thisArgument)
        plan.AppendMethodInstruction(ColumnarCodePlanContract.Call(), plan.AddMethod(MemberwiseCloneMethod()))
        plan.AppendTypeInstruction(ColumnarCodePlanContract.Castclass(), recordTypeIndex)
        plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Ret())
        plan.CompleteMethodBody(recordType)
        return plan
    }

    static func RequireRecordDef(def: ColumnarStructDef) {
        if def == null {
            throw new InvalidOperationException("A record value-member plan needs its record definition.")
        }
        // The synthesis driver's guard keeps every TypeBuilder operand below a storable plan type, so
        // it is re-asserted here rather than assumed: ValidateStorableType refuses a generic type
        // definition. Generic records use the direct `<Clone>$` body and never enter these plans.
        if def.GenericParameters != null {
            throw new InvalidOperationException("A generic record definition never reaches record value-member synthesis.")
        }
    }

    static func ComparerTypeFor(fieldType: Type): Type {
        definition := cachedEqualityComparerDef
        if definition == null {
            definition = RequiredRuntimeTypes.Find("System.Collections.Generic.EqualityComparer`1")
            if definition == null {
                throw new InvalidOperationException("System.Collections.Generic.EqualityComparer`1 was not found.")
            }
            cachedEqualityComparerDef = definition
        }
        arguments := new Type[](1)
        arguments[0] = fieldType
        return definition.MakeGenericType(arguments)
    }

    static func ComparerDefaultGetter(comparerType: Type): MethodInfo {
        property := comparerType.GetProperty("Default")
        if property == null {
            throw new InvalidOperationException("EqualityComparer<T> exposes no Default property.")
        }
        getter := property.GetGetMethod()
        if getter == null {
            throw new InvalidOperationException("EqualityComparer<T>.Default exposes no getter.")
        }
        return getter
    }

    static func ComparerEqualsMethod(comparerType: Type, fieldType: Type): MethodInfo {
        parameterTypes := new Type[](2)
        parameterTypes[0] = fieldType
        parameterTypes[1] = fieldType
        method := comparerType.GetMethod("Equals", parameterTypes)
        if method == null {
            throw new InvalidOperationException("EqualityComparer<T> exposes no Equals(T, T).")
        }
        return method
    }

    static func ComparerHashMethod(comparerType: Type, fieldType: Type): MethodInfo {
        parameterTypes := new Type[](1)
        parameterTypes[0] = fieldType
        method := comparerType.GetMethod("GetHashCode", parameterTypes)
        if method == null {
            throw new InvalidOperationException("EqualityComparer<T> exposes no GetHashCode(T).")
        }
        return method
    }

    // `MemberwiseClone` is PROTECTED, so the public `GetMethod(name)` lookup cannot see it and the
    // `(name, BindingFlags)` overload is not part of the emitter's modeled reflection surface. The
    // non-public instance method list is, so the member is found by name in that list.
    static func MemberwiseCloneMethod(): MethodInfo {
        if cachedMemberwiseClone != null {
            return cachedMemberwiseClone
        }
        candidates := typeof(object).GetMethods(BindingFlags.Instance | BindingFlags.NonPublic)
        for candidate in candidates {
            if candidate.Name == "MemberwiseClone" {
                parameters := candidate.GetParameters()
                if parameters.Length == 0 {
                    cachedMemberwiseClone = candidate
                    return candidate
                }
            }
        }
        throw new InvalidOperationException("System.Object.MemberwiseClone was not found.")
    }
}
