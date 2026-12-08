namespace NSharpLang.Compiler

import System
import System.Collections.Generic
import System.Text
import NSharpLang.Compiler.Ast
import NSharpLang.Compiler.Columnar


// The analyzer's type-reference resolution walk: the sole authority for turning a `TypeReference`
// into a `TypeInfo`, for every diagnostic that walk reports, and for every semantic-model and
// binding-map record it writes.
//
// Everything the walk consults is an N# owner handed in by argument — the scope stack, the
// declaration context, project discovery, the external metadata probe, the pure fact tables, the
// diagnostic sink, the semantic model and the binding map — so the walk names no compiler shell and
// there is no callback in either direction.
//
// THE EIGHT CHANNELS, in order, are the whole of `ResolveSimpleType`: the built-in name table, the
// scope stack, the current file's import aliases, a dotted nested type, project-wide discovery, a
// namespace alias resolved as a type, the referenced-assembly probe, and finally an unresolved
// `ExternalTypeInfo` placeholder. The order is behaviour: a local declaration shadows a project
// type, and a project type outranks a CLR type of the same name.
//
// THE TEN REPORT SITES it owns: NL201 for a claimed file alias, for an undotted simple name and for
// a generic name; NL207 for a multi-arity spelling and for an arity mismatch; NL103 for `var` used
// as a type and for a SoA row reference; NL306 and NL207 for a repeated and an over-wide anonymous
// union; and NL308 for an inaccessible project declaration.
//
// THE DEDUPE DISCIPLINE: the unresolved-reference set is keyed by (name, line, column) and is shared
// by all five NL201/NL207 sites AND by the two inaccessible-member reports the shell still owns
// outside this walk, so the first report at a position suppresses every later one there. The SoA-row
// set is separate because its report is not an unresolved-type report. Both are cleared once per
// analysis, and `reportUnresolvedTypes` starts every analysis OFF.
class AnalyzerTypeResolver {
    scopesValue: AnalyzerScopeStack
    declarationContextValue: AnalyzerDeclarationContext
    projectDiscoveryValue: AnalyzerProjectTypeDiscovery
    externalTypeProbeValue: AnalyzerExternalTypeProbe
    diagnosticsValue: AnalyzerDiagnosticSink
    usingAliasesValue: Dictionary<string, string>
    importedSymbolsByAliasValue: Dictionary<string, Dictionary<string, TypeInfo>>
    importedDeclarationsByAliasValue: Dictionary<string, Dictionary<string, SymbolDeclaration>>
    wellKnownTypesValue: AnalyzerWellKnownTypes?
    importUsageCreditValue: AnalyzerImportUsageCredit?
    semanticModelValue: SemanticModel
    bindingsValue: BindingMap
    currentFilePathValue: string?
    compilationUnitValue: CompilationUnit?
    reportUnresolvedTypesValue: bool
    reportQualifiedUnresolvedTypesValue: bool
    reportedUnresolvedTypeRefsValue: Dictionary<(Name: string, Line: int, Column: int), bool>
    reportedSoaRowTypeRefsValue: Dictionary<(Name: string, Line: int, Column: int), bool>

    constructor(scopes: AnalyzerScopeStack, declarationContext: AnalyzerDeclarationContext, projectDiscovery: AnalyzerProjectTypeDiscovery, externalTypeProbe: AnalyzerExternalTypeProbe, diagnostics: AnalyzerDiagnosticSink, usingAliases: Dictionary<string, string>, importedSymbolsByAlias: Dictionary<string, Dictionary<string, TypeInfo>>, importedDeclarationsByAlias: Dictionary<string, Dictionary<string, SymbolDeclaration>>, semanticModel: SemanticModel, bindings: BindingMap) {
        scopesValue = scopes
        declarationContextValue = declarationContext
        projectDiscoveryValue = projectDiscovery
        externalTypeProbeValue = externalTypeProbe
        diagnosticsValue = diagnostics
        usingAliasesValue = usingAliases
        importedSymbolsByAliasValue = importedSymbolsByAlias
        importedDeclarationsByAliasValue = importedDeclarationsByAlias
        wellKnownTypesValue = null
        importUsageCreditValue = null
        semanticModelValue = semanticModel
        bindingsValue = bindings
        currentFilePathValue = null
        compilationUnitValue = null
        reportUnresolvedTypesValue = false
        reportedUnresolvedTypeRefsValue = new Dictionary<(Name: string, Line: int, Column: int), bool>()
        reportedSoaRowTypeRefsValue = new Dictionary<(Name: string, Line: int, Column: int), bool>()
    }

    // The file being analysed, or null for in-memory text. Source declarations read from this file
    // carry it as their declaring file.
    func CurrentFilePath(): string? {
        return currentFilePathValue
    }

    // One call per analysis, from the analyzer's own reset block. The semantic model and the binding
    // map are REPLACED per analysis, not cleared, so they arrive here rather than being held from
    // construction.
    func BeginAnalysis(filePath: string?, unit: CompilationUnit?, semanticModel: SemanticModel, bindings: BindingMap) {
        currentFilePathValue = filePath
        compilationUnitValue = unit
        semanticModelValue = semanticModel
        bindingsValue = bindings
        reportUnresolvedTypesValue = false
        reportedUnresolvedTypeRefsValue.Clear()
        reportedSoaRowTypeRefsValue.Clear()
    }

    // A FUNCTION TYPE IS RESOLVED STRUCTURALLY, SO ITS WRITTEN NAME RESOLVES NOWHERE.
    //
    // `f: Func<int, int>` becomes a `FunctionTypeInfo` built from its parts; the spelling `Func` is
    // never looked up as a name, so no channel credits the import that supplies it and
    // `import System` beside a file whose only use of it was a delegate annotation read as dead. The
    // name is resolved here for the credit alone — positionless, so it reports nothing of its own —
    // and at the ARITY the reference writes, because `Func` exists in metadata only as ``Func`1``
    // and up.
    //
    // A hand-built reference carries no written name and asks nothing.
    func CreditWrittenDelegateName(functionReference: FunctionTypeReference, parameterCount: int, returnType: TypeInfo): TypeInfo? {
        writtenName := functionReference.WrittenName
        if writtenName.Length == 0 {
            return null
        }

        arity := parameterCount
        returnSimple := returnType as SimpleTypeInfo
        if returnSimple == null || returnSimple.Name != "void" {
            arity = arity + 1
        }

        return ResolveTypeNameWithArity(writtenName, arity, 0, 0)
    }

    // The well-known-type bag is rebuilt, never mutated, so the resolver is told about the new bag
    // rather than being rebuilt itself: rebuilding would drop the dedupe sets mid-analysis.
    func SetWellKnownTypes(wellKnownTypes: AnalyzerWellKnownTypes?) {
        wellKnownTypesValue = wellKnownTypes
    }

    // The import-usage ledger is told about, not constructed here, and it is OPTIONAL: a harness
    // that builds this resolver to ask what a name resolves to is not answering NL010, and a null
    // ledger costs it one null test per resolution.
    func SetImportUsageCredit(credit: AnalyzerImportUsageCredit?) {
        importUsageCreditValue = credit
    }

    // Resolves a type reference at a DECLARED-type position (parameter, return, field, property,
    // variable annotation, type alias, or `new` expression) and reports NL201 when a simple name
    // resolves through no channel. Only these positions opt in: pass-1 signature collection and lazy
    // cross-file member resolution run without generic type parameters in scope and must stay lenient
    // to avoid false positives.
    func ResolveDeclaredType(typeRef: TypeReference): TypeInfo {
        previous := reportUnresolvedTypesValue
        reportUnresolvedTypesValue = true
        resolved: TypeInfo = BuiltInTypes.Unknown
        try {
            resolved = ResolveType(typeRef)
        } finally {
            reportUnresolvedTypesValue = previous
        }

        return resolved
    }

    func ResolveTypeOfOperand(typeRef: TypeReference) {
        previous := reportQualifiedUnresolvedTypesValue
        reportQualifiedUnresolvedTypesValue = true
        resolved: TypeInfo = BuiltInTypes.Unknown
        try {
            resolved = ResolveDeclaredType(typeRef)
        } finally {
            reportQualifiedUnresolvedTypesValue = previous
        }

        problem := TypeOfOperandProblem(resolved)
        if problem == null {
            return
        }

        span := TypeReferenceFacts.GetStartSpan(typeRef)
        if span.IsValid && MarkUnresolvedTypeReported(TypeReferenceFacts.GetDisplayName(typeRef), span.StartLine, span.StartColumn) {
            diagnosticsValue.Report(ErrorCode.InvalidTypeArgument, problem, span.StartLine, span.StartColumn, null, span.Length)
        }
    }

    private static func TypeOfOperandProblem(resolved: TypeInfo): string? {
        if resolved is ByRefTypeInfo {
            return "A by-reference type is a parameter passing mode and cannot be used in 'typeof'."
        }

        array := resolved as ArrayTypeInfo
        if array != null {
            if IsTypeOfRefLike(array.ElementType) || array.ElementType is ByRefTypeInfo {
                return "An array cannot have a by-reference or ref-like element type."
            }
            return TypeOfOperandProblem(array.ElementType)
        }

        nullable := resolved as NullableTypeInfo
        if nullable != null {
            if IsTypeOfRefLike(nullable.InnerType) || nullable.InnerType is ByRefTypeInfo {
                return "A by-reference or ref-like type cannot be made nullable."
            }
            return TypeOfOperandProblem(nullable.InnerType)
        }

        tuple := resolved as TupleTypeInfo
        if tuple != null {
            for element in tuple.Elements {
                if IsTypeOfRefLike(element.Type) || element.Type is ByRefTypeInfo {
                    return "A tuple cannot contain a by-reference or ref-like element type."
                }
                problem := TypeOfOperandProblem(element.Type)
                if problem != null {
                    return problem
                }
            }
        }

        generic := resolved as GenericTypeInfo
        if generic != null {
            head := AnalyzerImportUsageCredit.MetadataTypeOf(generic)
            parameters := head != null && head.IsGenericTypeDefinition ? head.GetGenericArguments() : new Type[](0)
            for i := 0; i < generic.TypeArguments.Count; i++ {
                argument := generic.TypeArguments[i]
                if argument is ByRefTypeInfo {
                    return "A generic type cannot take a by-reference type argument."
                }
                if IsTypeOfRefLike(argument) && (i >= parameters.Length || !RuntimeTypeShapeFacts.AllowsByRefLikeArgument(parameters[i])) {
                    return "Type parameter " + (i + 1).ToString() + " of '" + generic.Name + "' does not allow a ref-like type argument."
                }
                problem := TypeOfOperandProblem(argument)
                if problem != null {
                    return problem
                }
            }
        }

        callable := resolved as FunctionTypeInfo
        if callable != null {
            inputs := callable.ParameterTypes
            if inputs != null {
                for input in inputs {
                    problem := TypeOfOperandProblem(input)
                    if problem != null {
                        return problem
                    }
                }
            }
            output := callable.ReturnType
            if output != null {
                return TypeOfOperandProblem(output)
            }
        }
        return null
    }

    private static func IsTypeOfRefLike(resolved: TypeInfo): bool {
        runtime := AnalyzerImportUsageCredit.MetadataTypeOf(resolved)
        return runtime != null && RuntimeTypeShapeFacts.IsByRefLike(runtime)
    }

    func ResolveType(typeRef: TypeReference): TypeInfo {
        resolved := ResolveTypeCore(typeRef)
        RecordResolvedTypeReference(typeRef, resolved)
        return resolved
    }

    // The two list forms below exist ONLY for declaration positions — the base class, the interface
    // and base-interface lists, and the `where` constraint types — so they resolve at the DECLARED
    // position and an unresolvable name is reported as NL201 rather than swallowed. Both doc comments
    // on their callers already claimed a report; until this was wired to `ResolveDeclaredType` neither
    // one made one.
    func ResolveTypeIfPresent(typeReference: TypeReference?) {
        if typeReference != null {
            ResolveDeclaredType(typeReference)
        }
    }

    func ResolveTypeReferences(typeReferences: List<TypeReference>) {
        for typeReference in typeReferences {
            ResolveDeclaredType(typeReference)
        }
    }

    func ResolveGenericConstraintTypes(constraints: List<GenericConstraint>?) {
        if constraints == null {
            return
        }

        for constraint in constraints {
            ResolveTypeReferences(constraint.Constraints)
        }
    }

    func ResolveTypeCore(typeRef: TypeReference): TypeInfo {
        simple := typeRef as SimpleTypeReference
        if simple != null {
            return ResolveSimpleTypeReference(simple)
        }

        generic := typeRef as GenericTypeReference
        if generic != null {
            return ResolveGenericTypeReference(generic)
        }

        array := typeRef as ArrayTypeReference
        if array != null {
            return new ArrayTypeInfo(ResolveType(array.ElementType))
        }

        nullable := typeRef as NullableTypeReference
        if nullable != null {
            return new NullableTypeInfo(ResolveType(nullable.InnerType))
        }

        unionReference := typeRef as UnionTypeReference
        if unionReference != null {
            return ResolveAnonymousUnionType(unionReference)
        }

        tuple := typeRef as TupleTypeReference
        if tuple != null {
            elements := new List<TupleTypeElementInfo>()
            for element in tuple.Elements {
                elements.Add(new TupleTypeElementInfo(element.Name, ResolveType(element.Type)))
            }
            return new TupleTypeInfo(elements)
        }

        functionReference := typeRef as FunctionTypeReference
        if functionReference != null {
            parameterTypes := new List<TypeInfo>()
            for parameterType2 in functionReference.ParameterTypes {
                parameterTypes.Add(ResolveType(parameterType2))
            }

            functionType := new FunctionTypeInfo()
            functionType.ParameterTypes = parameterTypes
            functionType.ReturnType = ResolveType(functionReference.ReturnType)
            writtenDefinition := CreditWrittenDelegateName(functionReference, parameterTypes.Count, functionType.ReturnType)
            if writtenDefinition != null && AnalyzerCallableReferenceFacts.IsFrameworkDelegateDefinition(writtenDefinition, true, parameterTypes.Count) {
                functionType.ParameterNames = AnalyzerCallableReferenceFacts.FrameworkDelegateParameterNames(true, parameterTypes.Count)
            }
            return functionType
        }

        byRef := typeRef as ByRefTypeReference
        if byRef != null {
            return new ByRefTypeInfo(ResolveType(byRef.InnerType))
        }

        return BuiltInTypes.Unknown
    }

    // Fires for EVERY reference the walk resolves, at the reference's own start span. This is what
    // hover, go-to-definition on a type annotation and the semantic-token pass read.
    func RecordResolvedTypeReference(typeRef: TypeReference, resolved: TypeInfo) {
        span := TypeReferenceFacts.GetStartSpan(typeRef)
        if !span.IsValid {
            return
        }

        semanticModelValue.RecordTypeReference(span.StartLine, span.StartColumn, resolved)
    }

    func ResolveSimpleTypeReference(simple: SimpleTypeReference): TypeInfo {
        if ReportSoaRowTypeReferenceIfNeeded(simple.Name, simple.Line, simple.Column) {
            return BuiltInTypes.Unknown
        }

        return ResolveSimpleType(simple.Name, simple.Line, simple.Column)
    }

    func ResolveGenericTypeReference(generic: GenericTypeReference): TypeInfo {
        if generic.Line > 0 {
            if ReportSoaRowTypeReferenceIfNeeded(generic.Name, generic.Line, generic.Column) {
                return BuiltInTypes.Unknown
            }
        }

        typeArguments := new List<TypeInfo>()
        for typeArgument2 in generic.TypeArguments {
            typeArguments.Add(ResolveType(typeArgument2))
        }

        genericDefinition: TypeInfo? = null

        if generic.Line > 0 {
            genericDefinition = ResolveGenericHead(generic)
        }

        // A HAND-WRITTEN `ValueTuple<...>` IS THE TUPLE IT SPELLS. See `ValueTupleTypeFacts`.
        normalizedTuple: TypeInfo = BuiltInTypes.Unknown
        if ValueTupleTypeFacts.TryNormalizeConstructed(genericDefinition, typeArguments, out normalizedTuple) {
            return normalizedTuple
        }

        return new GenericTypeInfo(generic.Name, typeArguments, genericDefinition)
    }

    // The open-generic HEAD of `Name<...>`: resolved for its binding and semantic-model side effects,
    // then arity-checked. Unresolved reporting is suppressed for the head probe itself because CLR
    // open generics carry an arity suffix (`List` resolves as ``List`1``), so the plain simple-name
    // probe legitimately misses external generic types; the three reports below are the ones that
    // decide, and they all consult the CALLER's opt-in rather than the suppressed one.
    func ResolveGenericHead(generic: GenericTypeReference): TypeInfo? {
        genericDefinition: TypeInfo? = null
        previousReport := reportUnresolvedTypesValue
        reportUnresolvedTypesValue = false
        resolvedName: TypeInfo = BuiltInTypes.Unknown
        try {
            resolvedName = ResolveTypeNameWithArity(generic.Name, generic.TypeArguments.Count, generic.Line, generic.Column)
        } finally {
            reportUnresolvedTypesValue = previousReport
        }

        resolvedExternal := resolvedName as ExternalTypeInfo
        if resolvedExternal == null && !BuiltInTypes.IsUnknown(resolvedName) {
            genericDefinition = resolvedName
        }

        genericHeadArity := AnalyzerTypeReferenceFacts.GenericHeadArity(resolvedName)
        arityQualifiedExternalType: Type? = null
        knownGenericHeadArities: List<int>? = null
        resolvedReflection := resolvedName as ReflectionTypeInfo
        if resolvedExternal != null || resolvedReflection != null {
            arityQualifiedExternalType = AnalyzerWellKnownTypeFacts.KnownOpenGenericType(wellKnownTypesValue, generic.Name, generic.TypeArguments.Count)
            if arityQualifiedExternalType == null {
                arityQualified := externalTypeProbeValue.ResolveExternalType(generic.Name + "`" + generic.TypeArguments.Count.ToString())
                arityQualifiedExternal := arityQualified as ReflectionTypeInfo
                if arityQualifiedExternal != null {
                    arityQualifiedExternalType = arityQualifiedExternal.Type
                }
            }

            if arityQualifiedExternalType != null {
                genericHeadArity = generic.TypeArguments.Count
                genericDefinition = new ReflectionTypeInfo(arityQualifiedExternalType)
            } else {
                knownGenericHeadArities = externalTypeProbeValue.KnownGenericHeadArities(wellKnownTypesValue, generic.Name)
                if knownGenericHeadArities.Count == 1 {
                    genericHeadArity = knownGenericHeadArities[0]
                }
            }
        }

        // Report the generic name as unresolved only when it is not compiler-known
        // (Result, Task, Func, ...) and the arity-qualified external probe also misses
        // (e.g. `Lst<int>` instead of `List<int>`).
        noKnownArities := knownGenericHeadArities == null || knownGenericHeadArities.Count == 0
        if previousReport && resolvedExternal != null && (reportQualifiedUnresolvedTypesValue || !generic.Name.Contains(".")) && arityQualifiedExternalType == null && noKnownArities {
            if MarkUnresolvedTypeReported(generic.Name, generic.Line, generic.Column) {
                diagnosticsValue.Report(ErrorCode.TypeNotFound, "Type '" + generic.Name + "' not found", generic.Line, generic.Column, AnalyzerDiagnostics.UnresolvedTypeSuggestion(generic.Name, scopesValue.AllTypeNamesInScope()), generic.Name.Length)
            }
        }

        if previousReport && knownGenericHeadArities != null && knownGenericHeadArities.Count > 1 {
            if MarkUnresolvedTypeReported(generic.Name, generic.Line, generic.Column) {
                diagnosticsValue.Report(ErrorCode.InvalidTypeArgument, "Generic type '" + generic.Name + "' does not take " + generic.TypeArguments.Count.ToString() + " type argument(s); available arities are " + JoinArities(knownGenericHeadArities), generic.Line, generic.Column, "Use one of the supported type-argument counts for '" + generic.Name + "'.", generic.Name.Length)
            }
        }

        // Arity validation for locally-declared generic types: a wrong count previously sailed
        // through analysis and the emitter produced an unloadable assembly (TypeLoadException at
        // runtime). Reported at declared-type positions only, with the same dedupe as NL201 (this
        // resolver runs in both analysis passes).
        if previousReport && genericHeadArity >= 0 && genericHeadArity != generic.TypeArguments.Count {
            if MarkUnresolvedTypeReported(generic.Name, generic.Line, generic.Column) {
                // The head that answered is the only one there is — a same-name declaration at the
                // WRITTEN arity would have been found first — so the report names the arities that
                // DO exist rather than only the one that does not.
                declaredArities := scopesValue.TypeAritiesInScope(generic.Name)
                message := "Generic type '" + generic.Name + "' takes " + genericHeadArity.ToString() + " type argument(s), but " + generic.TypeArguments.Count.ToString() + " were provided"
                suggestion := "Write '" + TypeArityNames.WrittenForm(generic.Name, genericHeadArity) + "'"
                if genericHeadArity == 0 {
                    message = "'" + generic.Name + "' is not generic, but " + generic.TypeArguments.Count.ToString() + " type argument(s) were provided"
                    suggestion = "Remove the type arguments: '" + generic.Name + "'"
                }

                if declaredArities.Count > 1 {
                    message = "No type named '" + generic.Name + "' takes " + generic.TypeArguments.Count.ToString() + " type argument(s); '" + generic.Name + "' is declared with " + TypeArityNames.DescribeArities(declaredArities) + " type parameter(s)"
                    suggestion = "Write " + TypeArityNames.DescribeWrittenForms(generic.Name, declaredArities) + ", or declare a '" + generic.Name + "' with " + generic.TypeArguments.Count.ToString() + " type parameter(s)."
                }

                diagnosticsValue.Report(ErrorCode.InvalidTypeArgument, message, generic.Line, generic.Column, suggestion, generic.Name.Length)
            }
        }

        return genericDefinition
    }

    // NL103. A `Table.Row` reference is legal syntax but is not part of this lowering: row views
    // exist only as `table[index].column` projection syntax, so a row-typed parameter, field or
    // local is refused rather than silently emitted. Gated on the experimental SoA feature, on a
    // real source position, and on the prefix actually naming a SoA table.
    func ReportSoaRowTypeReferenceIfNeeded(name: string, line: int, column: int): bool {
        rowSuffix := ".Row"
        if !declarationContextValue.SoaEnabled || line <= 0 || !name.EndsWith(rowSuffix, StringComparison.Ordinal) {
            return false
        }

        tableName := name.Substring(0, name.Length - rowSuffix.Length)
        if tableName.Length == 0 {
            return false
        }

        tableCandidate := scopesValue.LookupType(tableName)
        resolvedTable: TypeInfo = BuiltInTypes.Unknown
        if tableCandidate != null {
            resolvedTable = declarationContextValue.ResolveDeclaredAlias(tableCandidate)
        } else {
            resolvedTable = declarationContextValue.ResolveDeclaredAlias(BuiltInTypes.Unknown)
        }

        if resolvedTable as SoaRecordTypeInfo == null {
            return false
        }

        if MarkSoaRowTypeReported(name, line, column) {
            diagnosticsValue.Report(ErrorCode.InvalidSyntax, "SoA row type '" + name + "' is not part of this lowering", line, column, "Pass the '" + tableName + "' table and an int row index instead; row views exist only as table[index].column projection syntax.", name.Length)
        }

        return true
    }

    // THE SAME NL103 RULE OVER A WHOLE WRITTEN TYPE, RECURSIVELY, AND WITHOUT RESOLVING IT.
    //
    // Two callers need to know whether a type the user WROTE mentions a row view anywhere inside it,
    // without paying for — or reporting from — a full resolution: a `typeof(...)` in an attribute
    // argument, and a `typeof(...)` used as a table-driven test case value. Both are positions where
    // the type is a VALUE rather than something being declared, so the ordinary resolve-and-record
    // path never runs over them and the row rule would otherwise never fire there.
    //
    // Every composite form is walked into and only the NAMED forms ask the rule: a generic asks for
    // its own name and then for each argument, which is what makes `typeof(List<Table.Row>)` report.
    // The walk is deliberately total over the reference shapes and silent on the ones that name
    // nothing.
    func ReportSoaRowTypeReferencesIn(typeReference: TypeReference) {
        simple := typeReference as SimpleTypeReference
        if simple != null {
            ReportSoaRowTypeReferenceIfNeeded(simple.Name, simple.Line, simple.Column)
            return
        }

        generic := typeReference as GenericTypeReference
        if generic != null {
            ReportSoaRowTypeReferenceIfNeeded(generic.Name, generic.Line, generic.Column)
            for typeArgument2 in generic.TypeArguments {
                ReportSoaRowTypeReferencesIn(typeArgument2)
            }

            return
        }

        array := typeReference as ArrayTypeReference
        if array != null {
            ReportSoaRowTypeReferencesIn(array.ElementType)
            return
        }

        nullable := typeReference as NullableTypeReference
        if nullable != null {
            ReportSoaRowTypeReferencesIn(nullable.InnerType)
            return
        }

        unionReference := typeReference as UnionTypeReference
        if unionReference != null {
            for arm2 in unionReference.Arms {
                ReportSoaRowTypeReferencesIn(arm2)
            }

            return
        }

        tuple := typeReference as TupleTypeReference
        if tuple != null {
            for element2 in tuple.Elements {
                ReportSoaRowTypeReferencesIn(element2.Type)
            }

            return
        }

        functionReference := typeReference as FunctionTypeReference
        if functionReference != null {
            for parameterType2 in functionReference.ParameterTypes {
                ReportSoaRowTypeReferencesIn(parameterType2)
            }

            ReportSoaRowTypeReferencesIn(functionReference.ReturnType)
            return
        }

        byRef := typeReference as ByRefTypeReference
        if byRef != null {
            ReportSoaRowTypeReferencesIn(byRef.InnerType)
        }
    }

    // An anonymous `A | B`: arms are resolved left to right, a nested anonymous union is FLATTENED
    // into its parent, repeats are dropped with NL306, and more than two distinct arms is NL207.
    // Both reports point at the union's own start span, which is its first arm.
    func ResolveAnonymousUnionType(unionReference: UnionTypeReference): TypeInfo {
        resolvedArms := new List<TypeInfo>()
        for arm2 in unionReference.Arms {
            arm := ResolveType(arm2)
            nested := arm as AnonymousUnionTypeInfo
            if nested != null {
                nestedIndex := 0
                while nestedIndex < nested.Arms.Count {
                    resolvedArms.Add(nested.Arms[nestedIndex])
                    nestedIndex = nestedIndex + 1
                }
            } else {
                resolvedArms.Add(arm)
            }
        }

        uniqueArms := new List<TypeInfo>()
        candidateIndex := 0
        while candidateIndex < resolvedArms.Count {
            arm := resolvedArms[candidateIndex]
            candidateIndex = candidateIndex + 1
            if ContainsArm(uniqueArms, arm) {
                armObject := arm as object
                span := TypeReferenceFacts.GetStartSpan(unionReference)
                diagnosticsValue.Report(ErrorCode.DuplicateDeclaration, "Anonymous union type repeats arm '" + armObject.ToString() + "'. Each arm must be unique.", span.StartLine, span.StartColumn, "Remove the duplicate arm, or declare a named union if the repeated shape represents different cases.", UnionReportLength(unionReference))
                continue
            }

            uniqueArms.Add(arm)
        }

        if uniqueArms.Count > 2 {
            span := TypeReferenceFacts.GetStartSpan(unionReference)
            diagnosticsValue.Report(ErrorCode.InvalidTypeArgument, "Anonymous union types support exactly two arms in v1; this union has " + uniqueArms.Count.ToString() + " arms.", span.StartLine, span.StartColumn, "Declare a named `union` for larger variants.", UnionReportLength(unionReference))
        }

        return new AnonymousUnionTypeInfo(uniqueArms)
    }

    // The eight-channel name walk over a name written WITHOUT type arguments: it asks for the
    // arity-0 identity, and falls back to a same-name generic declaration when no non-generic one
    // exists. `line <= 0` means "no source position": the walk still resolves, but records no binding
    // and reports nothing.
    func ResolveSimpleType(name: string, line: int, column: int): TypeInfo {
        return ResolveSimpleTypeCore(name, name, line, column)
    }

    // THE TYPE A BARE NAME IN PATTERN POSITION NAMES, OR NULL WHEN IT NAMES NONE. `match obj { int =>
    // ..., Square => ... }` tests the value's type, exactly as C#'s type pattern does; a name that
    // names no type is a binding. The question is asked positionlessly — nothing is reported and no
    // binding is recorded, because a name that resolves to nothing is not an error here — and a dotted
    // name is a union case or an enum member, which the pattern walk reads for itself.
    func TryResolvePatternTypeName(name: string): TypeInfo? {
        if name.Length == 0 || name == "_" || name.Contains('.') {
            return null
        }

        resolved := ResolveSimpleType(name, 0, 0)
        if BuiltInTypes.IsUnknown(resolved) || resolved as ExternalTypeInfo != null {
            return null
        }

        return resolved
    }

    // THE ARITY-AWARE ENTRY POINT — what a `Name<A, B>` head, a constructed-generic receiver or any
    // other caller that knows how many type arguments were written should ask.
    //
    // A CLR type's identity is its name AND its arity, spelled `Name``N in metadata, and source
    // declarations are keyed the same way. So the EXACT identity is probed first, with no fallback and
    // no reporting; only if nothing has that arity does the walk fall back to the plain name, which is
    // what lets the caller report "takes 1 type argument, but 2 were provided" against the type it
    // did find rather than claiming the name does not exist.
    func ResolveTypeNameWithArity(name: string, arity: int, line: int, column: int): TypeInfo {
        key := TypeArityNames.Key(name, arity)
        if key == name {
            return ResolveSimpleType(name, line, column)
        }

        previousReport := reportUnresolvedTypesValue
        reportUnresolvedTypesValue = false
        exact: TypeInfo = BuiltInTypes.Unknown
        try {
            exact = ResolveSimpleTypeCore(key, name, line, column)
        } finally {
            reportUnresolvedTypesValue = previousReport
        }

        if exact as ExternalTypeInfo == null && !BuiltInTypes.IsUnknown(exact) {
            return exact
        }

        return ResolveSimpleType(name, line, column)
    }

    // `lookupName` is the IDENTITY every channel is asked for; `writtenName` is what the developer
    // typed, and is what every diagnostic, span length and semantic-model record uses. They differ
    // only on the arity-qualified probe above.
    // THE EIGHT-CHANNEL WALK, AND THE ONE PLACE THE IMPORT IT USED IS RECORDED.
    //
    // Every position in the language where a TYPE may be written reaches this function — an
    // annotation, a `new`, a type argument, a base class, an interface, a constraint, a `catch`
    // clause, a `typeof`, an `is`/`as`, an attribute's bracket spelling — so crediting the namespace
    // that answered HERE credits it for all of them at once. That is the whole reason NL010 no longer
    // needs a table: the rule is asked of what the file BOUND, and this is where a written name
    // becomes a binding.
    //
    // The walk itself is unchanged and lives below; this is a wrapper so that every one of its ten
    // return paths is credited without ten copies of the call.
    func ResolveSimpleTypeCore(lookupName: string, writtenName: string, line: int, column: int): TypeInfo {
        resolved := ResolveSimpleTypeWalk(lookupName, writtenName, line, column)
        credit := importUsageCreditValue
        if credit != null {
            credit.CreditResolvedType(writtenName, resolved)
        }

        return resolved
    }

    func ResolveSimpleTypeWalk(lookupName: string, writtenName: string, line: int, column: int): TypeInfo {
        if writtenName == "var" && line > 0 {
            diagnosticsValue.Report(ErrorCode.InvalidSyntax, "'var' is not a type; use ':=' for type inference", line, column, null, 0)
            return BuiltInTypes.Unknown
        }

        builtInType := AnalyzerTypeReferenceFacts.BuiltInSimpleType(lookupName)
        if builtInType != null {
            return builtInType
        }

        // `nint` AND `nuint` ARE BUILT-IN SPELLINGS WITH NO `BuiltInTypes` MEMBER (see
        // `AnalyzerTypeReferenceFacts.IsBuiltInTypeName`). They denote `System.IntPtr` and
        // `System.UIntPtr` exactly as the columnar binder reads them, so they resolve to that external
        // type here rather than falling through every channel to an NL201 the emitter disagrees with.
        if AnalyzerTypeReferenceFacts.IsBuiltInTypeName(lookupName) {
            nativeClrName := BuiltInTypeSpellings.BuiltInClrTypeName(lookupName)
            if nativeClrName != null {
                nativeType := externalTypeProbeValue.ResolveExternalType(nativeClrName)
                if nativeType != null {
                    return nativeType
                }
            }
        }

        localType: TypeInfo? = null
        if lookupName == writtenName {
            localType = scopesValue.LookupType(writtenName)
        } else {
            localType = scopesValue.LookupTypeExact(lookupName)
        }
        if localType != null {
            if line > 0 {
                scopesValue.RecordTypeBindingWithArity(bindingsValue, currentFilePathValue, writtenName, TypeArityNames.ArityOf(lookupName), line, column)
            }
            return localType
        }

        fileAliasType: TypeInfo = BuiltInTypes.Unknown
        fileAliasDeclaration: SymbolDeclaration? = null
        fileAliasClaimed := false
        if declarationContextValue.TryResolveFileImportAliasType(lookupName, currentFilePathValue, importedSymbolsByAliasValue, importedDeclarationsByAliasValue, out fileAliasType, out fileAliasDeclaration, out fileAliasClaimed) {
            if line > 0 && fileAliasDeclaration != null {
                bindingsValue.RecordBinding(currentFilePathValue, line, column, writtenName.Length, fileAliasDeclaration)
            }
            semanticModelValue.RecordType(lookupName, fileAliasType)
            return fileAliasType
        }
        if fileAliasClaimed {
            if reportUnresolvedTypesValue && line > 0 {
                if MarkUnresolvedTypeReported(writtenName, line, column) {
                    diagnosticsValue.Report(ErrorCode.TypeNotFound, "Type '" + writtenName + "' not found in the imported file alias", line, column, "Use a public type exported by that file, or correct the alias-qualified type name.", writtenName.Length)
                }
            }
            return BuiltInTypes.Unknown
        }

        nestedType: TypeInfo = BuiltInTypes.Unknown
        if TryResolveDottedNestedType(lookupName, out nestedType) {
            return nestedType
        }

        namespaceQualifiedType: TypeInfo = BuiltInTypes.Unknown
        if TryResolveNamespaceQualifiedType(lookupName, writtenName, line, column, out namespaceQualifiedType) {
            return namespaceQualifiedType
        }

        // NL209, at a TYPE position. The channels above all answer from ONE place, so a name that
        // reached here is about to be resolved from an import — and an import is where two
        // declarations can supply one spelling.
        ReportAmbiguousImportedTypeIfNeeded(lookupName, writtenName, line, column)

        projectType: TypeInfo = BuiltInTypes.Unknown
        projectDeclaration: SymbolDeclaration? = null
        inaccessibleProjectFile: string? = null
        if projectDiscoveryValue.ResolveVisibleProjectType(lookupName, AnalyzerProjectSourceProvider.UnitNamespace(compilationUnitValue), line > 0, out projectType, out projectDeclaration, out inaccessibleProjectFile) {
            if line > 0 {
                // `ResolveVisibleProjectType` materialises the declaration BEFORE it answers true
                // (`TryMaterializeProjectTypeSelection` assigns one on its only success path), so the
                // narrowing below never falls through; it is here because the `out` parameter's
                // declared type is nullable, not because the declaration can be absent.
                if projectDeclaration != null {
                    bindingsValue.RecordBinding(currentFilePathValue, line, column, writtenName.Length, projectDeclaration)
                }
            }

            semanticModelValue.RecordType(lookupName, projectType)
            return projectType
        }

        if inaccessibleProjectFile != null {
            diagnosticsValue.ReportInaccessibleMember(writtenName, inaccessibleProjectFile, line, column)
            MarkUnresolvedTypeReported(writtenName, line, column)
        }

        aliasedFullName := ""
        if usingAliasesValue.TryGetValue(lookupName, out aliasedFullName) {
            aliasedType := externalTypeProbeValue.ResolveExternalType(aliasedFullName)
            if aliasedType != null {
                return aliasedType
            }
        }

        // `Txt.StringBuilder` AND `StringBuilder` ARE ONE IDENTITY, for the same reason
        // `TryResolveNamespaceQualifiedType` above gives for `Example.Handle` and `Handle`. An
        // ALIAS-qualified external reference matched nothing here — the table above is keyed by the
        // alias alone — so it fell out of the bottom as an `ExternalTypeInfo` placeholder, a SECOND
        // instance beside the one the bare spelling resolves to. Nothing was assignable across the
        // two, in either direction: `builder: Txt.StringBuilder = new StringBuilder()` and
        // `builder: StringBuilder = new Txt.StringBuilder()` both reported NL202 against themselves,
        // while `import System.Text as Txt` is exactly the import that makes both spellings legal.
        //
        // The root is expanded and the REST of the reference is handed to the same external probe the
        // bare name reaches, so this returns that probe's own answer rather than inventing a type. The
        // two sibling owners that already read an alias root this way — `AnalyzerDeclarationPolicy`
        // for a declared type and `AnalyzerMemberAccess` for a qualified receiver — are where the
        // shape comes from; this resolver was the one channel that did not have it.
        aliasRoot := ExternalQualifiedTypeResolver.RootName(lookupName)
        if aliasRoot.Length > 0 && aliasRoot.Length < lookupName.Length {
            aliasedRootNamespace := ""
            if usingAliasesValue.TryGetValue(aliasRoot, out aliasedRootNamespace) {
                expandedName := aliasedRootNamespace + lookupName.Substring(aliasRoot.Length)
                expandedType := externalTypeProbeValue.ResolveExternalType(expandedName)
                if expandedType != null {
                    semanticModelValue.RecordType(lookupName, expandedType)
                    return expandedType
                }
            }
        }

        externalType := externalTypeProbeValue.ResolveExternalType(lookupName)
        if externalType != null {
            return externalType
        }

        // No resolution channel recognized this name. Historically this always fell through
        // silently ("might be from an external library"), letting typos and missing references reach
        // IL emission. At declared-type positions (ResolveDeclaredType) report undotted names
        // as NL201; dotted names stay lenient for now because namespace-qualified externals
        // and `new Union.Case` references legitimately resolve through other channels.
        //
        // A DOTTED NAME THE FRIEND RULE REFUSED IS NOT ONE OF THOSE. `SemanticTokenLocation` written
        // as a simple name in a project no reference befriends is NL201; written as
        // `NSharpLang.LanguageServer.Handlers.SemanticTokenLocation` it used to fall through here in
        // silence and EMIT — a `NotTests.dll` whose signatures name an internal type the CLR refuses
        // to load. The leniency exists for names that may resolve elsewhere, and a type this
        // compilation is not allowed to name resolves nowhere: the probe says the metadata declares
        // it and only the grant is missing, so the qualified spelling is refused exactly as the
        // simple one is, with the same code and the same sentence.
        if reportUnresolvedTypesValue && line > 0 && (reportQualifiedUnresolvedTypesValue || !writtenName.Contains(".") || externalTypeProbeValue.DeclaresUnnameableFullName(lookupName)) {
            if MarkUnresolvedTypeReported(writtenName, line, column) {
                diagnosticsValue.Report(ErrorCode.TypeNotFound, "Type '" + writtenName + "' not found", line, column, AnalyzerDiagnostics.UnresolvedTypeSuggestion(writtenName, scopesValue.AllTypeNamesInScope()), writtenName.Length)
            }
        }

        return new ExternalTypeInfo(writtenName)
    }

    // THE AMBIGUITY GATE, AS A CALLABLE OWNER RATHER THAN AN INLINE BLOCK.
    //
    // The walk above reaches it on its way past the import tier, and a POSITION THE WALK DOES NOT
    // REACH needs it too: an attribute's bracket spelling is looked up through
    // `ResolveSimpleType(candidate, 0, 0)` — deliberately positionless, so the validator can own its
    // own "not found" wording — and that silence used to swallow the tie as well. `[Tag]` is an
    // ordinary type reference wearing brackets; two imports that both supply `Tag` are the same tie
    // an annotation reports, and it is reported with the same words.
    //
    // The report is NOT gated on the unresolved-type opt-in: an ambiguity is an error about a name
    // that DOES resolve, twice, so the leniency that exists for names which resolve through another
    // channel does not apply to it. `lookupName` carries the arity the metadata probe needs;
    // `writtenName` is what the reader is shown and what the dedupe set is keyed on.
    func ReportAmbiguousImportedTypeIfNeeded(lookupName: string, writtenName: string, line: int, column: int): bool {
        if line <= 0 {
            return false
        }

        ambiguousFirst := ""
        ambiguousSecond := ""
        if !projectDiscoveryValue.TryFindAmbiguousImportedType(lookupName, AnalyzerProjectSourceProvider.UnitNamespace(compilationUnitValue), out ambiguousFirst, out ambiguousSecond) {
            return false
        }

        if !MarkUnresolvedTypeReported(writtenName, line, column) {
            return false
        }

        diagnosticsValue.ReportAmbiguousTypeReference(writtenName, ambiguousFirst, ambiguousSecond, line, column)
        return true
    }

    // `Example.Handle` AND `Handle` ARE ONE IDENTITY.
    //
    // A namespace-qualified reference used to fall out of the bottom of this walk as an
    // `ExternalTypeInfo` placeholder, which is a SECOND type instance beside the one the bare
    // spelling resolves to. Nothing was assignable across the two, so `func Make(): Example.Handle`
    // refused every value `Handle` accepted — for a non-generic type as much as for a generic one.
    //
    // The reference is split at its LAST dot. The leaf keeps any arity suffix, because that suffix
    // IS part of the identity; the prefix is read as a namespace — expanded through the file's
    // lexical chain, so a CHILD namespace can be named by its last segments — and each candidate is
    // asked for a project declaration first and a referenced assembly's type second
    // (`SimpleNamePrecedence.SelectQualified`): `Ast.Node` inside `NSharpLang.Compiler` names
    // `NSharpLang.Compiler.Ast.Node` whichever assembly declares it. A project answer is project
    // discovery's own, so the two spellings produce the very same `TypeInfo`; a metadata answer is
    // the probe's. The written qualifier read ABSOLUTELY stays with the external channels below for
    // metadata, which already own that reading.
    func TryResolveNamespaceQualifiedType(lookupName: string, writtenName: string, line: int, column: int, out typeInfo: TypeInfo): bool {
        typeInfo = BuiltInTypes.Unknown
        separator := lookupName.LastIndexOf('.')
        if separator <= 0 || separator >= lookupName.Length - 1 {
            return false
        }

        writtenQualifier := lookupName.Substring(0, separator)
        leafName := lookupName.Substring(separator + 1)
        currentNamespace := AnalyzerProjectSourceProvider.UnitNamespace(compilationUnitValue)
        selection := SimpleNamePrecedence.SelectQualified(currentNamespace, writtenQualifier)
        while !selection.IsSettled {
            candidate := selection.Current
            declaresSource := projectDiscoveryValue.DeclaresProjectTypeInNamespace(leafName, candidate.Namespace, candidate.RequiresExport)
            declaresMetadata := false
            if !declaresSource && !candidate.IsWrittenSpelling {
                declaresMetadata = externalTypeProbeValue.NamespaceDeclares(candidate.LexicalBase, lookupName)
            }

            selection.Answer(declaresSource, declaresMetadata)
        }

        if selection.Kind == SimpleNameSelectionKind.Metadata {
            metadataType := externalTypeProbeValue.ResolveInNamespace(selection.LexicalBase, lookupName)
            if metadataType == null {
                return false
            }

            semanticModelValue.RecordType(lookupName, metadataType)
            typeInfo = metadataType
            return true
        }

        if selection.Kind != SimpleNameSelectionKind.Source {
            return false
        }

        projectType: TypeInfo = BuiltInTypes.Unknown
        projectDeclaration: SymbolDeclaration? = null
        if !projectDiscoveryValue.ResolveNamespaceQualifiedProjectType(selection.Namespace ?? writtenQualifier, leafName, currentNamespace, out projectType, out projectDeclaration) {
            return false
        }

        if line > 0 && projectDeclaration != null {
            bindingsValue.RecordBinding(currentFilePathValue, line, column, writtenName.Length, projectDeclaration)
        }

        semanticModelValue.RecordType(lookupName, projectType)
        typeInfo = projectType
        return true
    }

    // `Outer.Inner.Leaf`: the root must be a type IN SCOPE (a project or CLR type is a different
    // channel), and every remaining segment must be a nested member of the previous one. Exported-ness
    // is not required — a nested type is as visible as its owner.
    func TryResolveDottedNestedType(name: string, out typeInfo: TypeInfo): bool {
        parts := SplitNonEmpty(name)
        if parts.Count < 2 {
            typeInfo = BuiltInTypes.Unknown
            return false
        }

        rootCandidate := scopesValue.LookupType(parts[0])
        index := 1
        if rootCandidate == null && reportQualifiedUnresolvedTypesValue {
            // The outer type may be declared in another file or supplied by a reference.
            // Try each outer spelling without reporting an error for a namespace prefix.
            head := parts[0]
            currentNamespace := AnalyzerProjectSourceProvider.UnitNamespace(compilationUnitValue)
            aliasNamespace := ""
            usingAliasesValue.TryGetValue(parts[0], out aliasNamespace)
            for partIndex := 1; partIndex < parts.Count; partIndex++ {
                outer: TypeInfo = BuiltInTypes.Unknown
                declaration: SymbolDeclaration? = null
                inaccessible: string? = null
                if projectDiscoveryValue.ResolveVisibleProjectType(head, currentNamespace, false, out outer, out declaration, out inaccessible) || TryResolveNamespaceQualifiedType(head, head, 0, 0, out outer) {
                    rootCandidate = outer
                    index = partIndex
                } else {
                    external := externalTypeProbeValue.ResolveExternalType(head)
                    if external == null && aliasNamespace != null && aliasNamespace.Length > 0 && head.Length > parts[0].Length {
                        external = externalTypeProbeValue.ResolveExternalType(aliasNamespace + head.Substring(parts[0].Length))
                    }
                    if external != null {
                        rootCandidate = external
                        index = partIndex
                    }
                }
                head = head + "." + parts[partIndex]
            }
        }
        if rootCandidate != null {
            typeInfo = declarationContextValue.ResolveDeclaredAlias(rootCandidate)
        } else {
            typeInfo = declarationContextValue.ResolveDeclaredAlias(BuiltInTypes.Unknown)
        }

        if BuiltInTypes.IsUnknown(typeInfo) {
            return false
        }

        while index < parts.Count {
            // The nested answer lands in its own local rather than aliasing the `out` parameter that
            // is also the owner argument of the same call.
            nested: TypeInfo = BuiltInTypes.Unknown
            if !declarationContextValue.TryResolveNestedType(typeInfo, parts[index], false, out nested) {
                typeInfo = BuiltInTypes.Unknown
                return false
            }
            typeInfo = nested
            index = index + 1
        }

        return true
    }

    // Records a position as already reported WITHOUT reporting anything, and answers whether this
    // call is the first one at that position. Two report sites outside this walk — the `new
    // Union.Case` inaccessible probe and the identifier-binding inaccessible probe — share the set,
    // so a later NL201 at the same position stays suppressed.
    func MarkUnresolvedTypeReported(name: string, line: int, column: int): bool {
        key := (Name: name, Line: line, Column: column)
        if reportedUnresolvedTypeRefsValue.ContainsKey(key) {
            return false
        }

        reportedUnresolvedTypeRefsValue[key] = true
        return true
    }

    func MarkSoaRowTypeReported(name: string, line: int, column: int): bool {
        key := (Name: name, Line: line, Column: column)
        if reportedSoaRowTypeRefsValue.ContainsKey(key) {
            return false
        }

        reportedSoaRowTypeRefsValue[key] = true
        return true
    }

    static func ContainsArm(arms: List<TypeInfo>, candidate: TypeInfo): bool {
        for arm in arms {
            if TypeInfoIdentityFacts.AreEqual(arm, candidate) {
                return true
            }
        }

        return false
    }

    // The union's own span when it has one, and one column otherwise: the report is anchored at the
    // first arm but underlines the whole union.
    static func UnionReportLength(unionReference: UnionTypeReference): int {
        if unionReference.Span.IsValid {
            return Math.Max(1, unionReference.Span.EndColumn - unionReference.Span.StartColumn)
        }

        return 1
    }

    static func JoinArities(arities: List<int>): string {
        builder := new StringBuilder()
        index := 0
        while index < arities.Count {
            if index > 0 {
                builder.Append(", ")
            }
            builder.Append(arities[index].ToString())
            index = index + 1
        }

        return builder.ToString()
    }

    // `name.Split('.', StringSplitOptions.RemoveEmptyEntries)`: empty segments are dropped, so
    // `A..B` is two parts and `.` alone is none.
    static func SplitNonEmpty(name: string): List<string> {
        parts := new List<string>()
        raw := name.Split('.')
        for rawItem in raw {
            if rawItem.Length > 0 {
                parts.Add(rawItem)
            }
        }

        return parts
    }
}
