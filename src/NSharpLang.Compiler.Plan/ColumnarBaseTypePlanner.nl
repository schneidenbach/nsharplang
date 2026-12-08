namespace NSharpLang.Compiler.Columnar

import System
import System.Collections.Generic
import System.Reflection
import System.Reflection.Emit


// Base/interface classification is a semantic decision, not an emission mechanic: given a resolved
// base handle for a source type, N# decides whether it is a directly-implemented interface (source
// or runtime), a source base class, or an external runtime base class, applies the CLR-shape
// accessibility rules, and drives the exact TypeBuilder metadata (AddInterfaceImplementation /
// SetParent). The C# assembly owner only resolves the spelling to a live handle and mechanically
// reports the outcome; it never re-derives base-versus-interface identity.
enum ColumnarBaseTypeApplyOutcome {
    Applied,
    Reject,
    Unresolvable
}

class ColumnarBaseTypePlanner {
    def: ColumnarStructDef
    userStructDefs: IReadOnlyList<ColumnarStructDef>
    seenImplementedInterfaces: HashSet<TypeBuilder>

    // One planner instance owns the whole colon-list of one source type. Cross-base state (the single
    // permitted class parent, and the transitively implemented interface builders already emitted)
    // therefore persists across every base name in declaration order.
    constructor(def: ColumnarStructDef, userStructDefs: IReadOnlyList<ColumnarStructDef>) {
        if def == null || userStructDefs == null {
            throw new InvalidOperationException("Base-type planning requires a definition and its sibling source definitions.")
        }
        this.def = def
        this.userStructDefs = userStructDefs
        seenImplementedInterfaces = new HashSet<TypeBuilder>()
    }

    // Classify and apply one already-resolved base handle. Applied mutates the definition and its
    // builder; Reject is a terminal invalid-inheritance shape (the C# owner returns false, matching
    // the historical silent declines); Unresolvable means the handle resolved but is not an
    // admissible base or interface (the C# owner emits emit.declaration.base-type).
    func Apply(selectedBaseType: ColumnarSelectedTypeReference): ColumnarBaseTypeApplyOutcome {
        if selectedBaseType == null || !selectedBaseType.HasRuntimeType {
            return ColumnarBaseTypeApplyOutcome.Unresolvable
        }
        resolvedBaseType := selectedBaseType.RuntimeType
        if resolvedBaseType == null {
            return ColumnarBaseTypeApplyOutcome.Unresolvable
        }

        classificationType := selectedBaseType.ConstructedGenericDefinition ?? resolvedBaseType
        userDef := FindUserDef(classificationType)
        if userDef != null && userDef.IsInterface {
            return ApplyUserInterface(userDef, resolvedBaseType)
        }
        if IsRuntimeInterfaceType(classificationType) {
            def.ExternalInterfaces.Add(resolvedBaseType)
            ColumnarSourceBuilderInterfaces.Add(def.Builder, resolvedBaseType)
            return ColumnarBaseTypeApplyOutcome.Applied
        }
        if userDef != null {
            return ApplyUserBase(userDef, resolvedBaseType)
        }
        return ApplyExternalBase(resolvedBaseType, classificationType)
    }

    func ApplyUserInterface(implementedInterfaceDef: ColumnarStructDef, resolvedBaseType: Type): ColumnarBaseTypeApplyOutcome {
        duplicateInterface := false
        for implementedInterfaceType2 in def.ImplementedInterfaceTypes {
            if SameInterfaceType(implementedInterfaceType2, resolvedBaseType) {
                duplicateInterface = true
            }
        }
        if !duplicateInterface {
            def.ImplementedInterfaces.Add(implementedInterfaceDef)
            def.ImplementedInterfaceTypes.Add(resolvedBaseType)
            ColumnarSourceBuilderInterfaces.Add(def.Builder, resolvedBaseType)
            seenImplementedInterfaces.Add(implementedInterfaceDef.Builder)
        }

        // A source interface can inherit runtime interfaces through one or more source interface
        // declarations. The implementing CLR type must expose those runtime interfaces in its
        // interface metadata as well, or interface constrained calls (including await builders'
        // INotifyCompletion constraint) cannot see the inherited slot on the implementation.
        transitive := new List<ColumnarStructDef>()
        EnumerateInterfaceAndBases(implementedInterfaceDef, transitive)
        for inheritedInterface in transitive {
            for externalInterface in inheritedInterface.ExternalInterfaces {
                AddExternalInterface(externalInterface)
            }
        }

        // A bare (non-constructed) source interface contributes its inherited interfaces to this
        // type's metadata. A closed-generic source interface resolves to a distinct constructed
        // handle, so only the constructed interface itself is added.
        if Object.ReferenceEquals(resolvedBaseType, implementedInterfaceDef.Builder) {
            for implemented in transitive {
                if !Object.ReferenceEquals(implemented, implementedInterfaceDef) && seenImplementedInterfaces.Add(implemented.Builder) {
                    ColumnarSourceBuilderInterfaces.Add(def.Builder, implemented.Builder)
                }
            }
        }
        return ColumnarBaseTypeApplyOutcome.Applied
    }

    func AddExternalInterface(interfaceType: Type) {
        for existingInterface in def.ExternalInterfaces {
            if SameInterfaceType(existingInterface, interfaceType) {
                return
            }
        }
        def.ExternalInterfaces.Add(interfaceType)
        ColumnarSourceBuilderInterfaces.Add(def.Builder, interfaceType)
    }

    func ApplyUserBase(baseDef: ColumnarStructDef, resolvedBaseType: Type): ColumnarBaseTypeApplyOutcome {
        if !def.IsReference {
            return ColumnarBaseTypeApplyOutcome.Reject
        }
        if !baseDef.IsReference || Object.ReferenceEquals(baseDef, def) {
            return ColumnarBaseTypeApplyOutcome.Reject
        }
        // Record classes follow C#'s record inheritance boundary: records derive only from records,
        // while ordinary classes derive only from ordinary classes. The reference checks above
        // exclude record structs and structs from either side.
        if def.IsRecord != baseDef.IsRecord {
            return ColumnarBaseTypeApplyOutcome.Reject
        }
        if def.BaseDef != null {
            return ColumnarBaseTypeApplyOutcome.Reject
        }
        def.RecordBase(baseDef, resolvedBaseType)
        def.Builder.SetParent(resolvedBaseType)
        return ColumnarBaseTypeApplyOutcome.Applied
    }

    // An external runtime class (for example ControllerBase) is a legitimate parent for a source
    // class. A reference record may instead extend a referenced N# record, identified by the public
    // self-returning `<Clone>$` contract emitted by N#. Value types and record/class mismatches reject;
    // anything that is not an inheritable, verifiable external class is unresolvable. Constructor
    // chaining is validated later, when the constructor planner knows whether this source type needs
    // an implicit base call.
    func ApplyExternalBase(resolvedBaseType: Type, classificationType: Type): ColumnarBaseTypeApplyOutcome {
        if !IsInheritableExternalClass(classificationType) {
            return ColumnarBaseTypeApplyOutcome.Unresolvable
        }
        if !def.IsReference {
            return ColumnarBaseTypeApplyOutcome.Reject
        }
        if def.IsRecord != IsExternalRecordClass(classificationType) {
            return ColumnarBaseTypeApplyOutcome.Reject
        }
        if def.BaseDef != null || def.ExactBaseType != null {
            return ColumnarBaseTypeApplyOutcome.Reject
        }
        def.RecordBase(null, resolvedBaseType)
        def.Builder.SetParent(resolvedBaseType)
        return ColumnarBaseTypeApplyOutcome.Applied
    }

    func FindUserDef(resolvedType: Type): ColumnarStructDef? {
        if resolvedType is TypeBuilder {
            return FindDefByBuilder(resolvedType)
        }
        isGeneric := false
        try {
            isGeneric = resolvedType.IsGenericType
        } catch {
            isGeneric = false
        }
        if isGeneric {
            try {
                definition := resolvedType.GetGenericTypeDefinition()
                if definition is TypeBuilder {
                    return FindDefByBuilder(definition)
                }
            } catch {
                return null
            }
        }
        // A builder-backed instantiation may expose only a narrow reflection surface.

        return null
    }

    // The builder handle is compared by reference — the emitted source definitions carry their own
    // live TypeBuilder, and the resolver returns that exact handle for a source spelling.
    func FindDefByBuilder(builderType: Type): ColumnarStructDef? {
        for candidate in userStructDefs {
            if Object.ReferenceEquals(candidate.Builder, builderType) {
                return candidate
            }
        }
        return null
    }

    // The swallow is NARROW on purpose: an un-finalized builder answers `IsInterface` by throwing
    // NotSupportedException/NotImplementedException, and those two mean "not classifiable yet". A bare
    // catch also swallowed TypeLoadException and every other failure, turning "this type could not be
    // read" into the confident answer "not an interface".
    static func IsRuntimeInterfaceType(valueType: Type): bool {
        try {
            return valueType.IsInterface
        } catch ex: NotSupportedException {
            return false
        } catch ex: NotImplementedException {
            return false
        }
    }

    static func EnumerateInterfaceAndBases(interfaceDef: ColumnarStructDef, output: List<ColumnarStructDef>) {
        output.Add(interfaceDef)
        for interfaceBase2 in interfaceDef.InterfaceBases {
            EnumerateInterfaceAndBases(interfaceBase2, output)
        }
    }

    // Interface dedup for the colon-list only: source interface builders and non-constructed runtime
    // interfaces are reference-identical when they name the same interface, and closed constructed
    // interfaces match structurally. Byref/array/enum shapes never appear as an implemented interface.
    static func SameInterfaceType(a: Type, b: Type): bool {
        if a == b {
            return true
        }
        // Distinct source-interface builders are distinct interfaces; a shared builder (including the
        // open definition of a constructed interface) is already reference-identical above.
        if a is TypeBuilder || b is TypeBuilder {
            return false
        }
        if !a.IsGenericType || !b.IsGenericType || a.IsGenericTypeDefinition || b.IsGenericTypeDefinition {
            return false
        }
        if !SameInterfaceType(a.GetGenericTypeDefinition(), b.GetGenericTypeDefinition()) {
            return false
        }
        aArgs := a.GetGenericArguments()
        bArgs := b.GetGenericArguments()
        if aArgs.Length != bArgs.Length {
            return false
        }
        argIndex := 0
        while argIndex < aArgs.Length {
            if !SameInterfaceType(aArgs[argIndex], bArgs[argIndex]) {
                return false
            }
            argIndex = argIndex + 1
        }
        return true
    }

    // A verifiable external base class must be a visible, non-sealed ordinary class that a source
    // subclass can extend; the synthesized default constructor then chains to the base's accessible
    // (public or protected) parameterless constructor. The CLR's special base types
    // (ValueType/Enum/Delegate/Array) are excluded — a source class inheriting them directly is
    // never valid IL.
    static func IsInheritableExternalClass(valueType: Type): bool {
        if valueType is TypeBuilder || valueType.IsGenericParameter {
            return false
        }
        classShape := false
        try {
            classShape = valueType.IsClass && !valueType.IsInterface && !valueType.IsValueType && !valueType.IsSealed && !valueType.IsPointer && !valueType.IsByRef && !valueType.IsArray && valueType.IsVisible
        } catch {
            return false
        }
        if !classShape {
            return false
        }
        fullName := valueType.FullName
        if fullName == "System.ValueType" || fullName == "System.Enum" || fullName == "System.Delegate" || fullName == "System.MulticastDelegate" || fullName == "System.Array" {
            return false
        }
        return true
    }

    // N# records publish this public instance method as their reference-copy contract. C# records use
    // a protected clone method and are intentionally not classified by this interop boundary; their
    // metadata contract is not yet supported by N# record `with`.
    static func IsExternalRecordClass(valueType: Type): bool {
        if valueType is TypeBuilder || valueType.IsGenericParameter {
            return false
        }
        clone := valueType.GetMethod("<Clone>$", BindingFlags.Public | BindingFlags.Instance, null, Type.EmptyTypes, null)
        if clone == null || !clone.IsPublic || clone.IsStatic || clone.IsAbstract {
            return false
        }
        if valueType.IsGenericTypeDefinition {
            cloneReturnType := clone.ReturnType
            return cloneReturnType.IsGenericType && cloneReturnType.GetGenericTypeDefinition() == valueType
        }
        return ColumnarTypeEquivalenceFacts.TypesEquivalent(clone.ReturnType, valueType)
    }
}
