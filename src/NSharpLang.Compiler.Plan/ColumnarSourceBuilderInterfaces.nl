namespace NSharpLang.Compiler.Columnar

import System
import System.Collections.Generic
import System.Reflection.Emit
import System.Runtime.CompilerServices


// WHAT INTERFACES A TYPE THIS COMPILATION IS WRITING HAS, asked the way `Type.GetInterfaces()` is.
//
// A `TypeBuilder` throws "not supported before the type is created" from `GetInterfaces()`, so every
// relation that asked reflection "does this receiver implement `IEnumerable<T>`?" answered NO for a
// source class — `bag.Count()` on `class Bag: IEnumerable<string>` passed analysis and then declined
// at emit, while the same call through an `IEnumerable<string>` local built. The interface list is
// not unknown: the declaration pass wrote every row itself. Each `AddInterfaceImplementation` goes
// through `Add` here, which records the row against the builder's identity, and `InterfacesOf`
// answers from that record with the same TRANSITIVE closure reflection gives a baked type.
//
// THREADING: a `ConditionalWeakTable` keyed by the builder's identity. Two emissions never share a
// builder, and a builder's rows are written by the one declaration pass that owns it.
static class ColumnarSourceBuilderInterfaces {
    private static readonly declared: ConditionalWeakTable<TypeBuilder, List<Type>> = new ConditionalWeakTable<TypeBuilder, List<Type>>()
    private static readonly interfacesCache: ConditionalWeakTable<Type, Type[]> = new ConditionalWeakTable<Type, Type[]>()
    private static emptyInterfaces: Type[]? = null

    static func EmptyInterfaces(): Type[] {
        if emptyInterfaces == null {
            emptyInterfaces = new Type[](0)
        }
        return emptyInterfaces
    }

    // Write the interface row AND record it. Every interface a source builder implements is added
    // through here, so the record is the builder's complete declared list.
    static func Add(builder: TypeBuilder, interfaceType: Type) {
        builder.AddInterfaceImplementation(interfaceType)
        declared.GetOrCreateValue(builder).Add(interfaceType)
    }

    // Every interface `candidate` implements, directly or through an interface it implements, in the
    // shape `GetInterfaces()` would report once the type is baked. A type the CLR can answer for is
    // asked directly; a builder answers from its record; an instantiation of a builder answers from
    // its definition with this instantiation's arguments substituted.
    static func InterfacesOf(candidate: Type): Type[] {
        if candidate == null {
            return EmptyInterfaces()
        }

        canCache := !(candidate is TypeBuilder) && !(candidate.IsGenericType && !candidate.IsGenericTypeDefinition && candidate.GetGenericTypeDefinition() is TypeBuilder)
        if canCache {
            cached: Type[]? = null
            if interfacesCache.TryGetValue(candidate, out cached) && cached != null {
                return cached
            }

            if !RuntimeTypeShapeFacts.ContainsBuilderBoundType(candidate) {
                reflected := EmptyInterfaces()
                try {
                    got := candidate.GetInterfaces()
                    if got != null {
                        reflected = got
                    }
                } catch {
                    reflected = EmptyInterfaces()
                }
                interfacesCache.AddOrUpdate(candidate, reflected)
                return reflected
            }
        }

        result := new List<Type>()
        AppendInterfaces(candidate, result, 0)
        array := result.Count == 0 ? EmptyInterfaces() : result.ToArray()
        if canCache {
            interfacesCache.AddOrUpdate(candidate, array)
        }
        return array
    }

    static func AppendInterfaces(candidate: Type, result: List<Type>, depth: int) {
        if candidate == null || depth > 64 {
            return
        }

        builder := candidate as TypeBuilder
        if builder != null {
            recorded: List<Type>? = null
            if declared.TryGetValue(builder, out recorded) && recorded != null {
                for interfaceType in recorded {
                    AppendUnique(interfaceType, result, depth)
                }
            } else {
                directReflected := new Type[](0)
                try {
                    directReflected = builder.GetInterfaces()
                } catch {
                    directReflected = new Type[](0)
                }
                if directReflected != null {
                    for interfaceType in directReflected {
                        AppendUnique(interfaceType, result, depth)
                    }
                }
            }
            // A baked type lists what its BASE implements too, so a source class deriving from a
            // source `Bag: IEnumerable<string>` has `IEnumerable<string>` exactly as `Bag` does.
            baseType: Type? = null
            try {
                baseType = builder.BaseType
            } catch {
                baseType = null
            }
            if baseType != null {
                inherited := new List<Type>()
                AppendInterfaces(baseType, inherited, depth + 1)
                for inheritedInterface in inherited {
                    if !ContainsEquivalent(result, inheritedInterface) {
                        result.Add(inheritedInterface)
                    }
                }
            }
            return
        }

        if candidate.IsGenericType && !candidate.IsGenericTypeDefinition && RuntimeTypeShapeFacts.ContainsBuilderBoundType(candidate) {
            definition := candidate.GetGenericTypeDefinition()
            arguments := candidate.GetGenericArguments()
            definitionInterfaces := new List<Type>()
            AppendInterfaces(definition, definitionInterfaces, depth + 1)
            definitionIsBuilder := definition is TypeBuilder
            for definitionInterface in definitionInterfaces {
                substituted := ColumnarRuntimeInstanceMemberResolver.SubstituteClosedTypeArguments(definitionInterface, arguments)
                if definitionIsBuilder {
                    AppendUnique(substituted, result, depth)
                } else if !ContainsEquivalent(result, substituted) {
                    result.Add(substituted)
                }
            }
            return
        }

        reflected := new Type[](0)
        try {
            reflected = candidate.GetInterfaces()
        } catch {
            reflected = new Type[](0)
        }
        if reflected != null {
            for interfaceType in reflected {
                if !ContainsEquivalent(result, interfaceType) {
                    result.Add(interfaceType)
                }
            }
        }
    }

    // An interface and, transitively, the interfaces IT implements — which is what a baked type's
    // `GetInterfaces()` lists.
    static func AppendUnique(interfaceType: Type, result: List<Type>, depth: int) {
        if ContainsEquivalent(result, interfaceType) {
            return
        }
        result.Add(interfaceType)
        AppendInterfaces(interfaceType, result, depth + 1)
    }

    static func ContainsEquivalent(result: List<Type>, interfaceType: Type): bool {
        for existing in result {
            if Object.ReferenceEquals(existing, interfaceType) || ColumnarTypeEquivalenceFacts.TypesEquivalent(existing, interfaceType) {
                return true
            }
        }
        return false
    }
}
