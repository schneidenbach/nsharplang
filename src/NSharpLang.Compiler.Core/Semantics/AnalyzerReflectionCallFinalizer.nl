namespace NSharpLang.Compiler

import System
import System.Collections.Generic
import System.Reflection
import NSharpLang.Compiler.Ast
import NSharpLang.Compiler.Columnar


// ONE EXPRESSION THE FINALISING WALK WANTS ANALYSED, AND EVERYTHING THE ANALYSIS NEEDS.
//
// The walk cannot analyse an expression itself — the expression walk is the analyzer's, and calling
// back into it would be a callback. So the walk ASKS instead: it hands out one request at a time,
// receives the answer, and folds it in. `Lambda` non-null means the answer must come from the
// lambda entry point with `IsExpressionTreeTarget` applied; otherwise it comes from the ordinary
// expected-type entry point. Nothing here is a policy the driver may reinterpret: which node,
// which entry point, which expected type and which tree flag are all decided here.
class ReflectionAnalysisRequest {
    expressionValue: Expression
    lambdaValue: LambdaExpression?
    expectedTypeValue: TypeInfo
    isExpressionTreeTargetValue: bool

    Expression: Expression => expressionValue
    Lambda: LambdaExpression? => lambdaValue
    ExpectedType: TypeInfo => expectedTypeValue
    IsExpressionTreeTarget: bool => isExpressionTreeTargetValue

    constructor(expression: Expression, lambda: LambdaExpression?, expectedType: TypeInfo, isExpressionTreeTarget: bool) {
        expressionValue = expression
        lambdaValue = lambda
        expectedTypeValue = expectedType
        isExpressionTreeTargetValue = isExpressionTreeTarget
    }
}

// One written argument whose maybe-null value the selected signature's not-null parameter refuses.
class ReflectionNullabilityMismatch {
    ArgumentIndex: int
    ParameterIndex: int
    ExpectedType: TypeInfo
    ArgumentType: TypeInfo

    constructor(argumentIndex: int, parameterIndex: int, expectedType: TypeInfo, argumentType: TypeInfo) {
        ArgumentIndex = argumentIndex
        ParameterIndex = parameterIndex
        ExpectedType = expectedType
        ArgumentType = argumentType
    }
}

// THE FINALISING WALK'S WHOLE STATE, SUSPENDED BETWEEN TWO ANALYSES.
//
// The walk is a two-phase fold and it CANNOT be flattened into a schedule computed up front. Phase
// one analyses every lambda argument in order and folds each answer back into the bindings, so a
// later lambda's expected signature is read from bindings an EARLIER lambda's answer produced —
// measured, not assumed: on the `Join` / `GroupBy` / `SelectMany` / `Aggregate` shapes the signature
// at analysis time differs from the signature the ENTRY bindings give. The dependency is strictly
// backward (each answer depends only on earlier answers), so the walk suspends at each analysis
// point and resumes with the answer instead of predicting it.
//
// PHASE TWO IS FROZEN AND THAT IS ALSO MEASURED. Once phase one ends, the generic method is closed
// and neither bindings dictionary is written again — every phase-two expected type is a function of
// the frozen bindings. What phase two still cannot do up front is STOP: an argument that does not
// assign ends the whole finalisation, and later arguments must then not be analysed at all. So the
// answer is fed back there too, and the verdict is taken here rather than by the driver.
//
// THE SAME LAMBDA IS ANALYSED TWICE ON PURPOSE. Phase one analyses it to infer, phase two analyses
// it again against the now-complete signature, and the second analysis's RESULT is not read at all —
// it runs for the diagnostics and the semantic-model records it leaves behind. Collapsing the two
// would delete user-visible diagnostics and change their order, so both are kept exactly.
class ReflectionCallFinalizeState {
    runtimeMethodValue: MethodInfo
    openMethodValue: MethodInfo
    openParametersValue: ParameterInfo[]
    boundArgumentsValue: List<ReflectionBoundArgument>
    suppliedArgumentsValue: List<SuppliedReflectionBoundArgument>
    methodGroupArgumentsValue: Dictionary<int, FunctionTypeInfo>
    workingBindingsValue: Dictionary<Type, Type>
    workingTypeInfoBindingsValue: Dictionary<Type, TypeInfo>
    parameterTypesValue: List<TypeInfo>

    RuntimeMethod: MethodInfo => runtimeMethodValue
    OpenMethod: MethodInfo => openMethodValue
    OpenParameters: ParameterInfo[] => openParametersValue
    BoundArguments: List<ReflectionBoundArgument> => boundArgumentsValue
    SuppliedArguments: List<SuppliedReflectionBoundArgument> => suppliedArgumentsValue
    MethodGroupArguments: Dictionary<int, FunctionTypeInfo> => methodGroupArgumentsValue
    WorkingBindings: Dictionary<Type, Type> => workingBindingsValue
    WorkingTypeInfoBindings: Dictionary<Type, TypeInfo> => workingTypeInfoBindingsValue
    ParameterTypes: List<TypeInfo> => parameterTypesValue

    // 0 = phase one (the inferring lambda pre-pass), 1 = phase two (convert and validate), 2 = done.
    Phase: int

    // WHETHER A LAMBDA ARGUMENT MUST EXACTLY MATCH THIS CANDIDATE'S DELEGATE, which is C#'s first
    // clause of "better conversion from expression" (§12.6.4.4) asked where the answer exists.
    //
    // The clause says the delegate whose return type IS the lambda's inferred return type beats one
    // the lambda merely converts to — `Task.Run(Func<Task<int>>)` over `Task.Run(Func<Task>)` for
    // `() => Task.FromResult(11)`, since `Task<int>` converts to `Task` and the second would
    // otherwise accept it. N# cannot ask it where C# does, because a lambda argument is deliberately
    // left unanalysed until an overload is chosen, so it is asked HERE instead: the call's walk runs
    // the candidates it could not separate ONCE demanding an exact match and, only if none binds,
    // AGAIN accepting every conversion. A single-method call never demands it — there is no other
    // candidate for the clause to prefer.
    RequireExactLambdaMatch: bool
    PreIndex: int
    MainIndex: int
    ParamsIndex: int
    HasTypeInfoOverrides: bool
    Failed: bool

    // 0 = nothing outstanding, 1 = a phase-one lambda, 2 = a phase-two lambda, 3 = a phase-two
    // expression. The kind decides what the answer is folded into, so it is state rather than a
    // property of the request the driver holds.
    PendingKind: int
    PendingOpenParameterType: Type?
    PendingExpectedType: TypeInfo?

    // THE CONSTANT THE OUTSTANDING ARGUMENT CARRIES, taken when the request is made rather than when
    // the answer arrives. A literal analysed against a narrower target still answers `int` — that is
    // what `b: byte = 0` records too — so the expression's own constant is the only evidence the
    // validation has that §10.2.11 applies, and by then the walk no longer has the expression.
    PendingConstant: ConstantOperandFacts

    // THE SPELLING THE OUTSTANDING ARGUMENT WAS PASSED WITH, taken with the constant and for the same
    // reason: the answer is the written expression's own type, and a `ref` naming a `&T` parameter
    // answers the reference -- `AnalyzerReflectionArgumentBinder.ReferencedStorageType` needs the
    // spelling to know the storage behind it is what the parameter's shell is matched against. The
    // maybe-null question reads it too: it is a question about the DIRECTION a value flows, and only
    // the written spelling says which way that is once the parameter's shell has been peeled.
    PendingArgumentModifier: ArgumentModifier

    // The written argument and the parameter the outstanding expression was bound to, or -1 when it
    // is not a plain positional argument (a `params` element, a default).
    PendingArgumentIndex: int
    PendingParameterIndex: int

    // WRITTEN ARGUMENTS THAT PASS A MAYBE-NULL VALUE WHERE THE SELECTED SIGNATURE STATES NOT-NULL.
    // Applicability ignores reference nullability on purpose (a `?` never picks an overload); this is
    // the question asked once the candidate IS chosen, and only of a method whose assembly is not the
    // shared framework's -- the same call written against the same declaration in source reports NL202,
    // so a program split into two projects must too. Held, like `Postconditions`, until the call's walk
    // accepts the candidate.
    NullabilityMismatches: List<ReflectionNullabilityMismatch>

    // The finalised call type, or null while the walk is unfinished and forever if it failed.
    Result: FunctionTypeInfo?

    // What this candidate's signature proves about the arguments it was handed, computed with the
    // signature in hand and held until the CALL's walk accepts the candidate. A candidate that is
    // tried, reported and rolled back must leave no fact behind, which is why these are not written
    // into the flow here.
    Postconditions: List<NullabilityPostcondition>?

    // The WRITTEN argument index a `[NotNullIfNotNull("p")]` on this signature's RETURN points at, or
    // -1 when the return carries none. The call's own walk turns it into an answer, because whether
    // that argument was non-null is a question about the flow rather than about the signature.
    NotNullIfNotNullArgumentIndex: int

    // WHETHER THIS CANDIDATE'S SIGNATURE ENDS THE PATH THE CALL IS WRITTEN ON — `ReachabilityFlowFacts`
    // bits read off the method, and the WRITTEN argument index a `[DoesNotReturnIf(b)]` parameter
    // landed on together with that parameter's own bits. Held until the call's walk accepts the
    // candidate, for the reason `Postconditions` above is held: a candidate that was tried, reported
    // and rolled back must leave nothing behind.
    TerminatingMethodFacts: int
    TerminatingGuardArgumentIndex: int
    TerminatingGuardFacts: int

    constructor(runtimeMethod: MethodInfo, openMethod: MethodInfo, openParameters: ParameterInfo[], boundArguments: List<ReflectionBoundArgument>, suppliedArguments: List<SuppliedReflectionBoundArgument>, methodGroupArguments: Dictionary<int, FunctionTypeInfo>, workingBindings: Dictionary<Type, Type>, workingTypeInfoBindings: Dictionary<Type, TypeInfo>) {
        runtimeMethodValue = runtimeMethod
        openMethodValue = openMethod
        openParametersValue = openParameters
        boundArgumentsValue = boundArguments
        suppliedArgumentsValue = suppliedArguments
        methodGroupArgumentsValue = methodGroupArguments
        workingBindingsValue = workingBindings
        workingTypeInfoBindingsValue = workingTypeInfoBindings
        parameterTypesValue = new List<TypeInfo>()
        RequireExactLambdaMatch = false
        Phase = 0
        PreIndex = 0
        MainIndex = 0
        ParamsIndex = 0
        HasTypeInfoOverrides = false
        Failed = false
        PendingKind = 0
        PendingOpenParameterType = null
        PendingExpectedType = null
        PendingConstant = ConstantOperandFacts.None()
        PendingArgumentModifier = ArgumentModifier.None
        PendingArgumentIndex = -1
        PendingParameterIndex = -1
        NullabilityMismatches = new List<ReflectionNullabilityMismatch>()
        Result = null
        Postconditions = null
        NotNullIfNotNullArgumentIndex = -1
        TerminatingMethodFacts = ReachabilityFlowFacts.None()
        TerminatingGuardArgumentIndex = -1
        TerminatingGuardFacts = ReachabilityFlowFacts.None()
    }

    // The runtime method is REPLACED by its closed construction, exactly as the walk this replaces
    // did. Guard `MakeGenericMethod` against `ArgumentException` so violating CLR generic constraints
    // fails candidate finalization cleanly instead of crashing the analyzer.
    func CloseRuntimeMethod(typeArguments: Type[]): bool {
        try {
            runtimeMethodValue = runtimeMethodValue.MakeGenericMethod(typeArguments)
            return true
        } catch constraintError: ArgumentException {
            Failed = true
            return false
        }
    }
}
