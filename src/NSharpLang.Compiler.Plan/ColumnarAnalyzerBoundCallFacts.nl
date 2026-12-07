namespace NSharpLang.Compiler.Columnar

import System
import System.Reflection
import System.Text
import NSharpLang.Compiler


// THE METHOD THE ANALYZER BOUND A CALL TO, READ BACK BY THE EMITTER.
//
// The analyzer chooses every member call's overload (C# §12.6.4) and records its choice in the file's
// `SemanticModel` (`AnalyzerInvocationBinding`, keyed by the position of the call's `(`). The emitter
// used to choose again, from its own reflection of the same members, with whatever argument types its
// own preflight could answer — and where that second choice ran out (a lambda whose body the preflight
// could not type, an argument shape the preflight did not know, two overloads it could not order) the
// call declined as "not modeled" although the analyzer had already bound it. The same call therefore
// emitted in one place and declined in another, depending only on what surrounded it.
//
// THE TWO SIDES DO NOT SHARE TYPE OBJECTS. The analyzer reads references through a
// `MetadataLoadContext`; the emitter binds the runtime's own types. A method is therefore identified
// across them by its DECLARATION: the declaring type definition's full name, the member name, its
// generic arity and the open parameter list, with generic parameters written by position. That is the
// identity metadata itself uses for a member reference, and it does not change between a reference
// assembly and the implementation the emitter loads.
class ColumnarAnalyzerBoundCallFacts {

    // The reflected method the analyzer bound the call at `callIdx` to, or null. `source` must be the
    // text of the file the semantic model was built from: node offsets are positions in it.
    //
    // `isExtension` says the analyzer bound a reduced EXTENSION call: the written receiver is the
    // method's first argument.
    static func TryGetBoundReflectedMethod(model: SemanticModel?, nodes: ColumnarNodeTable, source: string, callIdx: int, memberName: string, out method: MethodInfo?, out isExtension: bool): bool {
        method = null
        isExtension = false
        if model == null || nodes == null || source == null || callIdx < 0 || nodes.ChildCount(callIdx) < 1 {
            return false
        }

        openParen := CallOpenParenOffset(nodes, source, callIdx)
        if openParen < 0 {
            return false
        }

        line := ColumnarDeclineReasonFacts.LineFromOffset(source, openParen)
        column := ColumnarDeclineReasonFacts.ColumnFromOffset(source, openParen)
        let binding: AnalyzerInvocationBinding? = null
        if !model.TryGetInvocationBindingAt(line, column, out binding) || binding == null {
            return false
        }

        reflected := binding.ReflectedMethod
        if reflected == null || reflected.Name != memberName {
            return false
        }

        if binding.IsExtension {
            if !IsPositional(binding.ParameterIndexByArgument, 0) && !IsPositional(binding.ParameterIndexByArgument, 1) {
                return false
            }
        } else if !IsPositional(binding.ParameterIndexByArgument, 0) {
            return false
        }

        method = reflected
        isExtension = binding.IsExtension
        return true
    }

    // WHERE THE ANALYZER KEYS A CALL: the `(` that opens its argument list (the parser stamps a
    // `CallExpression` with that token's position). It is found by walking BACK from the first written
    // argument — or from the closing `)` of an empty list — over whitespace, which is the one spelling
    // that cannot be confused with a `(` inside the callee or its type arguments.
    static func CallOpenParenOffset(nodes: ColumnarNodeTable, source: string, callIdx: int): int {
        argumentCount := nodes.ChildCount(callIdx) - 1
        position := -1
        if argumentCount > 0 {
            position = nodes.SpanStart(nodes.Child(callIdx, 1)) - 1
        } else {
            closing := nodes.SpanStart(callIdx) + nodes.SpanLength(callIdx) - 1
            if closing < 0 || closing >= source.Length || source[closing] != ')' {
                return -1
            }

            position = closing - 1
        }

        while position >= 0 && position < source.Length && Char.IsWhiteSpace(source[position]) {
            position = position - 1
        }

        if position < 0 || position >= source.Length || source[position] != '(' {
            return -1
        }

        return position
    }

    // Arguments written in parameter order: argument `i` fills parameter `i`, except that a `params`
    // tail packs every argument from its slot on into that ONE parameter (`Parallel.Invoke(a, b)` maps
    // both arguments to parameter 0). A named or reordered argument list is placed by the analyzer's
    // map, which the ordinary emission door does not read; such a call keeps its existing route.
    // `offset` is the parameter the first written argument fills: one for a reduced extension call,
    // whose receiver fills the first.
    static func IsPositional(parameterIndexByArgument: int[]?, offset: int): bool {
        if parameterIndexByArgument == null {
            return true
        }

        tailSlot := -1
        index := 0
        while index < parameterIndexByArgument.Length {
            placed := parameterIndexByArgument[index]
            if placed >= 0 && placed != index + offset {
                if tailSlot < 0 && placed < index + offset && index > 0 && parameterIndexByArgument[index - 1] == placed {
                    tailSlot = placed
                } else if placed != tailSlot {
                    return false
                }
            } else if placed >= 0 && tailSlot >= 0 {
                return false
            }

            index = index + 1
        }

        return true
    }

    // THE DECLARATION A METHOD HANDLE NAMES, as text that is equal for the same declaration read from
    // any load context: `Declaring.Type.FullName::Name`arity(param, param)`. A constructed generic
    // method or a member of a constructed generic type is first taken back to its definition, so
    // `Task.Run<int>` and `Task.Run<TResult>`, or `List<string>.Add` and `List<T>.Add`, are one key.
    // Null when the handle cannot be read (a member of a builder-bound instantiation answers no
    // metadata queries).
    static func DeclarationKey(method: MethodInfo?): string? {
        if method == null {
            return null
        }

        try {
            definition := method
            if definition.IsGenericMethod && !definition.IsGenericMethodDefinition {
                definition = definition.GetGenericMethodDefinition()
            }

            declaringType := definition.DeclaringType
            if declaringType == null {
                return null
            }

            if declaringType.IsGenericType && !declaringType.IsGenericTypeDefinition {
                openDeclaringType := declaringType.GetGenericTypeDefinition()
                let openDefinition: MethodInfo? = null
                for candidate in openDeclaringType.GetMethods(BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Instance | BindingFlags.Static | BindingFlags.DeclaredOnly) {
                    if candidate.MetadataToken == definition.MetadataToken {
                        openDefinition = candidate
                    }
                }

                if openDefinition == null {
                    return null
                }

                definition = openDefinition
                declaringType = openDeclaringType
            }

            builder := new StringBuilder()
            builder.Append(TypeKey(declaringType))
            builder.Append("::")
            builder.Append(definition.Name)
            builder.Append("`")
            builder.Append(definition.IsGenericMethodDefinition ? definition.GetGenericArguments().Length : 0)
            builder.Append("(")
            parameters := definition.GetParameters()
            index := 0
            while index < parameters.Length {
                if index > 0 {
                    builder.Append(",")
                }

                builder.Append(TypeKey(parameters[index].ParameterType))
                index = index + 1
            }

            builder.Append(")")
            return builder.ToString()
        } catch ex: NotSupportedException {
            return null
        } catch ex: NotImplementedException {
            return null
        } catch ex: InvalidOperationException {
            return null
        } catch ex: ArgumentException {
            return null
        } catch ex: TypeLoadException {
            return null
        }
    }

    // A type's spelling in a declaration key. A generic parameter is its POSITION (`!0` on a type,
    // `!!0` on a method), because parameter names are not part of a signature.
    static func TypeKey(shape: Type): string {
        if shape.IsByRef {
            return TypeKey(RequiredElement(shape)) + "&"
        }

        if shape.IsPointer {
            return TypeKey(RequiredElement(shape)) + "*"
        }

        if shape.IsArray {
            rank := shape.GetArrayRank()
            if rank == 1 {
                return TypeKey(RequiredElement(shape)) + "[]"
            }

            return TypeKey(RequiredElement(shape)) + "[" + new string(',', rank - 1) + "]"
        }

        if shape.IsGenericParameter {
            if shape.IsGenericMethodParameter {
                return "!!" + shape.GenericParameterPosition.ToString()
            }

            return "!" + shape.GenericParameterPosition.ToString()
        }

        if shape.IsGenericType && !shape.IsGenericTypeDefinition {
            builder := new StringBuilder()
            builder.Append(TypeKey(shape.GetGenericTypeDefinition()))
            builder.Append("<")
            arguments := shape.GetGenericArguments()
            index := 0
            while index < arguments.Length {
                if index > 0 {
                    builder.Append(",")
                }

                builder.Append(TypeKey(arguments[index]))
                index = index + 1
            }

            builder.Append(">")
            return builder.ToString()
        }

        return shape.FullName ?? shape.Name
    }

    private static func RequiredElement(shape: Type): Type {
        element := shape.GetElementType()
        if element == null {
            throw new InvalidOperationException("An array, pointer or by-ref type has no element type.")
        }

        return element
    }
}
