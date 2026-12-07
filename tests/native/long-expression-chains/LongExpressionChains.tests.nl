namespace NSharpLang.LongExpressionChains.Tests

import System.Threading.Tasks

// The bodies under test are in `LongExpressionChains.nl`; this project compiling at all is the
// compile-time guard, and every test pins the value its chain runs to.

test "a 200-link StringBuilder Append chain runs every link" {
    built := AppendChain200()
    assert built.Length == 200
    assert built == new string('a', 200)
    assert AppendChain200Length() == 400
}

test "a 200-link chain of string Trim calls returns the trimmed text" {
    assert TrimChain200() == "abc"
}

test "200 nested calls apply the function at every level" {
    assert NestedCalls200() == 201
}

test "a 60-link Where chain filters through every link" {
    assert WhereChain60() == 3
}

test "a 200-link chain of a source method returning its receiver runs every link" {
    assert SourceMethodChain200() == 200
}

test "integer addition chains past 200 operands sum every operand" {
    assert IntSum210(2) == 420
    assert IntSum500(3) == 1500
    assert IntSum500(-1) == -500
    assert LiteralSum500() == 500
}

test "a 301-operand chain mixing addition and subtraction keeps left-to-right order" {
    assert MixedArithmetic300(5, 7) == 305
}

test "a long chain adds int literals to a long receiver without truncation" {
    assert LongLiteralSum400(5000000000L) == 5000000400L
}

test "a 500-operand string concatenation keeps every operand" {
    joined := StringConcat500("ab")
    assert joined.Length == 1000
    assert joined.StartsWith("abab")
}

test "a 500-operand && chain is true only when every operand is" {
    assert AndChain500(true)
    assert !AndChain500(false)
}

test "a 300-operand lifted nullable addition lifts null through the chain" {
    assert NullableSum300(2) == 600
    assert NullableSum300(null) == null
}

test "a 400-operand subtraction chain as a call argument is typed for overload selection" {
    assert ArgumentChain400(2) == 796
}

test "a 300-link chain on a source generic class keeps the value through every link" {
    assert GenericSourceChain300(42) == 42
    assert GenericSourceChainInGenericFunction200<string>("kept") == "kept"
    assert GenericSourceChainInGenericFunction200<int>(7) == 7
}

test "a 500-operand chain of coalesce operands takes each fallback or value" {
    assert CoalesceSum500(null) == 1000
    assert CoalesceSum500(3) == 1500
}

test "a 400-operand chain of interpolated string lengths sums every length" {
    assert InterpolationLengthSum400(7) == 400
    assert InterpolationLengthSum400(-12) == 1200
}

test "an await at the head of a 400-operand chain adds every operand after it" {
    assert AwaitHeadSum400(2).Result == 801
}

test "a generic call chain preserves its receiver across a pending await argument" {
    gate := new TaskCompletionSource<int>()
    result := AwaitInGenericChain(gate.Task)
    assert !result.IsCompleted
    gate.SetResult(91)
    assert result.Result == 91
}
