namespace NSharpLang.Compiler.Columnar

import System
import System.Collections.Generic
import System.Text
import System.Threading
import NSharpLang.Compiler
import NSharpLang.Compiler.Ast


// THE ONE NESTING LIMIT, CONSTRUCT BY CONSTRUCT (#440, #442, #462).
//
// `NestingLimits.MaxDepth` is the single bound on how deep source may nest, and the analyzer-side
// parser is the one place that enforces it: past the limit it reports ONE NL111 at the token that
// went too deep and reads the rest of the construct without building it. Every test below builds a
// generated source at the deepest nesting that is accepted and at one level more, and pins both: the
// deepest one parses with an EMPTY census, and one level more is exactly one NL111 with its line,
// column and length. The two numbers differ per construct only because every construct spends a
// different number of levels per repetition — a function body is level 1, a block or a braceless body
// is one more, an expression inside a statement is one more, a parenthesis, a prefix operator, a call
// argument and one more operand of an operator chain are one more each, and a lambda passed as an
// argument is two (the argument and the lambda's body).
//
// The sources are the ones `nlc check` and `nlc run` were driven with while this limit was measured;
// every deepest source here compiles and runs, and the else-if chains at the bottom are the shape
// #442 reported refused at 199 arms.

func NlRepeat(text: string, count: int): string {
    builder := new StringBuilder()
    index := 0
    while index < count {
        builder.Append(text)
        index = index + 1
    }
    return builder.ToString()
}

// THE PARSE RUNS ON THE STACK THE PRODUCT GIVES IT. A test-host thread is far narrower than the
// CLI's main thread or its 64 MB workers, and a source at the limit is ~10,000 parser frames deep, so
// every parse here runs on a 64 MB thread exactly as `nlc` runs it.
func NlOnWideStack(work: ThreadStart) {
    thread := new Thread(work, 64 * 1024 * 1024)
    thread.Start()
    thread.Join()
}

func NlCensus(source: string): string {
    results := new List<string>()
    body: ThreadStart = () => results.Add(PeCensus(source))
    NlOnWideStack(body)
    return results[0]
}

func NlFirstMessage(source: string): string {
    results := new List<string>()
    body: ThreadStart = () => {
        parsed := ColumnarParserRecovery.ParseFileAst(source, "test.nl")
        if parsed.Errors.Count == 0 {
            results.Add("<none>")
        } else {
            results.Add(parsed.Errors[0].Message)
        }
    }
    NlOnWideStack(body)
    return results[0]
}

func NlBlocks(count: int): string => "func main() {\n" + NlRepeat("{ ", count) + "print 1" + NlRepeat(" }", count) + "\n}"

func NlIfs(count: int): string => "func main() {\n" + NlRepeat("if true { ", count) + "print 1" + NlRepeat(" }", count) + "\n}"

func NlWhiles(count: int): string => "func main() {\n    i := 0\n" + NlRepeat("while i < 1 { ", count) + "i = i + 1" + NlRepeat(" }", count) + "\n    print i\n}"

func NlBareWhiles(count: int): string => "func main() {\n    i := 0\n    " + NlRepeat("while i < 1 ", count) + "i = i + 1\n    print i\n}"

func NlForeachLoops(count: int): string {
    builder := new StringBuilder()
    builder.Append("func main() {\n    s := 0\n    a := [1]\n")
    index := 0
    while index < count {
        builder.Append("for v" + index.ToString() + " in a { ")
        index = index + 1
    }
    builder.Append("s = s + 1")
    builder.Append(NlRepeat(" }", count))
    builder.Append("\n    print s\n}")
    return builder.ToString()
}

func NlCountedLoops(count: int): string {
    builder := new StringBuilder()
    builder.Append("func main() {\n    s := 0\n")
    index := 0
    while index < count {
        name := "i" + index.ToString()
        builder.Append("for " + name + " := 0; " + name + " < 1; " + name + "++ { ")
        index = index + 1
    }
    builder.Append("s = s + 1")
    builder.Append(NlRepeat(" }", count))
    builder.Append("\n    print s\n}")
    return builder.ToString()
}

func NlParens(count: int): string => "func main() {\n    x := " + NlRepeat("(", count) + "1" + NlRepeat(")", count) + "\n    print x\n}"

func NlNegations(count: int): string => "func main() {\n    x := " + NlRepeat("- ", count) + "1\n    print x\n}"

func NlNots(count: int): string => "func main() {\n    x := " + NlRepeat("!", count) + "true\n    print x\n}"

func NlPlusChain(count: int): string => "func main() {\n    a := 1\n    x := a" + NlRepeat(" + a", count - 1) + "\n    print x\n}"

func NlOrChain(count: int): string => "func main() {\n    a := false\n    x := " + NlRepeat("a || ", count - 1) + "true\n    print x\n}"

func NlCalls(count: int): string => "func f(x: int): int {\n    return x + 1\n}\n\nfunc main() {\n    x := " + NlRepeat("f(", count) + "0" + NlRepeat(")", count) + "\n    print x\n}"

func NlLambdas(count: int): string => "import System\n\nfunc run(f: Func<int>): int {\n    return f() + 1\n}\n\nfunc main() {\n    x := " + NlRepeat("run(() => ", count) + "0" + NlRepeat(")", count) + "\n    print x\n}"

func NlArrays(count: int): string => "func main() {\n    x := " + NlRepeat("[", count) + "1" + NlRepeat("]", count) + "\n    print x.Length\n}"

func NlGenerics(count: int): string => "import System.Collections.Generic\n\nfunc main() {\n    x := new " + NlRepeat("List<", count) + "int" + NlRepeat(">", count) + "()\n    print x.Count\n}"

func NlInitializers(count: int): string => "class N {\n    C: N?\n    V: int\n}\n\nfunc main() {\n    x := " + NlRepeat("new N { V: 1, C: ", count) + "null" + NlRepeat(" }", count) + "\n    print x.V\n}"

func NlMatches(count: int): string => "func main() {\n    a := 1\n    x := " + NlRepeat("match a { 0 => 0, _ => ", count) + "7" + NlRepeat(" }", count) + "\n    print x\n}"

func NlNotPatterns(count: int): string => "func main() {\n    a := 1\n    x := match a {\n        " + NlRepeat("not ", count) + "1 => 1,\n        _ => 0\n    }\n    print x\n}"

func NlEmptyBlocks(count: int): string => "func main() {\n" + NlRepeat("{ ", count) + NlRepeat("} ", count) + "\n}"

func NlElseIfChain(arms: int): string {
    builder := new StringBuilder()
    builder.Append("func main() {\n    a := 1\n    if a == 0 { print 0 }")
    index := 1
    while index < arms {
        builder.Append(" else if a == " + index.ToString() + " { print " + index.ToString() + " }")
        index = index + 1
    }
    builder.Append("\n}")
    return builder.ToString()
}

func NlMatchArms(arms: int): string {
    builder := new StringBuilder()
    builder.Append("func main() {\n    a := " + (arms - 1).ToString() + "\n    x := match a {\n")
    index := 0
    while index < arms {
        builder.Append("        " + index.ToString() + " => " + index.ToString() + ",\n")
        index = index + 1
    }
    builder.Append("        _ => -1\n    }\n    print x\n}")
    return builder.ToString()
}

test "nesting limit: the limit is one shared value of 512 levels" {
    assert NestingLimits.MaxDepth == 512
    assert NestingLimits.DescentCeiling == 16 * NestingLimits.MaxDepth
}

test "nesting limit: 510 nested blocks inside a function parse cleanly, and 511 are ONE NL111 at the `print` expression that became level 513 (#442 reported 200 refused)" {
    assert NlCensus(NlBlocks(510)) == ""
    assert NlCensus(NlBlocks(511)) == "NL111@2:1029+1;"
    assert NlFirstMessage(NlBlocks(511)) == "Expression nested more than 512 levels deep"
}

test "nesting limit: blocks with nothing in them are refused as a BLOCK, at the `{` that opens level 513, and a 100,000-deep nest is still one diagnostic rather than a stack overflow (#440)" {
    assert NlCensus(NlEmptyBlocks(511)) == ""
    assert NlCensus(NlEmptyBlocks(512)) == "NL111@2:1023+1;"
    assert NlFirstMessage(NlEmptyBlocks(512)) == "Block nested more than 512 levels deep"
    assert NlCensus(NlEmptyBlocks(100000)) == "NL111@2:1023+1;"
}

test "nesting limit: 510 nested ifs parse cleanly and 511 are ONE NL111 (#442 reported 100 refused), and 10,000 are still one (#440 reported a stack overflow)" {
    assert NlCensus(NlIfs(510)) == ""
    assert NlCensus(NlIfs(511)) == "NL111@2:5117+1;"
    // Past the limit the refusal lands on the first token at level 513: here the condition `true` of
    // the 512th `if`, where at 511 ifs it was the innermost `print`'s operand.
    assert NlCensus(NlIfs(10000)) == "NL111@2:5114+4;"
}

test "nesting limit: loops — `while`, `for … in` and counted `for` — each spend one level per loop, and their conditions and bodies are expressions inside that" {
    assert NlCensus(NlWhiles(508)) == ""
    assert NlCensus(NlWhiles(509)) == "NL111@3:7133+1;"
    assert NlCensus(NlForeachLoops(508)) == ""
    assert NlCensus(NlForeachLoops(509)) == "NL111@4:8041+1;"
    assert NlCensus(NlCountedLoops(508)) == ""
    assert NlCensus(NlCountedLoops(509)) == "NL111@3:16983+1;"
}

test "nesting limit: a braceless loop body counts exactly as a braced one" {
    assert NlCensus(NlBareWhiles(508)) == ""
    assert NlCensus(NlBareWhiles(509)) == "NL111@3:6119+1;"
    assert NlCensus(NlBareWhiles(10000)) == "NL111@3:6133+1;"
}

test "nesting limit: parentheses, prefix minus and prefix `!` each spend one level, and a 100,000-deep parenthesis is one NL111 rather than a stack overflow (#440)" {
    assert NlCensus(NlParens(510)) == ""
    assert NlCensus(NlParens(511)) == "NL111@2:521+1;"
    assert NlCensus(NlParens(100000)) == "NL111@2:521+1;"
    assert NlCensus(NlNegations(510)) == ""
    assert NlCensus(NlNegations(511)) == "NL111@2:1030+1;"
    assert NlCensus(NlNegations(10000)) == "NL111@2:1030+1;"
    assert NlCensus(NlNots(510)) == ""
    assert NlCensus(NlNots(511)) == "NL111@2:520+1;"
}

test "nesting limit: an operator chain spends one level per operand after the first, and is refused at the operator that would add the 513th" {
    assert NlCensus(NlPlusChain(511)) == ""
    assert NlCensus(NlPlusChain(512)) == "NL111@3:2052+1;"
    assert NlCensus(NlOrChain(511)) == ""
    assert NlCensus(NlOrChain(512)) == "NL111@3:2562+2;"
}

test "nesting limit: call arguments spend one level each and a lambda passed as an argument spends two" {
    assert NlCensus(NlCalls(510)) == ""
    assert NlCensus(NlCalls(511)) == "NL111@6:1032+1;"
    assert NlCensus(NlLambdas(255)) == ""
    assert NlCensus(NlLambdas(256)) == "NL111@8:2564+1;"
}

test "nesting limit: array literals and nested `match` expressions spend one level each" {
    assert NlCensus(NlArrays(510)) == ""
    assert NlCensus(NlArrays(511)) == "NL111@2:521+1;"
    assert NlCensus(NlMatches(510)) == ""
    assert NlCensus(NlMatches(511)) == "NL111@3:11746+1;"
}

test "nesting limit: types count too — a generic type argument and the type an initializer constructs are refused as a TYPE" {
    assert NlCensus(NlGenerics(509)) == ""
    assert NlCensus(NlGenerics(510)) == "NL111@4:2564+3;"
    assert NlFirstMessage(NlGenerics(510)) == "Type nested more than 512 levels deep"
    assert NlCensus(NlInitializers(510)) == ""
    assert NlCensus(NlInitializers(511)) == "NL111@7:8684+1;"
    assert NlFirstMessage(NlInitializers(511)) == "Type nested more than 512 levels deep"
}

test "nesting limit: patterns count, and a `not` pattern past the limit is refused as a PATTERN" {
    assert NlCensus(NlNotPatterns(509)) == ""
    assert NlCensus(NlNotPatterns(510)) == "NL111@4:2045+3;"
    assert NlFirstMessage(NlNotPatterns(510)) == "Pattern nested more than 512 levels deep"
}

test "nesting limit: an else-if chain is a sibling list, not nesting — 199 arms (#442), 1,000 and 100,000 arms all parse cleanly" {
    assert NlCensus(NlElseIfChain(199)) == ""
    assert NlCensus(NlElseIfChain(1000)) == ""
    assert NlCensus(NlElseIfChain(100000)) == ""
}

test "nesting limit: an else-if chain still builds the same tree — each arm's else is the next arm, and the last arm has no else" {
    source := NlElseIfChain(1000)
    parses := new List<FileParseAst>()
    parseWork: ThreadStart = () => parses.Add(ColumnarParserRecovery.ParseFileAst(source, "test.nl"))
    NlOnWideStack(parseWork)
    parsed := parses[0]
    assert parsed.Errors.Count == 0
    unit := parsed.CompilationUnit
    assert unit != null
    function := (must unit).Declarations[0] as FunctionDeclaration
    assert function != null
    body := (must function).Body
    assert body != null
    arm := (must body).Statements[1] as IfStatement
    arms := 0
    lastHadElse := false
    while arm != null {
        arms = arms + 1
        elseStatement := (must arm).ElseStatement
        lastHadElse = elseStatement != null
        arm = elseStatement as IfStatement
    }
    assert arms == 1000
    assert !lastHadElse
}

test "nesting limit: the arms of one `match` are siblings and do not count" {
    assert NlCensus(NlMatchArms(2000)) == ""
}

test "nesting limit: postfix member and call chains cannot materialize an arbitrarily deep receiver" {
    memberStart := "func main() {\n    print node"
    assert NlCensus(memberStart + NlRepeat(".Next", 510) + "\n}") == ""
    assert NlCensus(memberStart + NlRepeat(".Next", 25000) + "\n}") == "NL111@2:2565+1;"
    assert NlCensus(memberStart + NlRepeat(".Go()", 25000) + "\n}") == "NL111@2:1290+1;"
}

test "nesting limit: array suffixes and nested type bodies are bounded before analysis" {
    signature := "func f(x: int"
    assert NlCensus(signature + NlRepeat("[]", 511) + "): int => 0") == ""
    assert NlCensus(signature + NlRepeat("[]", 25000) + "): int => 0") == "NL111@1:1036+1;"
    assert NlCensus(NlRepeat("class N {\n", 25000) + NlRepeat("}\n", 25000)) == "NL111@513:9+1;"
}

test "nesting limit: unbraced switch arms cannot bypass the statement bound" {
    layers := "switch 0 { default => "
    assert NlCensus("func main() {\n" + NlRepeat(layers, 510) + "print 1" + NlRepeat(" }", 510) + "\n}") == ""
    assert NlCensus("func main() {\n" + NlRepeat(layers, 25000) + "print 1" + NlRepeat(" }", 25000) + "\n}") == "NL111@2:11243+6;"
}

test "nesting limit: wrapping nested type arguments in array suffixes accumulates along one path" {
    source := "import System.Collections.Generic\nfunc f(x: " + NlRepeat("List<", 250) + "int" + NlRepeat(NlRepeat("[]", 100) + ">", 250) + "): bool { return x == null }"
    assert NlCensus(source) == "NL111@2:1788+1;"
}
