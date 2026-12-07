namespace NSharpLang.Compiler

import System
import System.Collections.Generic
import NSharpLang.Compiler.Ast


// THE ENTRY POINT'S SIGNATURE IS THE CLR'S, AND A PROGRAM THAT BREAKS IT NEVER STARTS.
//
// The top-level `main` of a program becomes the assembly's entry point, and the runtime accepts only
// a handful of shapes for that slot: no parameters or one `string[]`, no type parameters, and a
// result of nothing or an `int` exit code. Anything else was accepted by `nlc check` and `nlc build`
// and died the moment it ran — `System.MethodAccessException: Main method for type 'Program' has
// invalid signature`, naming no line of the program. C# refuses the same declarations at compile time
// (CS5001 / CS0028); this owner is that refusal, NL416, on the function's name.
//
// An `async func main` is wrapped in a synchronous entry point that awaits it, so its parameter list
// is held to the same rule while its result is not: the wrapper forwards an `int` and discards
// anything else, exactly as C#'s `async Task<int> Main` and `async Task Main` behave.
//
// ONLY A PROGRAM HAS AN ENTRY POINT. A library may declare a `main` of any shape — it is an ordinary
// function there — so the rule runs only when the project's `outputType` is `exe`.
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

    // The emitter's choice of entry point is the top-level function spelled exactly `main`; that is
    // the declaration whose signature the runtime will judge.
    static func IsEntryPointCandidate(declaration: FunctionDeclaration): bool {
        return string.Equals(declaration.Name, "main", StringComparison.Ordinal)
    }

    func Validate(declarations: List<Declaration>) {
        if !declarationContextValue.ProducesExecutable {
            return
        }

        for declaration in declarations {
            function := declaration as FunctionDeclaration
            if function != null && IsEntryPointCandidate(function) {
                ValidateSignature(function)
            }
        }
    }

    func ValidateSignature(function: FunctionDeclaration) {
        typeParameters := function.TypeParameters
        if typeParameters != null && typeParameters.Count > 0 {
            Report(function, "'main' is the program's entry point, so it cannot be generic", "Remove the type parameters from 'main'. Move the generic work into a helper function that 'main' calls with concrete types.")
            return
        }

        parameters := function.Parameters
        if parameters.Count > 1 {
            Report(function, "'main' is the program's entry point, so it takes no parameters or a single 'string[]' — this one declares " + parameters.Count.ToString(), EntryPointSuggestion())
            return
        }

        if parameters.Count == 1 {
            parameter := parameters[0]
            parameterType := QuietlyResolve(parameter.Type)
            if parameter.Modifier == ParameterModifier.Ref || parameter.Modifier == ParameterModifier.Out || parameter.Modifier == ParameterModifier.In || (parameterType != null && !IsStringArray(parameterType)) {
                Report(function, "'main' is the program's entry point, so its only parameter must be the command-line arguments, 'args: string[]'", EntryPointSuggestion())
                return
            }
        }

        if (Convert.ToInt32(function.Modifiers) & Convert.ToInt32(Modifiers.Async)) != 0 {
            return
        }

        returnType := function.ReturnType
        if returnType == null {
            return
        }

        resolvedReturn := QuietlyResolve(returnType)
        if resolvedReturn != null && !BuiltInTypes.Is(resolvedReturn, BuiltInTypes.Void) && !BuiltInTypes.Is(resolvedReturn, BuiltInTypes.Int) {
            Report(function, "'main' is the program's entry point, so it returns nothing or an 'int' exit code — not '" + TypeMismatchDisplay.Display(resolvedReturn) + "'", "Write 'func main()' or 'func main(): int'. Print the value, or turn it into an exit code, inside 'main'.")
        }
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

    static func IsStringArray(candidate: TypeInfo): bool {
        arrayType := candidate as ArrayTypeInfo
        if arrayType == null {
            return false
        }

        element := arrayType.ElementType
        if BuiltInTypes.Is(element, BuiltInTypes.String) {
            return true
        }

        reflected := element as ReflectionTypeInfo
        return reflected != null && reflected.Type.FullName == "System.String"
    }

    static func EntryPointSuggestion(): string {
        return "Write 'func main()' or 'func main(args: string[])'. Pass anything else in through the arguments, the environment or a file, and call a helper with it."
    }

    func Report(function: FunctionDeclaration, message: string, suggestion: string) {
        span := spansValue.GetFunctionNameDiagnosticSpan(function)
        diagnosticsValue.Report(ErrorCode.InvalidEntryPoint, message, span.Line, span.Column, suggestion, span.Length)
    }
}
