namespace NSharpLang.Compiler.Columnar

import System
import System.Collections.Generic
import System.Reflection
import System.Reflection.Emit


// THE BACKEND HALF OF AN EXPLICIT INTERFACE IMPLEMENTATION: WHICH INTERFACE THE QUALIFIER NAMES, AND
// WHICH SLOT THE MEMBER FILLS.
//
// `ExplicitInterfaceMemberFacts` owns the SPELLING — where the qualifier ends and what the CLR name
// is. This owns the two questions the backend has to answer about a real program: the written
// qualifier has to resolve to an interface THIS TYPE IMPLEMENTS, and the member has to be a SLOT of
// that interface. Neither may be guessed: a MethodImpl row naming a method the type does not
// implement emits a type the CLR refuses at LOAD, which is a runtime failure for a source mistake.
//
// **THE QUALIFIER IS RESOLVED AS A TYPE, not matched as a string**, and that is what makes a closed
// generic interface work. `IEnumerable<string>` goes through the same
// `ColumnarCanonicalTypeResolver` every annotation in the language goes through, so the type
// arguments are resolved by the compilation's own rules — including arguments that are SOURCE types —
// and the answer is compared to the implements closure by TYPE IDENTITY rather than by spelling. A
// qualifier that resolves to something this type does not implement is refused with the interface
// named, and so is one that resolves to a class.
//
// **ONLY THE NAMED INTERFACE'S SLOTS ARE OFFERED.** An explicit implementation is a statement about
// ONE interface; feeding the whole implements list to the target resolver would let
// `func IFoo.Ping()` fill `IBar`'s `Ping` slot as well, which is a different program from the one
// that was written.
class ColumnarExplicitInterfaceImplementation {

    // The interface the written qualifier names, resolved and checked against everything this type
    // implements — its external interfaces and their inherited closure, its source interfaces and
    // their bases, and its closed constructions over source interfaces.
    static func TryResolveNamedInterface(
        qualifier: string,
        owner: ColumnarStructDef,
        typeResolution: ColumnarSemanticTypeResolution,
        out namedInterface: Type
    ): bool {
        namedInterface = null
        candidate: Type? = null
        if !ColumnarCanonicalTypeResolver.TryResolveMemberType(qualifier, owner, typeResolution.Enums, typeResolution.Structs, typeResolution.Unions, out candidate) {
            return false
        }

        if candidate == null || !candidate.IsInterface {
            return false
        }

        if !ImplementsInterface(owner, candidate) {
            return false
        }

        namedInterface = candidate
        return true
    }

    static func ImplementsInterface(owner: ColumnarStructDef, candidate: Type): bool {
        for externalInterface in owner.ExternalInterfaces {
            for reachable in ColumnarExternalInterfaceMethodResolver.InterfaceRequirementClosure(externalInterface) {
                if ColumnarTypeEquivalenceFacts.TypesEquivalent(reachable, candidate) {
                    return true
                }
            }
        }

        for implementedInterfaceType in owner.ImplementedInterfaceTypes {
            if ColumnarTypeEquivalenceFacts.TypesEquivalent(implementedInterfaceType, candidate) {
                return true
            }
        }

        for implementedInterface in owner.ImplementedInterfaces {
            if SourceInterfaceReaches(implementedInterface, candidate, 0) {
                return true
            }
        }

        return false
    }

    // A source interface and everything it inherits. The depth bound is the same defence every
    // inheritance walk in this backend carries: a malformed closure must answer rather than recur.
    static func SourceInterfaceReaches(sourceInterface: ColumnarStructDef, candidate: Type, depth: int): bool {
        if depth > 16 {
            return false
        }

        sourceInterfaceBuilder: Type = sourceInterface.Builder
        if ColumnarTypeEquivalenceFacts.TypesEquivalent(sourceInterfaceBuilder, candidate) {
            return true
        }

        for inherited in sourceInterface.InterfaceBases {
            if SourceInterfaceReaches(inherited, candidate, depth + 1) {
                return true
            }
        }

        for externalInherited in sourceInterface.ExternalInterfaces {
            for reachable in ColumnarExternalInterfaceMethodResolver.InterfaceRequirementClosure(externalInherited) {
                if ColumnarTypeEquivalenceFacts.TypesEquivalent(reachable, candidate) {
                    return true
                }
            }
        }

        return false
    }

    // The MethodImpl targets for one explicit member, taken from the NAMED interface alone. The
    // member's SIMPLE name is what the slot is declared under — the qualification is the language's,
    // not the interface's.
    static func AddNamedInterfaceTargets(
        declaration: ColumnarMethodOverrideDeclaration,
        owner: ColumnarStructDef,
        namedInterface: Type,
        simpleName: string,
        returnType: Type,
        parameterTypes: Type[],
        table: ColumnarStructuralTypeReferenceTable
    ) {
        sourceInterfaceDefinition: ColumnarStructDef? = null
        if TryFindSourceInterface(owner, namedInterface, out sourceInterfaceDefinition) && sourceInterfaceDefinition != null {
            namedInterfaceForArity := namedInterface
            if namedInterfaceForArity.IsGenericType && !namedInterfaceForArity.IsGenericTypeDefinition {
                declaration.TryAddClosedSourceInterfaceTarget(
                    namedInterface,
                    sourceInterfaceDefinition,
                    simpleName,
                    returnType,
                    parameterTypes,
                    table
                )
                RecordExplicitTargets(owner, declaration)
                return
            }

            declaration.TryAddSourceInterfaceTarget(
                sourceInterfaceDefinition,
                simpleName,
                returnType,
                parameterTypes,
                table
            )
            RecordExplicitTargets(owner, declaration)
            return
        }

        namedOnly := new List<Type>()
        namedOnly.Add(namedInterface)
        ColumnarExternalInterfaceMethodResolver.AddMatchingTargets(
            declaration,
            namedOnly,
            simpleName,
            returnType,
            parameterTypes,
            table
        )
        RecordExplicitTargets(owner, declaration)
    }

    static func RecordExplicitTargets(owner: ColumnarStructDef, declaration: ColumnarMethodOverrideDeclaration) {
        for index := 0; index < declaration.SourceTargetCount; index++ {
            owner.ExplicitInterfaceTargetMethods.Add(declaration.SourceTargetAt(index))
        }
        for index := 0; index < declaration.ExternalTargetCount; index++ {
            owner.ExplicitInterfaceTargetMethods.Add(declaration.ExternalTargetAt(index))
        }
    }

    // THE INTERFACE'S ACCESSOR SLOT FOR AN EXPLICITLY IMPLEMENTED VALUE MEMBER.
    //
    // A value member is a PROPERTY in metadata and its slot is the accessor, so an explicit
    // implementation of one needs a MethodImpl row per accessor — the accessor's CLR name is
    // `Interface.get_Member`, which does not match the slot's `get_Member`, so nothing binds it by
    // name the way an implicit accessor is bound.
    //
    // A SOURCE interface keeps its value members in `Properties` and not in `Methods` (that is where
    // the value-member slice put them), so the accessor comes from there rather than from a method
    // lookup; a closed construction over one needs the handle rebound with `TypeBuilder.GetMethod`,
    // for the same reason every other closed source target does.
    static func TryResolveValueSlotAccessor(
        owner: ColumnarStructDef,
        namedInterface: Type,
        simpleName: string,
        wantSetter: bool,
        out slot: MethodInfo
    ): bool {
        slot = null
        sourceInterfaceDefinition: ColumnarStructDef? = null
        if TryFindSourceInterface(owner, namedInterface, out sourceInterfaceDefinition) && sourceInterfaceDefinition != null {
            accessors: ColumnarPropertyDef? = null
            if !sourceInterfaceDefinition.Properties.TryGetValue(simpleName, out accessors) || accessors == null {
                return false
            }

            candidate: MethodBuilder? = accessors.Getter
            if wantSetter {
                candidate = accessors.Setter
            }

            if candidate == null {
                return false
            }

            namedInterfaceForGenericCheck := namedInterface
            if namedInterfaceForGenericCheck.IsGenericType && !namedInterfaceForGenericCheck.IsGenericTypeDefinition {
                rebound := TypeBuilder.GetMethod(namedInterface, candidate)
                if rebound == null {
                    return false
                }

                reboundObject: object? = rebound
                slot = (MethodInfo)reboundObject
                return true
            }

            candidateObject: object? = candidate
            slot = (MethodInfo)candidateObject
            return true
        }

        accessorName := "get_" + simpleName
        if wantSetter {
            accessorName = "set_" + simpleName
        }

        reflected := namedInterface.GetMethod(accessorName, BindingFlags.Instance | BindingFlags.Public | BindingFlags.NonPublic)
        if reflected == null {
            return false
        }

        slot = reflected
        return true
    }

    // The SOURCE definition behind a named interface, when the compilation is writing it. A closed
    // construction over a source interface resolves through the same resolver the emitter uses for the
    // implements list, so an open definition and a closed instantiation both find their definition.
    //
    // AN INHERITED SOURCE INTERFACE IS STILL A SOURCE INTERFACE. `class Probe: IDerived` with
    // `interface IDerived: IBase` implements `IBase` without listing it, so `func IBase.Ping()` names
    // an interface that is only reachable through `IDerived`'s bases. Its slots live in `IBase`'s own
    // declaration table; treating it as an external interface would ask the unbaked `TypeBuilder` for
    // its reflected members, which Reflection.Emit refuses before the type is created.
    static func TryFindSourceInterface(owner: ColumnarStructDef, namedInterface: Type, out sourceInterface: ColumnarStructDef): bool {
        sourceInterface = null
        visited := new HashSet<ColumnarStructDef>()
        pending := new List<ColumnarStructDef>()
        for implementedInterface in owner.ImplementedInterfaces {
            pending.Add(implementedInterface)
        }
        index := 0
        while index < pending.Count {
            candidate := pending[index]
            index += 1
            if !visited.Add(candidate) {
                continue
            }
            candidateBuilder: Type = candidate.Builder
            if ColumnarTypeEquivalenceFacts.TypesEquivalent(candidateBuilder, namedInterface) {
                sourceInterface = candidate
                return true
            }
            for inherited in candidate.InterfaceBases {
                pending.Add(inherited)
            }
        }

        namedInterfaceForGenericCheck := namedInterface
        if !namedInterfaceForGenericCheck.IsGenericType || namedInterfaceForGenericCheck.IsGenericTypeDefinition {
            return false
        }

        for implementedInterfaceType in owner.ImplementedInterfaceTypes {
            if !ColumnarTypeEquivalenceFacts.TypesEquivalent(implementedInterfaceType, namedInterface) {
                continue
            }

            resolvedDefinition: ColumnarStructDef? = null
            if ColumnarSourceDefinitionResolver.TryResolveInterface(implementedInterfaceType, StructDefinitionValues(owner), out resolvedDefinition) && resolvedDefinition != null {
                sourceInterface = resolvedDefinition
                return true
            }
        }

        return false
    }

    // The definitions a closed source interface is resolved against. The owner's own implements list
    // is the reachable set here: a closed construction over a source interface can only be one the
    // declaration wrote, and its definition is the one the declaration resolved.
    static func StructDefinitionValues(owner: ColumnarStructDef): List<ColumnarStructDef> {
        values := new List<ColumnarStructDef>()
        for implementedInterface in owner.ImplementedInterfaces {
            values.Add(implementedInterface)
        }
        return values
    }
}

// THE SLOTS A TYPE FILLED EXPLICITLY, AND THE IMPLICIT ROWS THAT WAIT FOR THEM.
//
// C# lets `string IA.Go()` sit beside a public `string Go()` of the same signature: the explicit
// member is what `IA` dispatches to and the ordinary one is just a method of the class. Both
// declarations match `IA.Go`, so writing a MethodImpl row for each names the slot twice, which
// Reflection.Emit refuses ("overriding a method that has been overridden") and the CLR would refuse
// at load. Declaration order cannot decide it either way, so one type's IMPLICIT rows are held back
// until every member of that type is declared; the explicit rows are written at once and claim their
// slots, and each held implicit row is then written only for a slot nobody claimed.
//
// A slot is identified by its handle when the handle is shared (a source interface's
// `MethodBuilder`, a reflected runtime method) and otherwise by declaring interface, name and the
// signature of the member that matched it: `TypeBuilder.GetMethod` hands out a fresh handle for a
// closed source interface's member on every call, so reference identity alone would miss it.
class ColumnarExplicitInterfaceSlotClaims {
    readonly slots: List<MethodInfo>
    readonly slotParameterTypes: List<object>
    readonly deferredCompletions: List<ColumnarMethodOverrideCompletion>
    readonly deferredBodies: List<MethodBuilder>
    readonly deferredParameterTypes: List<object>
    readonly deferredTables: List<ColumnarStructuralTypeReferenceTable>

    constructor() {
        slots = new List<MethodInfo>()
        slotParameterTypes = new List<object>()
        deferredCompletions = new List<ColumnarMethodOverrideCompletion>()
        deferredBodies = new List<MethodBuilder>()
        deferredParameterTypes = new List<object>()
        deferredTables = new List<ColumnarStructuralTypeReferenceTable>()
    }

    func Claim(slot: MethodInfo, parameterTypes: Type[]) {
        if slot == null || parameterTypes == null {
            throw new InvalidOperationException("An explicit interface slot claim requires its slot and signature.")
        }
        slots.Add(slot)
        slotParameterTypes.Add(parameterTypes)
    }

    func IsClaimed(slot: MethodInfo, parameterTypes: Type[]): bool {
        index := 0
        while index < slots.Count {
            claimed := slots[index]
            if Object.ReferenceEquals(claimed, slot) {
                return true
            }
            claimedParameterTypes := slotParameterTypes[index] as Type[]
            if claimedParameterTypes != null && claimed.Name == slot.Name && SameDeclaringType(claimed, slot) && SameParameterTypes(claimedParameterTypes, parameterTypes) {
                return true
            }
            index += 1
        }
        return false
    }

    func Defer(completion: ColumnarMethodOverrideCompletion, body: MethodBuilder, parameterTypes: Type[], table: ColumnarStructuralTypeReferenceTable) {
        if completion == null || body == null || parameterTypes == null || table == null {
            throw new InvalidOperationException("A deferred implicit interface row requires its completion, body, signature and table.")
        }
        deferredCompletions.Add(completion)
        deferredBodies.Add(body)
        deferredParameterTypes.Add(parameterTypes)
        deferredTables.Add(table)
    }

    func ApplyDeferred(owner: TypeBuilder) {
        index := 0
        while index < deferredCompletions.Count {
            parameterTypes := deferredParameterTypes[index] as Type[]
            if parameterTypes == null {
                throw new InvalidOperationException("Deferred implicit interface row storage is invalid.")
            }
            deferredCompletions[index].ApplyUnclaimed(owner, deferredBodies[index], deferredTables[index], this, parameterTypes)
            index += 1
        }
        deferredCompletions.Clear()
        deferredBodies.Clear()
        deferredParameterTypes.Clear()
        deferredTables.Clear()
    }

    static func SameDeclaringType(left: MethodInfo, right: MethodInfo): bool {
        leftOwner := left.DeclaringType
        rightOwner := right.DeclaringType
        if leftOwner == null || rightOwner == null {
            return false
        }
        return ColumnarTypeEquivalenceFacts.TypesEquivalent(leftOwner, rightOwner)
    }

    static func SameParameterTypes(left: Type[], right: Type[]): bool {
        if left.Length != right.Length {
            return false
        }
        index := 0
        while index < left.Length {
            if !ColumnarTypeEquivalenceFacts.TypesEquivalent(left[index], right[index]) {
                return false
            }
            index += 1
        }
        return true
    }
}
