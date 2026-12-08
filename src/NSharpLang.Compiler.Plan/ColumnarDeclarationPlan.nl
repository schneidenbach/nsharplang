namespace NSharpLang.Compiler.Columnar

import System
import System.Collections.Generic
import System.Reflection
import System.Reflection.Emit
import NSharpLang.Compiler

// THE DECLARATION-ROW IR — THE SECOND HALF OF THE PLAN-ROW IR, WHICH DID NOT EXIST.
//
// `ColumnarCodePlan` describes METHOD BODIES and nothing else. The declaration host — the walk in
// `ColumnarIlEmitter.TryEmitColumnarAssembly` that defines the module, the types, their fields,
// methods, properties, generic parameters and attributes — read `ColumnarProgramInput` directly and
// called Reflection.Emit imperatively, computing the resolved names and the CLR attribute words
// inline as it went. So a SECOND executor over "the same plan rows" had, for every declaration,
// no rows to execute.
//
// This is that table. It grows one declaration family per slice (023/2 S2.1 (a)…(i)), starting with
// (a) — the assembly, the module and the enums. The rule the whole arc follows: anything the
// Reflection.Emit executor COMPUTES is planner work, because a second executor would otherwise have
// to compute it again and the two could disagree. For enums that is exactly two computations —
// the resolved exact type name, and the composed `TypeAttributes` word.
//
// ORDER IS PART OF THE DATA. The host's enum pass runs BEFORE the Program type and before any
// function signature, so a function may use an enum as a parameter, return or local type; that was a
// property of where the loop sat in a C# method. Here it is a property of the rows: the enum rows
// are the first rows, and they are complete before any later family is planned.
// ONE TABLE PER DECLARATION FAMILY. (a) put the assembly, the module and the enums on the plan
// directly; from (b) each family gets its own row table hanging off it, so the plan grows by adding a
// table rather than by growing one constructor to thirty parameters.
class ColumnarTypeDefRows {
    InterfaceCount: int
    InterfaceExactNames: string[]
    InterfaceTypeAttributes: int[]
    StructCount: int
    StructExactNames: string[]
    StructTypeAttributes: int[]
    StructEnclosingExactNames: string[]

    constructor(
        interfaceCount: int,
        interfaceExactNames: string[],
        interfaceTypeAttributes: int[],
        structCount: int,
        structExactNames: string[],
        structTypeAttributes: int[],
        structEnclosingExactNames: string[]
    ) {
        InterfaceCount = interfaceCount
        InterfaceExactNames = interfaceExactNames
        InterfaceTypeAttributes = interfaceTypeAttributes
        StructCount = structCount
        StructExactNames = structExactNames
        StructTypeAttributes = structTypeAttributes
        StructEnclosingExactNames = structEnclosingExactNames
    }
}

// The FIELD family, jagged by declaring struct. `FieldAttributes` (ECMA-335 II.23.1.5) as integers:
// Private 1, Public 6, Static 16, InitOnly 32, Literal 64 and HasDefault 32768. ThreadStatic is
// custom metadata and therefore stays an explicit boolean beside the attribute word for the field
// metadata executor. Literal fields also retain an explicit fact so the body emitter can load their
// Constant-table value instead of issuing an invalid `ldsfld`.
class ColumnarFieldRows {
    StructCount: int
    FieldNames: string[][]
    FieldAttributeWords: int[][]
    FieldIsStatic: bool[][]
    FieldIsThreadStatic: bool[][]
    FieldIsNullable: bool[][]
    FieldIsLiteral: bool[][]
    // Whether the row is a GET/SET AUTO-PROPERTY rather than a field (`MemberStorageRules`). An `init`
    // row is a property too, but answers false here: it has its own row kind and its own emitter path.
    FieldIsAutoProperty: bool[][]

    constructor(
        structCount: int,
        fieldNames: string[][],
        fieldAttributeWords: int[][],
        fieldIsStatic: bool[][],
        fieldIsThreadStatic: bool[][],
        fieldIsNullable: bool[][],
        fieldIsLiteral: bool[][],
        fieldIsAutoProperty: bool[][]
    ) {
        StructCount = structCount
        FieldNames = fieldNames
        FieldAttributeWords = fieldAttributeWords
        FieldIsStatic = fieldIsStatic
        FieldIsThreadStatic = fieldIsThreadStatic
        FieldIsNullable = fieldIsNullable
        FieldIsLiteral = fieldIsLiteral
        FieldIsAutoProperty = fieldIsAutoProperty
    }
}

// The METHOD family. `MethodAttributes` (ECMA-335 II.23.1.10) as integers: Private 1, Assembly 3,
// Family 4, FamORAssem 5, Public 6, Static 16, Final 32, Virtual 64, HideBySig 128, NewSlot 256,
// Abstract 1024, SpecialName 2048, PinvokeImpl 8192.
//
// ONLY THE BASE WORD IS PLANNED. An IMPLEMENTING method is widened to Virtual|Final|NewSlot by
// matching its signature against every interface the type implements, which needs the live registry
// and the resolved signature -- S2.2's work, not this slice's. The host ORs those bits onto the
// planned base, so the two halves stay separable and neither guesses at the other.
class ColumnarMethodRows {
    StructCount: int
    StructMethodAttributeWords: int[][]
    StructMethodIsVoidReturn: bool[][]
    InterfaceCount: int
    InterfaceMethodAttributeWords: int[][]
    FunctionCount: int
    FunctionAttributeWords: int[]
    FunctionIsVoidReturn: bool[]

    constructor(
        structCount: int,
        structMethodAttributeWords: int[][],
        structMethodIsVoidReturn: bool[][],
        interfaceCount: int,
        interfaceMethodAttributeWords: int[][],
        functionCount: int,
        functionAttributeWords: int[],
        functionIsVoidReturn: bool[]
    ) {
        StructCount = structCount
        StructMethodAttributeWords = structMethodAttributeWords
        StructMethodIsVoidReturn = structMethodIsVoidReturn
        InterfaceCount = interfaceCount
        InterfaceMethodAttributeWords = interfaceMethodAttributeWords
        FunctionCount = functionCount
        FunctionAttributeWords = functionAttributeWords
        FunctionIsVoidReturn = functionIsVoidReturn
    }
}

// One resolved MethodImpl target. The runtime handle remains explicit debt for S2.2, but it is no
// longer an unlabelled value in the C# host: N# retains the target family, stable family ordinal and
// the already-known source signature beside it. Reading MethodInfo signature metadata here would
// move lookup failures earlier for unbaked MethodBuilder/TypeBuilder handles, so this row performs no
// reflection.
class ColumnarResolvedMethodOverride {
    readonly TargetKind: int
    readonly TargetOrdinal: int
    readonly MemberName: string
    readonly ReturnCanonical: string
    readonly ParameterCanonicals: string[]
    readonly targetValue: MethodInfo
    readonly baseMethodBindingValue: ColumnarBaseMethodBinding?
    readonly sourceInterfaceBindingValue: ColumnarSourceInterfaceMethodBinding?
    readonly closedSourceInterfaceBindingValue: ColumnarClosedSourceInterfaceMethodBinding?
    readonly externalInterfaceBindingValue: ColumnarExternalInterfaceMethodBinding?

    Target: MethodInfo => targetValue
    BaseMethodBinding: ColumnarBaseMethodBinding? => baseMethodBindingValue
    SourceInterfaceBinding: ColumnarSourceInterfaceMethodBinding? => sourceInterfaceBindingValue
    ClosedSourceInterfaceBinding: ColumnarClosedSourceInterfaceMethodBinding? => closedSourceInterfaceBindingValue
    ExternalInterfaceBinding: ColumnarExternalInterfaceMethodBinding? => externalInterfaceBindingValue

    constructor(targetKind: int, targetOrdinal: int, memberName: string, returnCanonical: string, parameterCanonicals: string[], target: MethodInfo) {
        if memberName == null || returnCanonical == null || parameterCanonicals == null || target == null {
            throw new InvalidOperationException("Resolved method-override facts cannot be null.")
        }

        TargetKind = targetKind
        TargetOrdinal = targetOrdinal
        MemberName = memberName
        ReturnCanonical = returnCanonical
        ParameterCanonicals = parameterCanonicals
        targetValue = target
        baseMethodBindingValue = null
        sourceInterfaceBindingValue = null
        closedSourceInterfaceBindingValue = null
        externalInterfaceBindingValue = null
    }

    constructor(targetKind: int, targetOrdinal: int, memberName: string, returnCanonical: string, parameterCanonicals: string[], binding: ColumnarSourceInterfaceMethodBinding) {
        if memberName == null || returnCanonical == null || parameterCanonicals == null || binding == null || binding.Target == null {
            throw new InvalidOperationException("Resolved source-interface override facts cannot be null.")
        }

        TargetKind = targetKind
        TargetOrdinal = targetOrdinal
        MemberName = memberName
        ReturnCanonical = returnCanonical
        ParameterCanonicals = parameterCanonicals
        targetValue = binding.Target
        baseMethodBindingValue = null
        sourceInterfaceBindingValue = binding
        closedSourceInterfaceBindingValue = null
        externalInterfaceBindingValue = null
    }

    constructor(targetKind: int, targetOrdinal: int, memberName: string, returnCanonical: string, parameterCanonicals: string[], binding: ColumnarClosedSourceInterfaceMethodBinding) {
        if binding == null {
            throw new InvalidOperationException("Resolved closed source-interface override facts cannot be null.")
        }
        target := binding.Target
        if memberName == null || returnCanonical == null || parameterCanonicals == null || !binding.Matched || target == null {
            throw new InvalidOperationException("Resolved closed source-interface override facts cannot be null.")
        }

        TargetKind = targetKind
        TargetOrdinal = targetOrdinal
        MemberName = memberName
        ReturnCanonical = returnCanonical
        ParameterCanonicals = parameterCanonicals
        targetValue = target
        baseMethodBindingValue = null
        sourceInterfaceBindingValue = null
        closedSourceInterfaceBindingValue = binding
        externalInterfaceBindingValue = null
    }

    constructor(targetKind: int, targetOrdinal: int, memberName: string, returnCanonical: string, parameterCanonicals: string[], binding: ColumnarExternalInterfaceMethodBinding) {
        if memberName == null || returnCanonical == null || parameterCanonicals == null || binding == null || binding.Target == null {
            throw new InvalidOperationException("Resolved external-interface override facts cannot be null.")
        }

        TargetKind = targetKind
        TargetOrdinal = targetOrdinal
        MemberName = memberName
        ReturnCanonical = returnCanonical
        ParameterCanonicals = parameterCanonicals
        targetValue = binding.Target
        baseMethodBindingValue = null
        sourceInterfaceBindingValue = null
        closedSourceInterfaceBindingValue = null
        externalInterfaceBindingValue = binding
    }

    constructor(targetKind: int, targetOrdinal: int, memberName: string, returnCanonical: string, parameterCanonicals: string[], binding: ColumnarBaseMethodBinding) {
        if memberName == null || returnCanonical == null || parameterCanonicals == null || binding == null || binding.Target == null {
            throw new InvalidOperationException("Resolved base-method override facts cannot be null.")
        }

        TargetKind = targetKind
        TargetOrdinal = targetOrdinal
        MemberName = memberName
        ReturnCanonical = returnCanonical
        ParameterCanonicals = parameterCanonicals
        targetValue = binding.Target
        baseMethodBindingValue = binding
        sourceInterfaceBindingValue = null
        closedSourceInterfaceBindingValue = null
        externalInterfaceBindingValue = null
    }

    func ValidatedTarget(expectedTable: ColumnarStructuralTypeReferenceTable?): MethodInfo {
        if baseMethodBindingValue == null && sourceInterfaceBindingValue == null && closedSourceInterfaceBindingValue == null && externalInterfaceBindingValue == null {
            return targetValue
        }
        if expectedTable == null {
            if baseMethodBindingValue != null {
                throw new InvalidOperationException("A structural base-method override requires its consuming emission table.")
            }
            throw new InvalidOperationException("A structural interface override requires its consuming emission table.")
        }
        validated: MethodInfo = targetValue
        if baseMethodBindingValue != null {
            validated = baseMethodBindingValue.ValidatedTarget(expectedTable)
        } else if sourceInterfaceBindingValue != null {
            validated = sourceInterfaceBindingValue.ValidatedTarget(expectedTable)
        } else if closedSourceInterfaceBindingValue != null {
            validated = closedSourceInterfaceBindingValue.ValidatedTarget(expectedTable)
        } else if externalInterfaceBindingValue != null {
            validated = externalInterfaceBindingValue.ValidatedTarget(expectedTable)
        }
        if !Object.ReferenceEquals(validated, targetValue) {
            if baseMethodBindingValue != null {
                throw new InvalidOperationException("A base-method override target no longer matches its captured binding.")
            }
            throw new InvalidOperationException("An interface override target no longer matches its captured binding.")
        }
        return validated
    }
}

// The completed ordinary-method row. Targets are already in ECMA-335 MethodImpl application order:
// an explicit base slot first, then source-interface slots, then external-interface slots. The N#
// executor is the sole owner of DefineMethodOverride calls.
class ColumnarMethodOverrideCompletion {
    readonly IsValid: bool
    readonly DeclineCode: string
    readonly DeclineMessage: string
    readonly DeclineOwnerName: string
    readonly MethodAttributes: int
    readonly declarationNameValue: string?
    readonly declarationReturnTypeValue: Type?
    readonly declarationParameterTypesValue: IReadOnlyList<object>
    readonly declarationParameterCountValue: int
    readonly targetsValue: IReadOnlyList<object>
    readonly targetCountValue: int

    Targets: ColumnarResolvedMethodOverride[] => CopyTargets()
    DeclarationName: string? => declarationNameValue
    DeclarationReturnType: Type? => declarationReturnTypeValue
    DeclarationParameterCount: int => declarationParameterCountValue

    constructor(isValid: bool, declineCode: string, declineMessage: string, declineOwnerName: string, methodAttributes: int, targets: ColumnarResolvedMethodOverride[]) {
        IsValid = isValid
        DeclineCode = declineCode
        DeclineMessage = declineMessage
        DeclineOwnerName = declineOwnerName
        MethodAttributes = methodAttributes
        declarationNameValue = null
        declarationReturnTypeValue = null
        declarationParameterTypesValue = new List<object>().AsReadOnly()
        declarationParameterCountValue = 0
        targetCopy := new List<object>()
        for targetItem in targets {
            if targetItem == null {
                throw new InvalidOperationException("A completed override target cannot be null.")
            }
            targetCopy.Add(targetItem)
        }
        targetsValue = targetCopy.AsReadOnly()
        targetCountValue = targets.Length
    }

    constructor(
        isValid: bool,
        declineCode: string,
        declineMessage: string,
        declineOwnerName: string,
        methodAttributes: int,
        declarationName: string,
        declarationReturnType: Type,
        declarationParameterTypes: Type[],
        targets: ColumnarResolvedMethodOverride[]
    ) {
        if declarationName == null || declarationReturnType == null || declarationParameterTypes == null {
            throw new InvalidOperationException("A realized method declaration requires its resolved signature.")
        }
        IsValid = isValid
        DeclineCode = declineCode
        DeclineMessage = declineMessage
        DeclineOwnerName = declineOwnerName
        MethodAttributes = methodAttributes
        declarationNameValue = declarationName
        declarationReturnTypeValue = declarationReturnType
        parameterCopy := new List<object>()
        for parameterType in declarationParameterTypes {
            if parameterType == null {
                throw new InvalidOperationException("A realized method declaration parameter type cannot be null.")
            }
            parameterCopy.Add(parameterType)
        }
        declarationParameterTypesValue = parameterCopy.AsReadOnly()
        declarationParameterCountValue = declarationParameterTypes.Length
        targetCopy := new List<object>()
        for targetItem in targets {
            if targetItem == null {
                throw new InvalidOperationException("A completed override target cannot be null.")
            }
            targetCopy.Add(targetItem)
        }
        targetsValue = targetCopy.AsReadOnly()
        targetCountValue = targets.Length
    }

    func DeclarationParameterType(index: int): Type {
        parameterType := declarationParameterTypesValue.get_Item(index) as Type
        if parameterType == null {
            throw new InvalidOperationException("Realized method declaration parameter storage is invalid.")
        }
        return parameterType
    }

    func DefineMethod(owner: TypeBuilder): MethodBuilder {
        declarationName := declarationNameValue
        declarationReturnType := declarationReturnTypeValue
        if !IsValid || owner == null || declarationName == null || declarationReturnType == null {
            throw new InvalidOperationException("Only a valid captured method declaration can be realized.")
        }
        parameterTypes := new Type[](declarationParameterCountValue)
        index := 0
        while index < parameterTypes.Length {
            parameterTypes[index] = DeclarationParameterType(index)
            index += 1
        }
        return owner.DefineMethod(
            declarationName,
            (MethodAttributes)MethodAttributes,
            declarationReturnType,
            parameterTypes
        )
    }

    func Apply(owner: TypeBuilder, body: MethodBuilder) {
        ApplyCore(owner, body, null)
    }

    func Apply(owner: TypeBuilder, body: MethodBuilder, expectedTable: ColumnarStructuralTypeReferenceTable) {
        ApplyCore(owner, body, expectedTable)
    }

    func ApplyCore(owner: TypeBuilder, body: MethodBuilder, expectedTable: ColumnarStructuralTypeReferenceTable?) {
        validatedTargets := ValidatedTargets(owner, body, expectedTable)
        index := 0
        while index < validatedTargets.Length {
            owner.DefineMethodOverride(body, validatedTargets[index])
            index = index + 1
        }
    }

    // An EXPLICIT interface implementation's rows: applied at once, and every slot they fill is
    // claimed so an implicit member of the same signature cannot write a second row for it.
    func ApplyClaiming(owner: TypeBuilder, body: MethodBuilder, expectedTable: ColumnarStructuralTypeReferenceTable, claims: ColumnarExplicitInterfaceSlotClaims, parameterTypes: Type[]) {
        validatedTargets := ValidatedTargets(owner, body, expectedTable)
        index := 0
        while index < validatedTargets.Length {
            owner.DefineMethodOverride(body, validatedTargets[index])
            claims.Claim(validatedTargets[index], parameterTypes)
            index = index + 1
        }
    }

    // An IMPLICIT member's rows once every explicit member of the type has claimed its slots: a slot
    // an explicit implementation fills is skipped, which is C#'s rule that the explicit
    // implementation is the one the interface dispatches to.
    func ApplyUnclaimed(owner: TypeBuilder, body: MethodBuilder, expectedTable: ColumnarStructuralTypeReferenceTable, claims: ColumnarExplicitInterfaceSlotClaims, parameterTypes: Type[]) {
        validatedTargets := ValidatedTargets(owner, body, expectedTable)
        index := 0
        while index < validatedTargets.Length {
            if !claims.IsClaimed(validatedTargets[index], parameterTypes) {
                owner.DefineMethodOverride(body, validatedTargets[index])
            }
            index = index + 1
        }
    }

    func ValidatedTargets(owner: TypeBuilder, body: MethodBuilder, expectedTable: ColumnarStructuralTypeReferenceTable?): MethodInfo[] {
        if !IsValid || owner == null || body == null {
            throw new InvalidOperationException("Only a valid method-override completion can be applied.")
        }

        validatedTargets := new MethodInfo[](targetCountValue)
        index := 0
        while index < targetCountValue {
            target := RequiredTarget(index)
            validatedTargets[index] = target.ValidatedTarget(expectedTable)
            index = index + 1
        }
        return validatedTargets
    }

    func CopyTargets(): ColumnarResolvedMethodOverride[] {
        copy := new ColumnarResolvedMethodOverride[](targetCountValue)
        index := 0
        while index < targetCountValue {
            copy[index] = RequiredTarget(index)
            index += 1
        }
        return copy
    }

    func RequiredTarget(index: int): ColumnarResolvedMethodOverride {
        target := targetsValue.get_Item(index) as ColumnarResolvedMethodOverride
        if target == null {
            throw new InvalidOperationException("Completed override target storage is invalid.")
        }
        return target
    }
}

// A source-ordinal ordinary-method row. Successful resolver handles are offered in the host's
// existing discovery order. N# owns both equality domains: direct and closed source-interface
// matches share one HashSet<MethodInfo>; external matches use another. Completion resolves a base
// override only when the source requested one and computes the final MethodAttributes word.
class ColumnarMethodOverrideDeclaration {
    BaseMethodAttributes: int
    RequestsBaseOverride: bool

    // Whether the source WROTE an accessibility word on this member. It is not the same question as
    // "what is its accessibility": the casing convention supplies an answer when nothing is written,
    // and an `override` takes the accessibility of the slot it reuses instead — a slot's
    // accessibility belongs to the type that opened it.
    DeclaresAccessibilityWord: bool
    DeclineOwnerName: string
    MemberName: string
    ReturnCanonical: string
    ParameterCanonicals: string[]
    readonly sourceTargets: List<MethodInfo>
    readonly sourceTargetBindings: List<ColumnarSourceInterfaceMethodBinding?>
    readonly closedSourceTargetBindings: List<ColumnarClosedSourceInterfaceMethodBinding?>
    readonly externalTargets: List<MethodInfo>
    readonly externalTargetBindings: List<ColumnarExternalInterfaceMethodBinding?>
    readonly seenSourceTargets: HashSet<MethodInfo>
    readonly seenExternalTargets: HashSet<MethodInfo>

    SourceTargetCount: int => sourceTargets.Count
    ExternalTargetCount: int => externalTargets.Count

    func SourceTargetAt(index: int): MethodInfo {
        if index < 0 || index >= sourceTargets.Count {
            throw new InvalidOperationException("A source-interface target index is out of range.")
        }
        return sourceTargets[index]
    }

    func ExternalTargetAt(index: int): MethodInfo {
        if index < 0 || index >= externalTargets.Count {
            throw new InvalidOperationException("An external-interface target index is out of range.")
        }
        return externalTargets[index]
    }

    constructor(baseMethodAttributes: int, requestsBaseOverride: bool, declineOwnerName: string, memberName: string, returnCanonical: string, parameterCanonicals: string[]) {
        if declineOwnerName == null || memberName == null || returnCanonical == null || parameterCanonicals == null {
            throw new InvalidOperationException("Method-override declaration facts cannot be null.")
        }

        BaseMethodAttributes = baseMethodAttributes
        RequestsBaseOverride = requestsBaseOverride
        DeclaresAccessibilityWord = false
        DeclineOwnerName = declineOwnerName
        MemberName = memberName
        ReturnCanonical = returnCanonical
        ParameterCanonicals = CopyStrings(parameterCanonicals)
        sourceTargets = new List<MethodInfo>()
        sourceTargetBindings = new List<ColumnarSourceInterfaceMethodBinding?>()
        closedSourceTargetBindings = new List<ColumnarClosedSourceInterfaceMethodBinding?>()
        externalTargets = new List<MethodInfo>()
        externalTargetBindings = new List<ColumnarExternalInterfaceMethodBinding?>()
        seenSourceTargets = new HashSet<MethodInfo>()
        seenExternalTargets = new HashSet<MethodInfo>()
    }

    static func BaseTargetKind(): int {
        return 0
    }

    static func SourceInterfaceTargetKind(): int {
        return 1
    }

    static func ExternalInterfaceTargetKind(): int {
        return 2
    }

    func AddSourceTarget(target: MethodInfo) {
        if target == null {
            throw new InvalidOperationException("A source-interface override target cannot be null.")
        }
        if seenSourceTargets.Add(target) {
            sourceTargets.Add(target)
            sourceTargetBindings.Add(null)
            closedSourceTargetBindings.Add(null)
        }
    }

    func AddSourceTarget(binding: ColumnarSourceInterfaceMethodBinding) {
        if binding == null || binding.Target == null {
            throw new InvalidOperationException("A structural source-interface override target cannot be null.")
        }
        target := binding.Target
        if seenSourceTargets.Add(target) {
            sourceTargets.Add(target)
            sourceTargetBindings.Add(binding)
            closedSourceTargetBindings.Add(null)
        }
    }

    func AddSourceTarget(binding: ColumnarClosedSourceInterfaceMethodBinding) {
        if binding == null {
            throw new InvalidOperationException("A structural closed source-interface override target cannot be null.")
        }
        target := binding.Target
        if !binding.Matched || target == null {
            throw new InvalidOperationException("A structural closed source-interface override target cannot be null.")
        }
        if seenSourceTargets.Add(target) {
            sourceTargets.Add(target)
            sourceTargetBindings.Add(null)
            closedSourceTargetBindings.Add(binding)
        }
    }

    func TryAddSourceInterfaceTarget(
        interfaceDefinition: ColumnarStructDef,
        memberName: string,
        returnType: Type,
        parameterTypes: Type[],
        table: ColumnarStructuralTypeReferenceTable
    ): bool {
        return TryAddSourceInterfaceTarget(interfaceDefinition, memberName, returnType, parameterTypes, table, null)
    }

    func TryAddSourceInterfaceTarget(
        interfaceDefinition: ColumnarStructDef,
        memberName: string,
        returnType: Type,
        parameterTypes: Type[],
        table: ColumnarStructuralTypeReferenceTable,
        excludedTargets: HashSet<MethodInfo>?
    ): bool {
        binding: ColumnarSourceInterfaceMethodBinding? = null
        if !ColumnarSourceInterfaceMethodResolver.TryFind(
            interfaceDefinition,
            memberName,
            returnType,
            parameterTypes,
            table,
            out binding
        ) || binding == null {
            return false
        }
        if excludedTargets != null && excludedTargets.Contains(binding.Target) {
            return false
        }
        AddSourceTarget(binding)
        return true
    }

    func TryAddClosedSourceInterfaceTarget(
        closedInterfaceType: Type,
        mappingOpenDefinition: ColumnarStructDef,
        memberName: string,
        returnType: Type,
        parameterTypes: Type[],
        table: ColumnarStructuralTypeReferenceTable
    ): bool {
        return TryAddClosedSourceInterfaceTarget(closedInterfaceType, mappingOpenDefinition, memberName, returnType, parameterTypes, table, null)
    }

    func TryAddClosedSourceInterfaceTarget(
        closedInterfaceType: Type,
        mappingOpenDefinition: ColumnarStructDef,
        memberName: string,
        returnType: Type,
        parameterTypes: Type[],
        table: ColumnarStructuralTypeReferenceTable,
        excludedTargets: HashSet<MethodInfo>?
    ): bool {
        binding: ColumnarClosedSourceInterfaceMethodBinding? = null
        if !ColumnarClosedGenericMemberResolver.TryFindSourceInterfaceMethod(
            closedInterfaceType,
            mappingOpenDefinition,
            memberName,
            returnType,
            parameterTypes,
            table,
            out binding
        ) || binding == null {
            return false
        }
        if excludedTargets != null && excludedTargets.Contains(binding.Target) {
            return false
        }
        AddSourceTarget(binding)
        return true
    }

    func AddExternalTarget(target: MethodInfo) {
        if target == null {
            throw new InvalidOperationException("An external-interface override target cannot be null.")
        }
        if seenExternalTargets.Add(target) {
            externalTargets.Add(target)
            externalTargetBindings.Add(null)
        }
    }

    func AddExternalTarget(binding: ColumnarExternalInterfaceMethodBinding) {
        if binding == null || binding.Target == null {
            throw new InvalidOperationException("A structural external-interface override target cannot be null.")
        }
        target := binding.Target
        if seenExternalTargets.Add(target) {
            externalTargets.Add(target)
            externalTargetBindings.Add(binding)
        }
    }

    func Complete(baseType: Type?, returnType: Type, parameterTypes: Type[]): ColumnarMethodOverrideCompletion {
        return CompleteCore(baseType, null, null, returnType, parameterTypes, null, false)
    }

    func Complete(
        baseType: Type?,
        declarationName: string,
        returnType: Type,
        parameterTypes: Type[],
        table: ColumnarStructuralTypeReferenceTable
    ): ColumnarMethodOverrideCompletion {
        return CompleteCore(baseType, null, declarationName, returnType, parameterTypes, table, true)
    }

    // The overload the emitter uses: it can also hand over the SOURCE base definition, so an
    // `override` of a member declared by another class in this same compilation resolves against
    // that class's own declaration table rather than against an unbaked `TypeBuilder`.
    func Complete(
        baseType: Type?,
        sourceBaseDefinition: ColumnarStructDef?,
        declarationName: string,
        returnType: Type,
        parameterTypes: Type[],
        table: ColumnarStructuralTypeReferenceTable
    ): ColumnarMethodOverrideCompletion {
        return CompleteCore(baseType, sourceBaseDefinition, declarationName, returnType, parameterTypes, table, true)
    }

    func CompleteCore(
        baseType: Type?,
        sourceBaseDefinition: ColumnarStructDef?,
        declarationName: string?,
        returnType: Type,
        parameterTypes: Type[],
        table: ColumnarStructuralTypeReferenceTable?,
        captureDeclaration: bool
    ): ColumnarMethodOverrideCompletion {
        baseTarget: MethodInfo? = null
        baseBinding: ColumnarBaseMethodBinding? = null
        baseAccessibility := -1
        if RequestsBaseOverride {
            matchedBase := new ColumnarBaseMethodMatch(baseType, MemberName, returnType, parameterTypes)
            if matchedBase.Matched {
                baseTarget = matchedBase.RequiredTarget()
                baseAccessibility = ColumnarBaseMethodMatch.AccessibilityAttributesOf(baseTarget)
                if table != null {
                    baseBinding = new ColumnarBaseMethodBinding(matchedBase, table)
                }
            } else {
                // A base class BEING EMITTED alongside this one. The match proves the slot exists
                // and is open; the CLR then binds the override by name and signature, so no
                // MethodImpl row is written and no target is carried.
                matchedSourceBase := new ColumnarSourceBaseMethodMatch(sourceBaseDefinition, MemberName, returnType, parameterTypes)
                if matchedSourceBase.Matched {
                    baseAccessibility = ColumnarBaseMethodMatch.AccessibilityAttributesOf(matchedSourceBase.RequiredTarget())
                }
                if !matchedSourceBase.Matched {
                    message := "no overridable base member matches '" + MemberName + "' for '" + DeclineOwnerName + "'"
                    return new ColumnarMethodOverrideCompletion(
                        false,
                        "emit.declaration.override-target",
                        message,
                        DeclineOwnerName,
                        BaseMethodAttributes,
                        new ColumnarResolvedMethodOverride[](0)
                    )
                }
            }
        }

        attributes := BaseMethodAttributes
        if sourceTargets.Count > 0 || externalTargets.Count > 0 {
            attributes = attributes | 64 | 32 | 256
        }
        if RequestsBaseOverride {
            attributes = (attributes | 64) & ~256

            // AN `override` TAKES THE ACCESSIBILITY OF THE SLOT IT REUSES, unless the source said
            // otherwise in so many words. A slot's accessibility belongs to the type that OPENED it:
            // `override func SetItem(...)` over `Collection<T>`'s `protected virtual SetItem` is a
            // replacement of that member, not a decision to publish it, and the PascalCase spelling
            // that would otherwise make it public is a default rather than a statement. A written
            // word is still a statement and is honoured — the CLR permits an override to widen, and
            // refuses only one that narrows.
            if !DeclaresAccessibilityWord && baseAccessibility >= 0 {
                attributes = (attributes & ~7) | baseAccessibility
            }
        }

        targetCount := sourceTargets.Count + externalTargets.Count
        if baseTarget != null {
            targetCount = targetCount + 1
        }
        targets := new ColumnarResolvedMethodOverride[](targetCount)
        cursor := 0
        if baseTarget != null {
            if baseBinding != null {
                targets[cursor] = CreateResolvedBaseTarget(BaseTargetKind(), 0, baseBinding)
            } else {
                targets[cursor] = CreateResolvedTarget(BaseTargetKind(), 0, baseTarget)
            }
            cursor = cursor + 1
        }

        index := 0
        while index < sourceTargets.Count {
            sourceBinding := sourceTargetBindings[index]
            closedSourceBinding := closedSourceTargetBindings[index]
            if sourceBinding != null && closedSourceBinding != null {
                throw new InvalidOperationException("A source-interface target cannot retain two structural bindings.")
            }
            if sourceBinding != null {
                targets[cursor] = CreateResolvedSourceTarget(SourceInterfaceTargetKind(), index, sourceBinding)
            } else if closedSourceBinding != null {
                targets[cursor] = CreateResolvedClosedSourceTarget(SourceInterfaceTargetKind(), index, closedSourceBinding)
            } else {
                targets[cursor] = CreateResolvedTarget(SourceInterfaceTargetKind(), index, sourceTargets[index])
            }
            cursor = cursor + 1
            index = index + 1
        }

        index = 0
        while index < externalTargets.Count {
            externalBinding := externalTargetBindings[index]
            if externalBinding != null {
                targets[cursor] = CreateResolvedExternalTarget(ExternalInterfaceTargetKind(), index, externalBinding)
            } else {
                targets[cursor] = CreateResolvedTarget(ExternalInterfaceTargetKind(), index, externalTargets[index])
            }
            cursor = cursor + 1
            index = index + 1
        }

        if captureDeclaration {
            declarationNameValue := declarationName
            tableValue := table
            if declarationNameValue == null || tableValue == null {
                throw new InvalidOperationException("A structural method completion requires declaration facts and its emission table.")
            }
            return new ColumnarMethodOverrideCompletion(
                true,
                "",
                "",
                DeclineOwnerName,
                attributes,
                declarationNameValue,
                returnType,
                parameterTypes,
                targets
            )
        }
        return new ColumnarMethodOverrideCompletion(true, "", "", DeclineOwnerName, attributes, targets)
    }

    func CreateResolvedTarget(kind: int, ordinal: int, target: MethodInfo): ColumnarResolvedMethodOverride {
        return new ColumnarResolvedMethodOverride(
            kind,
            ordinal,
            MemberName,
            ReturnCanonical,
            ParameterCanonicals,
            target
        )
    }

    func CreateResolvedBaseTarget(kind: int, ordinal: int, binding: ColumnarBaseMethodBinding): ColumnarResolvedMethodOverride {
        return new ColumnarResolvedMethodOverride(
            kind,
            ordinal,
            MemberName,
            ReturnCanonical,
            ParameterCanonicals,
            binding
        )
    }

    func CreateResolvedSourceTarget(kind: int, ordinal: int, binding: ColumnarSourceInterfaceMethodBinding): ColumnarResolvedMethodOverride {
        return new ColumnarResolvedMethodOverride(
            kind,
            ordinal,
            MemberName,
            ReturnCanonical,
            ParameterCanonicals,
            binding
        )
    }

    func CreateResolvedClosedSourceTarget(kind: int, ordinal: int, binding: ColumnarClosedSourceInterfaceMethodBinding): ColumnarResolvedMethodOverride {
        return new ColumnarResolvedMethodOverride(
            kind,
            ordinal,
            MemberName,
            ReturnCanonical,
            ParameterCanonicals,
            binding
        )
    }

    func CreateResolvedExternalTarget(kind: int, ordinal: int, binding: ColumnarExternalInterfaceMethodBinding): ColumnarResolvedMethodOverride {
        return new ColumnarResolvedMethodOverride(
            kind,
            ordinal,
            MemberName,
            ReturnCanonical,
            ParameterCanonicals,
            binding
        )
    }

    static func CopyStrings(values: string[]): string[] {
        copy := new string[](values.Length)
        index := 0
        while index < values.Length {
            copy[index] = values[index]
            index = index + 1
        }
        return copy
    }
}

class ColumnarMethodOverrideRows {
    Methods: ColumnarMethodOverrideDeclaration[][]

    constructor(methods: ColumnarMethodOverrideDeclaration[][]) {
        Methods = methods
    }
}

// The PROPERTY family, jagged by declaring struct. A property is not a member the CLR emits directly:
// it is a name plus a pair of ACCESSOR METHODS, so the row carries the accessor word, both accessor
// names and the setter's `value` ordinal.
class ColumnarPropertyRows {
    StructCount: int
    AccessorWords: int[][]
    GetterNames: string[][]
    SetterNames: string[][]
    HasSetter: bool[][]
    HasMsBuildRequiredAttribute: bool[][]
    // Property metadata stays columnar through planning so both static and instance emit paths
    // attach the same exact framework marker.
    HasMsBuildOutputAttribute: bool[][]
    ValueOrdinals: int[][]

    constructor(
        structCount: int,
        accessorWords: int[][],
        getterNames: string[][],
        setterNames: string[][],
        hasSetter: bool[][],
        hasMsBuildRequiredAttribute: bool[][],
        hasMsBuildOutputAttribute: bool[][],
        valueOrdinals: int[][]
    ) {
        StructCount = structCount
        AccessorWords = accessorWords
        GetterNames = getterNames
        SetterNames = setterNames
        HasSetter = hasSetter
        HasMsBuildRequiredAttribute = hasMsBuildRequiredAttribute
        HasMsBuildOutputAttribute = hasMsBuildOutputAttribute
        ValueOrdinals = valueOrdinals
    }
}

// CUSTOM ATTRIBUTES, IN ATTACHMENT ORDER. Each outer index identifies its source declaration;
// each inner sequence is the complete ordered attachment list for that owner. Empty means absent.
// The first three families bind their sole constructor to IsByRefLike(), IsReadOnly() (on a
// `readonly struct`) and IsReadOnly() (on a value-struct union) respectively.
// Test slots bind 0 to Trait(string, string), 1 to Fact(); slot order is data, not executor policy.
// Source lists retain stable ordinals through emission. These rows capture attribute data, not the
// rest of each source declaration; executors treat the resulting arrays as read-only.
// Constructor resolution is still S2.2: missing IsByRefLike declines, missing IsReadOnly is skipped,
// and missing test constructors produce the existing emit.tests.framework decline before any test.
class ColumnarCustomAttributeRows {
    StructByRefLikeBlobs: byte[][][]
    StructReadOnlyBlobs: byte[][][]
    UnionReadOnlyBlobs: byte[][][]
    TestConstructorSlots: int[]
    TestBlobs: byte[][][]

    constructor(structByRefLikeBlobs: byte[][][], structReadOnlyBlobs: byte[][][], unionReadOnlyBlobs: byte[][][], testConstructorSlots: int[], testBlobs: byte[][][]) {
        StructByRefLikeBlobs = structByRefLikeBlobs
        StructReadOnlyBlobs = structReadOnlyBlobs
        UnionReadOnlyBlobs = unionReadOnlyBlobs
        TestConstructorSlots = testConstructorSlots
        TestBlobs = testBlobs
    }
}

// P/INVOKE declarations retain source struct/method ordinals. A null slot is an ordinary method;
// selected records capture native metadata, including a deferred decline, but no runtime types.
// Signature resolution and shared parameter/default metadata still run at their existing phases.
class ColumnarPInvokeDeclaration {
    IsValid: bool
    DeclineCode: string
    DeclineMessage: string
    DeclineOwnerName: string
    MethodName: string
    LibraryName: string
    EntryPointName: string
    MethodAttributes: int
    ManagedCallingConvention: int
    UnmanagedCallingConvention: int
    CharacterSet: int
    ImplementationFlagsMask: int

    constructor(isValid: bool, declineCode: string, declineMessage: string, declineOwnerName: string, methodName: string, libraryName: string, entryPointName: string, methodAttributes: int, managedCallingConvention: int, unmanagedCallingConvention: int, characterSet: int, implementationFlagsMask: int) {
        IsValid = isValid
        DeclineCode = declineCode
        DeclineMessage = declineMessage
        DeclineOwnerName = declineOwnerName
        MethodName = methodName
        LibraryName = libraryName
        EntryPointName = entryPointName
        MethodAttributes = methodAttributes
        ManagedCallingConvention = managedCallingConvention
        UnmanagedCallingConvention = unmanagedCallingConvention
        CharacterSet = characterSet
        ImplementationFlagsMask = implementationFlagsMask
    }

    func MergeImplementationFlags(currentFlags: int): int {
        return currentFlags | ImplementationFlagsMask
    }
}

class ColumnarPInvokeRows {
    Methods: ColumnarPInvokeDeclaration[][]

    constructor(methods: ColumnarPInvokeDeclaration[][]) {
        Methods = methods
    }
}

class ColumnarDeclarationPlan {
    PInvokes: ColumnarPInvokeRows
    CustomAttributes: ColumnarCustomAttributeRows
    Properties: ColumnarPropertyRows
    Methods: ColumnarMethodRows
    MethodOverrides: ColumnarMethodOverrideRows
    Fields: ColumnarFieldRows
    TypeDefs: ColumnarTypeDefRows
    AssemblyName: string
    ModuleName: string
    EnumCount: int
    EnumExactNames: string[]
    EnumIsStringBacked: bool[]
    EnumTypeAttributes: int[]
    EnumMemberNames: string[][]
    EnumMemberValues: int[][]
    EnumMemberStringValues: string[][]

    constructor(
        pInvokes: ColumnarPInvokeRows,
        customAttributes: ColumnarCustomAttributeRows,
        properties: ColumnarPropertyRows,
        methods: ColumnarMethodRows,
        methodOverrides: ColumnarMethodOverrideRows,
        fields: ColumnarFieldRows,
        typeDefs: ColumnarTypeDefRows,
        assemblyName: string,
        moduleName: string,
        enumCount: int,
        enumExactNames: string[],
        enumIsStringBacked: bool[],
        enumTypeAttributes: int[],
        enumMemberNames: string[][],
        enumMemberValues: int[][],
        enumMemberStringValues: string[][]
    ) {
        PInvokes = pInvokes
        CustomAttributes = customAttributes
        Properties = properties
        Methods = methods
        MethodOverrides = methodOverrides
        Fields = fields
        TypeDefs = typeDefs
        AssemblyName = assemblyName
        ModuleName = moduleName
        EnumCount = enumCount
        EnumExactNames = enumExactNames
        EnumIsStringBacked = enumIsStringBacked
        EnumTypeAttributes = enumTypeAttributes
        EnumMemberNames = enumMemberNames
        EnumMemberValues = enumMemberValues
        EnumMemberStringValues = enumMemberStringValues
    }
}

class ColumnarDeclarationPlanner {
    static func IsValidPInvoke(method: ColumnarFunctionInput): bool {
        return ColumnarFunctionModifierFlags.HasNativeImportModifier(method.ModifierFlags) && !string.IsNullOrEmpty(method.NativeImportLibraryName) && !string.IsNullOrEmpty(method.NativeImportEntryPoint) && method.TypeParamNames.Length == 0 && !method.IsAsync
    }

    static func BuildPInvokes(program: ColumnarProgramInput, methodRows: ColumnarMethodRows): ColumnarPInvokeRows {
        structs := program.Structs
        rows := new ColumnarPInvokeDeclaration[][](structs.Count)
        index := 0
        while index < structs.Count {
            owner := structs[index]
            methods := owner.Methods
            declarations := new ColumnarPInvokeDeclaration[](methods.Count)
            member := 0
            while member < methods.Count {
                method := methods[member]
                // The native branch exists only in the static-method walk. Do not admit a bodyless
                // instance method here or impose a new restriction on generic declaring types.
                if method.IsStatic && method.IsBodylessNativeImport {
                    valid := IsValidPInvoke(method)
                    declineCode := ""
                    declineMessage := ""
                    if !valid {
                        declineCode = "emit.declaration.native-import"
                        declineMessage = "native import metadata was invalid for '" + owner.Name + "." + method.Name + "'"
                    }
                    // MethodAttributes.PinvokeImpl=8192; CallingConventions.Standard=1;
                    // CallingConvention.Cdecl=2; CharSet.Ansi=2; MethodImplAttributes.PreserveSig=128.
                    declarations[member] = new ColumnarPInvokeDeclaration(
                        valid,
                        declineCode,
                        declineMessage,
                        owner.Name,
                        method.Name,
                        method.NativeImportLibraryName,
                        method.NativeImportEntryPoint,
                        methodRows.StructMethodAttributeWords[index][member] | 8192,
                        1,
                        2,
                        2,
                        128
                    )
                }
                member = member + 1
            }
            rows[index] = declarations
            index = index + 1
        }
        return new ColumnarPInvokeRows(rows)
    }

    static func BuildCustomAttributes(program: ColumnarProgramInput): ColumnarCustomAttributeRows {
        empty := new byte[][](0)
        noArgument: byte[] = null
        marker: byte[][] = null
        structs := program.Structs
        structBlobs := new byte[][][](structs.Count)
        structReadOnlyBlobs := new byte[][][](structs.Count)
        index := 0
        while index < structs.Count {
            structBlobs[index] = empty
            structReadOnlyBlobs[index] = empty
            if structs[index].IsRefStruct || structs[index].IsReadonlyStruct {
                if marker == null {
                    noArgument = ColumnarAttributeBlobs.NoArgument()
                    marker = new byte[][](1)
                    marker[0] = noArgument
                }
                if structs[index].IsRefStruct {
                    structBlobs[index] = marker
                }
                if structs[index].IsReadonlyStruct {
                    structReadOnlyBlobs[index] = marker
                }
            }
            index = index + 1
        }

        unions := program.Unions
        unionBlobs := new byte[][][](unions.Count)
        index = 0
        while index < unions.Count {
            unionBlobs[index] = empty
            if unions[index].IsValueStruct {
                if marker == null {
                    noArgument = ColumnarAttributeBlobs.NoArgument()
                    marker = new byte[][](1)
                    marker[0] = noArgument
                }
                unionBlobs[index] = marker
            }
            index = index + 1
        }

        tests := program.Tests
        testCount := 0
        if tests != null {
            testCount = tests.Count
        }
        slots := new int[](0)
        testBlobs := new byte[][][](testCount)
        if tests != null && testCount > 0 {
            slots = new int[](2)
            slots[0] = 0
            slots[1] = 1
            if noArgument == null {
                noArgument = ColumnarAttributeBlobs.NoArgument()
            }
            index = 0
            while index < testCount {
                blobs := new byte[][](2)
                blobs[0] = ColumnarAttributeBlobs.TwoStrings(ColumnarAttributeBlobs.DescriptionTraitKey(), tests[index].Description)
                blobs[1] = noArgument
                testBlobs[index] = blobs
                index = index + 1
            }
        }
        return new ColumnarCustomAttributeRows(structBlobs, structReadOnlyBlobs, unionBlobs, slots, testBlobs)
    }

    // `TypeAttributes` (ECMA-335 II.23.1.15) as integers, for the same reason
    // `ColumnarGenericConstraintPlanner` writes `GenericParameterAttributes` as integers: the bits are
    // CLR-side and the host casts once at the `Define*` call. Public 0x1, Class 0x0, Abstract 0x80,
    // Sealed 0x100.
    static func PublicTypeAttribute(): int {
        return 1
    }

    static func AbstractTypeAttribute(): int {
        return 128
    }

    static func SealedTypeAttribute(): int {
        return 256
    }

    // `beforefieldinit` tells the CLR that a type's static initialization may run at any point before
    // the first static-field access rather than exactly at it. C# sets it on every type that does not
    // declare a static constructor in source, and N# has no static-constructor spelling: a type's only
    // static initialization is its field initializers, which the emitter gathers into a synthesized
    // `.cctor`. So every source class and struct carries the bit, exactly as the C# equivalent does.
    static func BeforeFieldInitTypeAttribute(): int {
        return 1048576
    }

    static func InterfaceTypeAttribute(): int {
        return 32
    }

    // An interface is <visibility>|Interface|Abstract; a top-level record is Class|<visibility> (Class
    // is zero); a top-level struct is Sealed|<visibility>.
    //
    // <visibility> IS NOT ALWAYS `Public`. A camelCase type name is not exported from its package, and
    // such a type is emitted `NotPublic` — which the CLR reads as assembly-only — exactly as a camelCase
    // member is emitted `assembly` and a camelCase NESTED type has been emitted `NestedAssembly` all
    // along. The no-argument forms below keep answering `Public` because a caller with no name to ask
    // about cannot be answered any other way.
    static func InterfaceTypeAttributes(): int {
        return InterfaceTypeAttributes(PublicTypeAttribute())
    }

    static func InterfaceTypeAttributes(visibilityAttribute: int): int {
        return visibilityAttribute | InterfaceTypeAttribute() | AbstractTypeAttribute()
    }

    // THE NESTED ASYMMETRY IS LOAD-BEARING AND IS REPRODUCED EXACTLY. A TOP-LEVEL type ORs `Public`;
    // a NESTED one ORs its own `NestedVisibilityAttributes` word INSTEAD -- never both. Folding the
    // two would flip the visibility of every nested type in the estate.
    static func StructTypeAttributesFor(isReference: bool, isSealed: bool, isNested: bool, nestedVisibilityAttributes: int): int {
        return StructTypeAttributesFor(isReference, isSealed, false, isNested, nestedVisibilityAttributes)
    }

    static func StructTypeAttributesFor(isReference: bool, isSealed: bool, isAbstract: bool, isNested: bool, nestedVisibilityAttributes: int): int {
        return StructTypeAttributesFor(isReference, isSealed, isAbstract, isNested, nestedVisibilityAttributes, PublicTypeAttribute())
    }

    static func StructTypeAttributesFor(isReference: bool, isSealed: bool, isAbstract: bool, isNested: bool, nestedVisibilityAttributes: int, topLevelVisibilityAttributes: int): int {
        bits := BeforeFieldInitTypeAttribute()
        if !isReference || isSealed {
            bits = bits | SealedTypeAttribute()
        }

        // `abstract class C` is `Abstract` in metadata, which is the bit `newobj` consults. A value
        // type can never carry it — `abstract struct` is not a shape the language admits — so the
        // reference test is the whole guard.
        if isReference && isAbstract {
            bits = bits | AbstractTypeAttribute()
        }

        if isNested {
            return bits | nestedVisibilityAttributes
        }
        return bits | topLevelVisibilityAttributes
    }

    // A STRING-BACKED enum is not a CLR enum at all — it is an `abstract sealed` class of literal
    // string fields, because the CLR has no string-underlying enum. An INT-backed one is published as
    // the VISIBILITY alone; the emitter ORs `Sealed` on and names `System.Enum` as the base.
    static func StringBackedEnumTypeAttributes(): int {
        return StringBackedEnumTypeAttributes(PublicTypeAttribute())
    }

    static func StringBackedEnumTypeAttributes(visibilityAttribute: int): int {
        return visibilityAttribute | AbstractTypeAttribute() | SealedTypeAttribute()
    }

    static func IntBackedEnumTypeAttributes(): int {
        return PublicTypeAttribute()
    }

    static func IntBackedEnumTypeAttributes(visibilityAttribute: int): int {
        return visibilityAttribute
    }

    // A string-backed member whose value was not spelled takes its own NAME as the value. The rule
    // lived in a ternary inside the emit loop and is a planner rule: it decides a stored constant.
    static func EnumMemberStringValueAt(input: ColumnarEnumInput, index: int): string {
        if index < input.MemberStringValues.Length {
            return input.MemberStringValues[index]
        }
        return input.MemberNames[index]
    }

    // A STATIC accessor: Public|Static|HideBySig|SpecialName = 2198. An INSTANCE accessor drops
    // Static: 2182. `SpecialName` is what marks the method as an accessor rather than an ordinary
    // method called `get_X`.
    //
    // 2198 is also what `StaticMethodAttributes(isOperator: true)` produces, because a static
    // operator carries the same four flags. That is an AGREEMENT OF FLAGS, NOT A SHARED RULE -- an
    // operator is SpecialName because its name begins `op_`, an accessor because it is an accessor --
    // so the two are computed separately and must not be unified.
    static func StaticAccessorAttributes(): int {
        return PublicFieldAttribute() | StaticMethodAttribute() | HideBySigMethodAttribute() | SpecialNameMethodAttribute()
    }

    static func InstanceAccessorAttributes(): int {
        return PublicFieldAttribute() | HideBySigMethodAttribute() | SpecialNameMethodAttribute()
    }

    // The CLR spells a property's accessors `get_<Name>` and `set_<Name>`. Four call sites built
    // these by concatenation; the names are metadata, so they are planned.
    //
    // AN EXPLICIT INTERFACE IMPLEMENTATION PUTS THE PREFIX INSIDE THE QUALIFICATION, and this is
    // measured rather than assumed: the BCL's own `List<T>` carries
    // `System.Collections.IList.get_Item` beside `System.Collections.IList.Item`. Writing
    // `get_System.Collections.IList.Item` would be a name no consumer looks for.
    static func PropertyGetterName(propertyName: string): string {
        return ExplicitInterfaceAccessorName("get_", propertyName)
    }

    static func PropertySetterName(propertyName: string): string {
        return ExplicitInterfaceAccessorName("set_", propertyName)
    }

    static func ExplicitInterfaceAccessorName(prefix: string, propertyName: string): string {
        qualifier := ExplicitInterfaceMemberFacts.QualifierOf(propertyName)
        if qualifier == "" {
            return prefix + propertyName
        }

        return ExplicitInterfaceMemberFacts.MetadataAccessorName(qualifier, prefix, ExplicitInterfaceMemberFacts.SimpleNameOf(propertyName))
    }

    // AN EXPLICIT VALUE MEMBER'S ACCESSORS ARE PRIVATE, FINAL, VIRTUAL AND NEWSLOT, for exactly the
    // reasons its method twin's are — plus `SpecialName`, which every accessor carries.
    static func ExplicitInterfaceAccessorAttributes(): int {
        return PrivateFieldAttribute() | HideBySigMethodAttribute() | SpecialNameMethodAttribute() | FinalMethodAttribute() | VirtualMethodAttribute() | NewSlotMethodAttribute()
    }

    // A setter's `value` IS its parameter zero, so its ordinal is the ordinary parameter rule -- 0 on
    // a static accessor, 1 on an instance one, because `this` takes argument zero there. The rule is
    // REUSED from the method family rather than restated, so the two can never drift apart.
    static func PropertyValueOrdinal(isStatic: bool): int {
        return ParameterOrdinalFor(0, !isStatic)
    }

    static func BuildProperties(program: ColumnarProgramInput): ColumnarPropertyRows {
        structs := program.Structs
        count := structs.Count
        words := new int[][](count)
        getters := new string[][](count)
        setters := new string[][](count)
        hasSetters := new bool[][](count)
        hasMsBuildRequiredAttributes := new bool[][](count)
        hasMsBuildOutputAttributes := new bool[][](count)
        ordinals := new int[][](count)

        index := 0
        while index < count {
            properties := structs[index].Properties
            propertyCount := properties.Count
            propertyWords := new int[](propertyCount)
            propertyGetters := new string[](propertyCount)
            propertySetters := new string[](propertyCount)
            propertyHasSetters := new bool[](propertyCount)
            propertyHasMsBuildRequiredAttributes := new bool[](propertyCount)
            propertyHasMsBuildOutputAttributes := new bool[](propertyCount)
            propertyOrdinals := new int[](propertyCount)
            member := 0
            while member < propertyCount {
                property := properties[member]
                if property.IsStatic {
                    propertyWords[member] = StaticAccessorAttributes()
                } else if ExplicitInterfaceMemberFacts.IsExplicitMemberName(property.Name) {
                    propertyWords[member] = ExplicitInterfaceAccessorAttributes()
                } else {
                    // A dispatched property's accessors take the slot attributes its inheritance word
                    // means — the same word an auto-property's accessors take.
                    propertyWords[member] = ColumnarAutoPropertyEmitter.AccessorAttributeWord(PublicFieldAttribute(), false, property.InheritanceKind, true, false)
                }
                propertyGetters[member] = PropertyGetterName(property.Name)
                propertySetters[member] = PropertySetterName(property.Name)
                propertyHasSetters[member] = property.Setter != null
                propertyHasMsBuildRequiredAttributes[member] = property.HasMsBuildRequiredAttribute
                propertyHasMsBuildOutputAttributes[member] = property.HasMsBuildOutputAttribute
                propertyOrdinals[member] = PropertyValueOrdinal(property.IsStatic)
                member = member + 1
            }
            words[index] = propertyWords
            getters[index] = propertyGetters
            setters[index] = propertySetters
            hasSetters[index] = propertyHasSetters
            hasMsBuildRequiredAttributes[index] = propertyHasMsBuildRequiredAttributes
            hasMsBuildOutputAttributes[index] = propertyHasMsBuildOutputAttributes
            ordinals[index] = propertyOrdinals
            index = index + 1
        }

        return new ColumnarPropertyRows(count, words, getters, setters, hasSetters, hasMsBuildRequiredAttributes, hasMsBuildOutputAttributes, ordinals)
    }

    static func StaticMethodAttribute(): int {
        return 16
    }

    static func PrivateMethodAttribute(): int {
        return 1
    }

    static func AssemblyMethodAttribute(): int {
        return 3
    }

    static func FamilyMethodAttribute(): int {
        return 4
    }

    static func FamilyOrAssemblyMethodAttribute(): int {
        return 5
    }

    // `private protected` — a deriving type in this assembly, and nobody else.
    static func FamilyAndAssemblyMethodAttribute(): int {
        return 2
    }

    static func VirtualMethodAttribute(): int {
        return 64
    }

    // `MethodAttributes.Final` — the slot this method occupies may not be overridden again. It is
    // what `sealed override` puts in metadata.
    static func FinalMethodAttribute(): int {
        return 32
    }

    static func HideBySigMethodAttribute(): int {
        return 128
    }

    static func NewSlotMethodAttribute(): int {
        return 256
    }

    static func AbstractMethodAttribute(): int {
        return 1024
    }

    static func SpecialNameMethodAttribute(): int {
        return 2048
    }

    // `Public` is 6 for a method exactly as it is for a field -- one accessibility encoding, two
    // member kinds -- so the field constant is reused rather than duplicated under a second name.
    // A STATIC method: Public|Static|HideBySig = 150.
    //
    // THE OPERATOR TEST IS A NAME-PREFIX RULE THAT DECIDES METADATA. A method whose name begins
    // `op_` is marked SpecialName (2198), which is what makes the CLR and every consumer treat it as
    // an operator rather than an ordinary static method. Nothing else in the declaration says so.
    static func StaticMethodAttributes(isOperatorName: bool): int {
        bits := PublicFieldAttribute() | StaticMethodAttribute() | HideBySigMethodAttribute()
        if isOperatorName {
            return bits | SpecialNameMethodAttribute()
        }
        return bits
    }

    static func IsOperatorMethodName(name: string): bool {
        return name != null && name.StartsWith("op_", StringComparison.Ordinal)
    }

    // An INSTANCE method: Public|HideBySig = 134, before any implementing-interface widening.
    static func InstanceMethodAttributes(): int {
        return PublicFieldAttribute() | HideBySigMethodAttribute()
    }

    // Member visibility follows the language's casing convention unless an explicit CLR-facing
    // modifier overrides it. `public` wins malformed combinations exactly as the analyzer's shared
    // visibility convention does; `protected internal` and `private protected` are the two combined
    // accessibility words, and both are asked BEFORE their single-word halves so a pair is not read as
    // whichever half happens to be tested first.
    // Lowercase members are assembly-visible so calls from another file in the same package remain
    // legal, while an explicit private modifier produces a genuinely private CLR member.
    static func MethodVisibilityAttributes(name: string, modifierFlags: int): int {
        if (modifierFlags & 1) != 0 {
            return PublicFieldAttribute()
        }
        if (modifierFlags & 8) != 0 && (modifierFlags & 2) != 0 {
            return FamilyAndAssemblyMethodAttribute()
        }
        if (modifierFlags & 8) != 0 && (modifierFlags & 4) != 0 {
            return FamilyOrAssemblyMethodAttribute()
        }
        if (modifierFlags & 2) != 0 {
            return PrivateMethodAttribute()
        }
        if (modifierFlags & 8) != 0 {
            return FamilyMethodAttribute()
        }
        if (modifierFlags & 4) != 0 {
            return AssemblyMethodAttribute()
        }
        if name != null && name.Length > 0 && char.IsUpper(name[0]) {
            return PublicFieldAttribute()
        }
        return AssemblyMethodAttribute()
    }

    static func StructStaticMethodAttributes(name: string, modifierFlags: int): int {
        if IsOperatorMethodName(name) {
            return StaticMethodAttributes(true)
        }
        return MethodVisibilityAttributes(name, modifierFlags) | StaticMethodAttribute() | HideBySigMethodAttribute()
    }

    static func StructInstanceMethodAttributes(name: string, modifierFlags: int): int {
        // AN EXPLICIT INTERFACE IMPLEMENTATION IS PRIVATE BY CONSTRUCTION, and the casing convention
        // does not apply to it: a member with no accessibility to decide has nothing for a capital
        // letter to say. `private final hidebysig newslot virtual` (481) is what C# emits and what the
        // reachability rule needs — private so the declaring TYPE does not expose it, final+newslot so
        // the slot is this type's own and closed, virtual so the MethodImpl row can name it.
        if ExplicitInterfaceMemberFacts.IsExplicitMemberName(name) {
            return PrivateFieldAttribute() | HideBySigMethodAttribute() | FinalMethodAttribute() | VirtualMethodAttribute() | NewSlotMethodAttribute()
        }

        bits := MethodVisibilityAttributes(name, modifierFlags) | HideBySigMethodAttribute()

        // `abstract` and `virtual` each OPEN a slot, so both take `Virtual|NewSlot`; `abstract` adds
        // `Abstract` and supplies no IL. `override` REUSES the base's slot, and the override
        // completion clears `NewSlot` after it has proved which member is being overridden — the
        // word alone is not evidence that a slot exists to reuse. `sealed` on an override closes the
        // slot with `Final`, which is meaningless without one and so is spelled with `override`.
        if ColumnarFunctionInput.HasAbstractModifier(modifierFlags) {
            return bits | VirtualMethodAttribute() | NewSlotMethodAttribute() | AbstractMethodAttribute()
        }

        if ColumnarFunctionInput.HasVirtualModifier(modifierFlags) {
            return bits | VirtualMethodAttribute() | NewSlotMethodAttribute()
        }

        if ColumnarFunctionInput.HasOverrideModifier(modifierFlags) && ColumnarFunctionInput.HasSealedModifier(modifierFlags) {
            return bits | FinalMethodAttribute()
        }

        return bits
    }

    // An INTERFACE member: Public|Virtual|HideBySig|NewSlot = 454, plus Abstract (1478) unless the
    // interface supplies a default body.
    static func InterfaceMethodAttributes(hasDefaultBody: bool): int {
        bits := PublicFieldAttribute() | VirtualMethodAttribute() | HideBySigMethodAttribute() | NewSlotMethodAttribute()
        if hasDefaultBody {
            return bits
        }
        return bits | AbstractMethodAttribute()
    }

    // A conventionally public FREE FUNCTION is Public|Static|HideBySig = 150, the same CLR method
    // shape as an overloadable static member. The namespace holder carries ordinary method groups,
    // so same-named declarations with distinct parameter signatures must remain distinct methods.
    static func FreeFunctionAttributes(): int {
        return PublicFieldAttribute() | StaticMethodAttribute() | HideBySigMethodAttribute()
    }

    static func FreeFunctionAttributes(name: string, modifierFlags: int): int {
        return FreeFunctionVisibilityAttributes(name, modifierFlags) | StaticMethodAttribute() | HideBySigMethodAttribute()
    }

    // A FREE FUNCTION HAS TWO CLR SHAPES, NOT SIX, and the reason is that it has no containing user
    // type. A member's `private` means "this type only" and the CLR enforces it; a free function's
    // privacy boundary is the PACKAGE (the namespace), which the CLR has no concept of and the
    // analyzer enforces on its own with NL308. So `public` — written, or implied by a PascalCase
    // name — is the one word that widens the emitted method to `Public`; every other spelling,
    // including a written `private` or `internal` and the camelCase default, emits `Assembly`.
    //
    // `Assembly` rather than `Private` is the load-bearing half. Free functions of one namespace are
    // emitted onto that namespace's single free-function type, but a class of the same package, a
    // lambda's display class and a local function's closure are all DIFFERENT CLR types, and each of
    // them may legally call a package-private function. `Private` would make every one of those
    // calls unverifiable IL for a rule the language never stated.
    static func FreeFunctionVisibilityAttributes(name: string, modifierFlags: int): int {
        if (modifierFlags & 1) != 0 {
            return PublicFieldAttribute()
        }

        if (modifierFlags & 2) != 0 || (modifierFlags & 4) != 0 || (modifierFlags & 8) != 0 {
            return AssemblyMethodAttribute()
        }

        if name != null && name.Length > 0 && char.IsUpper(name[0]) {
            return PublicFieldAttribute()
        }

        return AssemblyMethodAttribute()
    }

    // `this` occupies argument 0 of an instance method, so user parameter ordinals shift by one; a
    // static method's do not. One rule, two call sites, and getting it backwards would misread every
    // argument in every body.
    static func ParameterOrdinalShift(isInstance: bool): int {
        if isInstance {
            return 1
        }
        return 0
    }

    static func ParameterOrdinalFor(index: int, isInstance: bool): int {
        return index + ParameterOrdinalShift(isInstance)
    }

    // The only return canonical with no type to resolve.
    static func IsVoidReturnCanonical(returnCanonical: string): bool {
        return returnCanonical == "void"
    }

    static func BuildMethods(program: ColumnarProgramInput): ColumnarMethodRows {
        structs := program.Structs
        structCount := structs.Count
        structWords := new int[][](structCount)
        structVoids := new bool[][](structCount)
        index := 0
        while index < structCount {
            methods := structs[index].Methods
            methodCount := methods.Count
            words := new int[](methodCount)
            voids := new bool[](methodCount)
            member := 0
            while member < methodCount {
                method := methods[member]
                if method.IsStatic {
                    words[member] = StructStaticMethodAttributes(method.Name, method.ModifierFlags)
                } else {
                    words[member] = StructInstanceMethodAttributes(method.Name, method.ModifierFlags)
                }
                voids[member] = IsVoidReturnCanonical(method.ReturnCanonical)
                member = member + 1
            }
            structWords[index] = words
            structVoids[index] = voids
            index = index + 1
        }

        interfaces := program.Interfaces
        interfaceCount := interfaces.Count
        interfaceWords := new int[][](interfaceCount)
        index = 0
        while index < interfaceCount {
            iface := interfaces[index]
            memberCount := iface.MethodNames.Length
            words := new int[](memberCount)
            member := 0
            while member < memberCount {
                words[member] = InterfaceMethodAttributes(iface.MethodBodies[member] != null)
                member = member + 1
            }
            interfaceWords[index] = words
            index = index + 1
        }

        functions := program.Functions
        functionCount := functions.Count
        functionWords := new int[](functionCount)
        functionVoids := new bool[](functionCount)
        index = 0
        while index < functionCount {
            function := functions[index]
            // THE WRITTEN VISIBILITY WORD IS PART OF THE ANSWER. A free function's modifier column
            // carries `async`/`generator`/`native import`; the visibility word is parsed into its own
            // column, so both are read here and `public func helper()` reaches metadata as public.
            functionWords[index] = FreeFunctionAttributes(function.Name, function.ModifierFlags | function.VisibilityModifierFlags)
            functionVoids[index] = IsVoidReturnCanonical(function.ReturnCanonical)
            index = index + 1
        }

        return new ColumnarMethodRows(
            structCount,
            structWords,
            structVoids,
            interfaceCount,
            interfaceWords,
            functionCount,
            functionWords,
            functionVoids
        )
    }

    static func BuildMethodOverrides(program: ColumnarProgramInput, methodRows: ColumnarMethodRows): ColumnarMethodOverrideRows {
        structs := program.Structs
        rows := new ColumnarMethodOverrideDeclaration[][](structs.Count)
        index := 0
        while index < structs.Count {
            owner := structs[index]
            methods := owner.Methods
            declarations := new ColumnarMethodOverrideDeclaration[](methods.Count)
            member := 0
            while member < methods.Count {
                method := methods[member]
                if !method.IsStatic {
                    declaration := new ColumnarMethodOverrideDeclaration(
                        methodRows.StructMethodAttributeWords[index][member],
                        ColumnarFunctionInput.HasOverrideModifier(method.ModifierFlags),
                        owner.Name,
                        method.Name,
                        method.ReturnCanonical,
                        method.ParamCanonicals
                    )
                    declaration.DeclaresAccessibilityWord = DeclaresAccessibilityWord(method.ModifierFlags)
                    declarations[member] = declaration
                }
                member = member + 1
            }
            rows[index] = declarations
            index = index + 1
        }
        return new ColumnarMethodOverrideRows(rows)
    }

    // The modifier bits `MethodVisibilityAttributes` reads: `public` 1, `private` 2, `internal` 4 and
    // `protected` 8. Any one of them is a written statement about accessibility; none of them means the
    // casing convention decides. 32768 was `file` and is no longer a word the language has, so the mask
    // is 15 rather than 32783 — and a bit that cannot be set must not be read, or the next feature to
    // claim 32768 inherits a meaning nobody gave it.
    static func DeclaresAccessibilityWord(modifierFlags: int): bool {
        return (modifierFlags & 15) != 0
    }

    static func PublicFieldAttribute(): int {
        return 6
    }

    static func PrivateFieldAttribute(): int {
        return 1
    }

    static func StaticFieldAttribute(): int {
        return 16
    }

    static func InitOnlyFieldAttribute(): int {
        return 32
    }

    static func LiteralFieldAttribute(): int {
        return 64
    }

    static func HasDefaultFieldAttribute(): int {
        return 32768
    }

    // ONE ACCESSIBILITY WORD PER LEVEL, and it is the SAME encoding a method carries: `FieldAttributes`
    // and `MethodAttributes` share their low three bits (ECMA-335 II.23.1.5 and II.23.1.10), which is
    // why `PublicFieldAttribute` is already reused for methods above.
    static func FieldVisibilityAttributeFor(level: int): int {
        if level == MemberAccessibility.Private {
            return PrivateFieldAttribute()
        }

        if level == MemberAccessibility.PrivateProtected {
            return FamilyAndAssemblyMethodAttribute()
        }

        if level == MemberAccessibility.Assembly {
            return AssemblyMethodAttribute()
        }

        if level == MemberAccessibility.Family {
            return FamilyMethodAttribute()
        }

        if level == MemberAccessibility.FamilyOrAssembly {
            return FamilyOrAssemblyMethodAttribute()
        }

        return PublicFieldAttribute()
    }

    // Private 1 or Public 6; +Static 16 for a static field; +InitOnly 32 for a readonly one;
    // +Literal 64 and +HasDefault 32768 for a const field. Literal storage is static and cannot
    // also carry InitOnly, because the CLR Constant table is the field's complete value contract.
    static func FieldAttributesFor(isStatic: bool, isReadonly: bool, isPrivate: bool, isLiteral: bool = false): int {
        level := isPrivate ? MemberAccessibility.Private : MemberAccessibility.Public
        return FieldAttributesForLevel(isStatic, isReadonly, level, isLiteral)
    }

    // THE SAME COMPUTATION DRIVEN BY THE WRITTEN WORD. A field used to carry one accessibility BIT —
    // private or not — so `protected Seed: int` was emitted `public` while `protected func` beside it
    // was emitted `family`. The level comes from `MemberAccessibility`, which is also what the
    // analyzer refuses an out-of-family read with, so metadata and diagnostic cannot disagree.
    static func FieldAttributesForLevel(isStatic: bool, isReadonly: bool, level: int, isLiteral: bool): int {
        bits := FieldVisibilityAttributeFor(level)
        if isStatic || isLiteral {
            bits = bits | StaticFieldAttribute()
        }

        if isLiteral {
            bits = bits | LiteralFieldAttribute() | HasDefaultFieldAttribute()
        } else if isReadonly {
            bits = bits | InitOnlyFieldAttribute()
        }

        return bits
    }

    // THE READONLY FLAG IS BOUNDS-GUARDED AND THAT GUARD IS THE COMPUTATION. `FieldReadonlyFlags` may
    // be SHORTER than `FieldNames` -- a field past its end is simply not readonly -- and reading it
    // unguarded would throw on a shape the emitter accepts today.
    //
    // EVERY INSTANCE FIELD OF A `readonly struct` IS INITONLY, whether or not the source spelled the
    // word. The analyzer has already refused any SOURCE-declared instance field that did not (NL326),
    // so the only fields this adds the bit to are the ones the compiler synthesized itself -- a primary
    // constructor's captured parameters. C# emits those `initonly` for a readonly struct too, and it has
    // to: the type carries `IsReadOnlyAttribute`, so callers stop making the defensive copies that would
    // otherwise absorb a write through them. This is the ONE door that computes the InitOnly bit, so
    // every downstream rule that asks `get_IsInitOnly()` -- field-init placement, `with`, object
    // initializers, write targets -- follows from it.
    static func FieldIsReadonlyAt(input: ColumnarStructInput, index: int): bool {
        if input.IsReadonlyStruct && index < input.FieldStaticFlags.Length && !input.FieldStaticFlags[index] {
            return true
        }

        if index < input.FieldReadonlyFlags.Length {
            return input.FieldReadonlyFlags[index]
        }
        return false
    }

    // THE LEVEL A FIELD'S WRITTEN WORDS NAME. The visibility column carries the words; the older
    // boolean column is the `private` bit of the same word, and it still answers for the synthesized
    // fields (a primary constructor's captured parameters) that have no written word at all.
    static func FieldAccessibilityLevelAt(input: ColumnarStructInput, index: int): int {
        if index < input.FieldVisibilityFlags.Length && input.FieldVisibilityFlags[index] != 0 {
            return MemberAccessibility.LevelOfDeclaredModifiers(input.FieldVisibilityFlags[index])
        }

        if FieldIsPrivateAt(input, index) {
            return MemberAccessibility.Private
        }

        return MemberAccessibility.Public
    }

    // THE STORAGE RULE, ASKED OF ONE ROW. `MemberStorageRules` owns the rule and the analyzer asks the
    // same function of the declaration, so the member kind a diagnostic names and the row reflection
    // shows cannot disagree. An `init` row answers false: it is a property with its own path.
    static func FieldIsAutoPropertyAt(input: ColumnarStructInput, index: int): bool {
        if input.IsNewtype || index < input.FieldInitOnlyFlags.Length && input.FieldInitOnlyFlags[index] {
            return false
        }

        visibilityFlags := index < input.FieldVisibilityFlags.Length ? input.FieldVisibilityFlags[index] : 0
        if FieldIsPrivateAt(input, index) {
            visibilityFlags = visibilityFlags | 2
        }

        isEvent := index < input.FieldEventFlags.Length && input.FieldEventFlags[index]
        return MemberStorageRules.IsAutoPropertyMember(input.IsReference, input.FieldNames[index], visibilityFlags, input.FieldStaticFlags[index], FieldIsReadonlyAt(input, index), FieldIsLiteralAt(input, index), isEvent, false)
    }

    static func FieldIsPrivateAt(input: ColumnarStructInput, index: int): bool {
        if index < input.FieldPrivateFlags.Length {
            return input.FieldPrivateFlags[index]
        }
        return false
    }

    static func FieldIsThreadStaticAt(input: ColumnarStructInput, index: int): bool {
        if index < input.FieldThreadStaticFlags.Length {
            return input.FieldThreadStaticFlags[index]
        }
        return false
    }

    static func FieldIsLiteralAt(input: ColumnarStructInput, index: int): bool {
        if index < input.FieldConstFlags.Length {
            return input.FieldConstFlags[index]
        }
        return false
    }

    // A NULLABLE FIELD is one whose CANONICAL type text ends in `?`. The emitter records those names
    // on the type definition, so this decides stored state and is planner work.
    static func FieldIsNullableAt(input: ColumnarStructInput, index: int): bool {
        return input.FieldTypeCanonicals[index].EndsWith("?", StringComparison.Ordinal)
    }

    static func BuildFields(program: ColumnarProgramInput): ColumnarFieldRows {
        structs := program.Structs
        count := structs.Count
        names := new string[][](count)
        words := new int[][](count)
        statics := new bool[][](count)
        threadStatics := new bool[][](count)
        nullables := new bool[][](count)
        literals := new bool[][](count)
        autoProperties := new bool[][](count)

        index := 0
        while index < count {
            input := structs[index]
            fieldCount := input.FieldNames.Length
            fieldNames := new string[](fieldCount)
            fieldWords := new int[](fieldCount)
            fieldStatics := new bool[](fieldCount)
            fieldThreadStatics := new bool[](fieldCount)
            fieldNullables := new bool[](fieldCount)
            fieldLiterals := new bool[](fieldCount)
            fieldAutoProperties := new bool[](fieldCount)
            field := 0
            while field < fieldCount {
                fieldNames[field] = input.FieldNames[field]
                isLiteral := FieldIsLiteralAt(input, field)
                isStatic := input.FieldStaticFlags[field] || isLiteral
                fieldStatics[field] = isStatic
                fieldThreadStatics[field] = FieldIsThreadStaticAt(input, field)
                fieldLiterals[field] = isLiteral
                fieldWords[field] = FieldAttributesForLevel(isStatic, FieldIsReadonlyAt(input, field), FieldAccessibilityLevelAt(input, field), isLiteral)
                fieldNullables[field] = FieldIsNullableAt(input, field)
                fieldAutoProperties[field] = FieldIsAutoPropertyAt(input, field)
                field = field + 1
            }
            names[index] = fieldNames
            words[index] = fieldWords
            statics[index] = fieldStatics
            threadStatics[index] = fieldThreadStatics
            nullables[index] = fieldNullables
            literals[index] = fieldLiterals
            autoProperties[index] = fieldAutoProperties
            index = index + 1
        }

        return new ColumnarFieldRows(count, names, words, statics, threadStatics, nullables, literals, autoProperties)
    }

    // THE EMITTER'S OWN WORD ON A TYPE DECLARED TWICE. Every enum, interface, struct/class/record and
    // union becomes one `DefineType` of its exact CLR name — namespace, name and arity suffix — and
    // `PersistedAssemblyBuilder` accepts a second `DefineType` of the same name without complaint:
    // the module carries two TypeDef rows of one identity and every registry keeps whichever was
    // defined last. Measured before this walk existed: two files of `X` each declaring
    // `class Widget` passed the emitter, built, and ran. The analyzer reports the pair as NL339 at
    // the later declaration; this is the refusal for the paths that reach the emitter without it,
    // exactly as `ColumnarFreeFunctionScope.Declare` refuses a second (namespace, name) free function.
    //
    // The four declaration families are one CLR type table, so they share one ledger, in the order
    // the emitter defines them (enums, interfaces, structs, unions); the FIRST repeated identity is
    // the answer, reported by its written name and its namespace.
    static func TryFindDuplicateTypeDeclaration(program: ColumnarProgramInput, out typeName: string, out namespaceName: string): bool {
        seen := new HashSet<string>(StringComparer.Ordinal)
        enums := program.Enums
        index := 0
        while index < enums.Count {
            input := enums[index]
            index = index + 1
            if !seen.Add(program.ExactTypeNameForFile(input.Name, input.SourceFileId)) {
                typeName = input.Name
                namespaceName = program.NamespaceNameForFile(input.SourceFileId)
                return true
            }
        }

        interfaces := program.Interfaces
        index = 0
        while index < interfaces.Count {
            iface := interfaces[index]
            index = index + 1
            if !seen.Add(program.ExactInterfaceTypeName(iface)) {
                typeName = TypeArityNames.WrittenForm(iface.Name, iface.TypeParamNames.Length)
                namespaceName = program.NamespaceNameForFile(iface.SourceFileId)
                return true
            }
        }

        structs := program.Structs
        index = 0
        while index < structs.Count {
            st := structs[index]
            index = index + 1
            if !seen.Add(program.ExactStructTypeName(st)) {
                typeName = TypeArityNames.WrittenForm(st.Name, st.TypeParamNames.Length)
                namespaceName = program.NamespaceNameForFile(st.SourceFileId)
                return true
            }
        }

        unions := program.Unions
        index = 0
        while index < unions.Count {
            un := unions[index]
            index = index + 1
            if !seen.Add(program.ExactUnionTypeName(un)) {
                typeName = TypeArityNames.WrittenForm(un.Name, un.TypeParamNames.Length)
                namespaceName = program.NamespaceNameForFile(un.SourceFileId)
                return true
            }
        }

        typeName = ""
        namespaceName = ""
        return false
    }

    static func BuildTypeDefs(program: ColumnarProgramInput): ColumnarTypeDefRows {
        interfaces := program.Interfaces
        interfaceCount := interfaces.Count
        interfaceNames := new string[](interfaceCount)
        interfaceAttributes := new int[](interfaceCount)
        index := 0
        while index < interfaceCount {
            iface := interfaces[index]
            interfaceNames[index] = program.ExactInterfaceTypeName(iface)
            // The SIMPLE name decides, not the namespace-qualified one: a package's own name is not part
            // of the question "did this package export this".
            interfaceAttributes[index] = InterfaceTypeAttributes(ColumnarStructInput.TopLevelVisibilityFor(iface.Name, 0))
            index = index + 1
        }

        structs := program.Structs
        structCount := structs.Count
        structNames := new string[](structCount)
        structAttributes := new int[](structCount)
        structEnclosing := new string[](structCount)
        index = 0
        while index < structCount {
            input := structs[index]
            // A STRUCT USES ITS OWN RESOLVER. `ExactStructTypeName` and `ExactTypeNameForFile` are
            // different functions and must not be folded.
            structNames[index] = program.ExactStructTypeName(input)
            isNested := input.EnclosingTypeName.Length > 0
            if isNested {
                structEnclosing[index] = program.ExactRelativeTypeNameForFile(input.EnclosingTypeName, input.SourceFileId)
            } else {
                structEnclosing[index] = ""
            }
            structAttributes[index] = StructTypeAttributesFor(input.IsReference, input.IsSealed, input.IsAbstract, isNested, input.NestedVisibilityAttributes, input.TopLevelVisibilityAttributes)
            index = index + 1
        }

        return new ColumnarTypeDefRows(
            interfaceCount,
            interfaceNames,
            interfaceAttributes,
            structCount,
            structNames,
            structAttributes,
            structEnclosing
        )
    }

    static func BuildAssemblyAndEnums(
        program: ColumnarProgramInput,
        assemblyName: string
    ): ColumnarDeclarationPlan {
        if program == null {
            throw new InvalidOperationException("Columnar declaration planning requires a program input.")
        }

        enums := program.Enums
        count := enums.Count
        exactNames := new string[](count)
        isStringBacked := new bool[](count)
        typeAttributes := new int[](count)
        memberNames := new string[][](count)
        memberValues := new int[][](count)
        memberStringValues := new string[][](count)

        index := 0
        while index < count {
            input := enums[index]
            exactNames[index] = program.ExactTypeNameForFile(input.Name, input.SourceFileId)
            isStringBacked[index] = input.IsStringBacked
            enumVisibility := ColumnarStructInput.TopLevelVisibilityFor(input.Name, 0)
            if input.IsStringBacked {
                typeAttributes[index] = StringBackedEnumTypeAttributes(enumVisibility)
            } else {
                typeAttributes[index] = IntBackedEnumTypeAttributes(enumVisibility)
            }

            memberCount := input.MemberNames.Length
            names := new string[](memberCount)
            values := new int[](memberCount)
            stringValues := new string[](memberCount)
            member := 0
            while member < memberCount {
                names[member] = input.MemberNames[member]
                values[member] = input.MemberValues[member]
                stringValues[member] = EnumMemberStringValueAt(input, member)
                member = member + 1
            }
            memberNames[index] = names
            memberValues[index] = values
            memberStringValues[index] = stringValues
            index = index + 1
        }

        customAttributes := BuildCustomAttributes(program)
        properties := BuildProperties(program)
        methods := BuildMethods(program)
        return new ColumnarDeclarationPlan(
            BuildPInvokes(program, methods),
            customAttributes,
            properties,
            methods,
            BuildMethodOverrides(program, methods),
            BuildFields(program),
            BuildTypeDefs(program),
            assemblyName,
            assemblyName,
            count,
            exactNames,
            isStringBacked,
            typeAttributes,
            memberNames,
            memberValues,
            memberStringValues
        )
    }
}
