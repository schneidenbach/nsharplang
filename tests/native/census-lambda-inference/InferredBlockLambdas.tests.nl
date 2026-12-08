namespace NSharpLang.CensusLambdaInference.Tests

import System

// A LAMBDA BOUND WITH `:=` TAKES ITS NATURAL DELEGATE, WHATEVER ITS BODY'S FORM.
//
// The inferred arm emitted the body as ONE expression and read the return type off it, so a block
// body (`() => { cnt = cnt + 1 }`) reached the expression door as a statement and declined (node
// kind 25), and a body that was itself a lambda (`(a: int) => (b: int) => a + b`) declined at the
// inner lambda (node kind 39). The delegate is now inferred first — `Action` for a block whose
// returns carry no value, `Func<..., join of the returns>` otherwise, the inner lambda's own
// delegate for a curried body — and the lambda is emitted against it like any targeted lambda.

test "a block body that writes a capture is an Action, and every call is seen" {
    cnt := 0
    inc := () => { cnt = cnt + 1 }
    inc()
    inc()
    assert cnt == 2
    assert RuntimeTypeOf(inc) == typeof(Action)

    n := 10
    step := () => { n++ }
    step()
    assert n == 11
}

test "a block body's value returns make it a Func of their type" {
    n := 10
    next := () => { return n + 1 }
    assert next() == 11
    assert RuntimeTypeOf(next) == typeof(Func<int>)

    size := () => {
        if n > 5 {
            return "big"
        }
        return "small"
    }
    assert size() == "big"
    n = 1
    assert size() == "small"

    constant := () => { return 42 }
    assert constant() == 42
}

test "a block body with written parameters" {
    twice := (a: int, b: int) => {
        total := a + b
        return total * 2
    }
    assert twice(2, 3) == 10
    assert RuntimeTypeOf(twice) == typeof(Func<int, int, int>)

    seen := ""
    remember := (s: string) => { seen = seen + s + "!" }
    remember("hi")
    assert seen == "hi!"
    assert RuntimeTypeOf(remember) == typeof(Action<string>)
}

test "a lambda whose body is a lambda is a delegate returning that lambda's delegate" {
    mk := (a: int) => (b: int) => a + b
    assert mk(1)(2) == 3
    assert RuntimeTypeOf(mk) == typeof(Func<int, Func<int, int>>)

    seed := 100
    curried := (a: int) => (b: int) => a + b + seed
    assert curried(1)(2) == 103
}
