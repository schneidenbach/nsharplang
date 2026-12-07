namespace NSharpLang.Compiler

import System
import System.Collections.Generic
import NSharpLang.Compiler.Ast


// An executable's entry point takes no arguments or a single string array and returns
// nothing or an int exit code. An async entry point is awaited by a synchronous CLR wrapper.
class AnalyzerEntryPointRules {
    diagnosticsValue: AnalyzerDiagnosticSink
    spansValue: AnalyzerDiagnosticSpans
    typeResolverValue: AnalyzerTypeResolver
    declarationContextValue: AnalyzerDeclarationContext

    constructor(diagnostics: AnalyzerDiagnosticSink, spans: AnalyzerDiagnosticSpans, typeResolver: AnalyzerTypeResolver, declarationContext: AnalyzerDeclarationContext) {
        diagnosticsValue = diagnostics
        spansValue = spans
        typeResolverValue = typeResolver
        declarationContextValue = declarationContext
    }

    func Validate(declarations: List<Declaration>) {
        if !declarationContextValue.ProducesExecutable {
            return
        }

        for declaration in declarations {
            function := declaration as FunctionDeclaration
            if function != null && function.Name == "main" {
                ValidateSignature(function)
                return
            }
        }

        // The emitter selects Main only if no file declares main.
        for declaration in declarations {
            function := declaration as FunctionDeclaration
            if function != null && function.Name == "Main" {
                if !declarationContextValue.HasTopLevelLowercaseMain() {
                    ValidateSignature(function)
                }
                return
            }
        }
    }

    func ValidateSignature(function: FunctionDeclaration) {
        // The parser can synthesize a parameter or type while recovering. Its syntax diagnostic
        // owns that signature until the source is well formed.
        if function.SignatureRecovered {
            return
        }

        typeParameters := function.TypeParameters
        if typeParameters != null && typeParameters.Count > 0 {
            Report(function, "'" + function.Name + "' is the program's entry point, so it cannot be generic", "Remove the type parameters from 'main'. Move the generic work into a helper function that 'main' calls with concrete types.")
            return
        }

        parameters := function.Parameters
        if parameters.Count > 1 {
            Report(function, "'" + function.Name + "' is the program's entry point, so it takes no parameters or a single 'string[]' — this one declares " + parameters.Count.ToString(), EntryPointSuggestion())
            return
        }

        if parameters.Count == 1 {
            parameter := parameters[0]
            parameterType := QuietlyResolve(parameter.Type)
            if parameter.Modifier == ParameterModifier.Ref || parameter.Modifier == ParameterModifier.Out || parameter.Modifier == ParameterModifier.In || (parameterType != null && !IsStringArray(parameterType)) {
                Report(function, "'" + function.Name + "' is the program's entry point, so its only parameter must be the command-line arguments, 'args: string[]'", EntryPointSuggestion())
                return
            }
        }

        returnType := function.ReturnType
        if returnType == null {
            return
        }

        if (Convert.ToInt32(function.Modifiers) & Convert.ToInt32(Modifiers.Async)) != 0 {
            ValidateAsyncResult(function, returnType)
            return
        }

        resolvedReturn := QuietlyResolve(returnType)
        if resolvedReturn != null && !IsSynchronousResult(resolvedReturn) {
            Report(function, "'" + function.Name + "' is the program's entry point, so it returns nothing or an 'int' exit code — not '" + TypeMismatchDisplay.Display(resolvedReturn) + "'", "Write 'func main()' or 'func main(): int'. Print the value, or turn it into an exit code, inside 'main'.")
        }
    }

    func IsSynchronousResult(candidate: TypeInfo): bool {
        resolved := declarationContextValue.ResolveDeclaredAlias(candidate)
        return BuiltInTypes.Is(resolved, BuiltInTypes.Void) || BuiltInTypes.Is(resolved, BuiltInTypes.Int)
    }

    // AN ASYNC MAIN'S AWAITED RESULT IS THE EXIT CODE OR NOTHING. The wrapper awaits it and forwards an
    // `int`; `Task<string>` would have its value thrown away, which C# refuses as CS5001 and N# refuses
    // the same way. A plain `Task`/`ValueTask` carries no result and is fine; a return the rule cannot
    // read as a task type is left to the async rules that own it.
    func ValidateAsyncResult(function: FunctionDeclaration, returnType: TypeReference) {
        resolvedReturn := QuietlyResolve(returnType)
        if resolvedReturn == null {
            return
        }

        result: TypeInfo = BuiltInTypes.Unknown
        if !AnalyzerFunctionTypeFactory.TryGetTaskLikeResultTypeInfo(declarationContextValue.ResolveDeclaredAlias(resolvedReturn), out result) || BuiltInTypes.IsUnknown(result) {
            return
        }

        if BuiltInTypes.Is(declarationContextValue.ResolveDeclaredAlias(result), BuiltInTypes.Int) {
            return
        }

        Report(function, "'" + function.Name + "' is the program's entry point, so an async 'main' completes with nothing or an 'int' exit code — not '" + TypeMismatchDisplay.Display(result) + "'", "Write 'async func main(): Task' or 'async func main(): Task<int>'. Print the value, or turn it into an exit code, inside 'main'.")
    }

    // A type the rule cannot settle is somebody else's report (NL201 and friends) and is not
    // repeated here: anything the resolver reports on the way is rolled back, and an unknown type
    // answers null so the rule stays silent about it.
    func QuietlyResolve(reference: TypeReference): TypeInfo? {
        mark := diagnosticsValue.ErrorCount
        resolved := typeResolverValue.ResolveType(reference)
        diagnosticsValue.RollbackErrorsTo(mark)
        if BuiltInTypes.IsUnknown(resolved) {
            return null
        }

        return resolved
    }

    // `string[]` however it is spelled: through an alias (`type Args = string[]`), and with nullable
    // annotations on the array or its elements (`string[]?`, `string?[]`), which are not part of the
    // CLR signature — C# accepts `string[]? args` and `string?[] args` as an entry point too.
    func IsStringArray(candidate: TypeInfo): bool {
        arrayType := WithoutReferenceAnnotation(candidate) as ArrayTypeInfo
        if arrayType == null {
            return false
        }

        element := WithoutReferenceAnnotation(arrayType.ElementType)
        if BuiltInTypes.Is(element, BuiltInTypes.String) {
            return true
        }

        reflected := element as ReflectionTypeInfo
        return reflected != null && reflected.Type.FullName == "System.String"
    }

    func WithoutReferenceAnnotation(candidate: TypeInfo): TypeInfo {
        resolved := declarationContextValue.ResolveDeclaredAlias(candidate)
        nullableType := resolved as NullableTypeInfo
        if nullableType != null {
            inner := declarationContextValue.ResolveDeclaredAlias(nullableType.InnerType)
            if AnalyzerConversionFacts.IsReferenceType(inner) {
                return inner
            }
        }

        return resolved
    }

    static func EntryPointSuggestion(): string {
        return "Write 'func main()' or 'func main(args: string[])'. Pass anything else in through the arguments, the environment or a file, and call a helper with it."
    }

    func Report(function: FunctionDeclaration, message: string, suggestion: string) {
        span := spansValue.GetFunctionNameDiagnosticSpan(function)
        diagnosticsValue.Report(ErrorCode.InvalidEntryPoint, message, span.Line, span.Column, suggestion, span.Length)
    }
}
