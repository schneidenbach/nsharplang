namespace NSharpLang.AnalyzerErrorHandling.Tests


// A `typeof` OPERAND IS A WRITTEN TYPE, AND THE ANALYZER CHECKS IT THE WAY IT CHECKS AN ANNOTATION.
//
// Before issue #467 the analyzer resolved the operand leniently and reported nothing, so
// `typeof(Nonexistent)` passed `nlc check` and then failed `nlc build` with an NL103 emit decline,
// and the unbound generic names `List<>` / `Dictionary<,>` did not parse at all. The analyzer and the
// emitter now give one answer: every resolvable operand is clean in both, an unknown name is NL201
// and a wrong arity is NL207 at the operand's own position, and an omitted argument is accepted only
// as a whole unbound argument list directly under `typeof`.

test "467 typeof: every resolvable operand analyses clean, unbound generic names and nint included" {
    source := "import System\nimport System.Collections.Generic\n\nclass Box<T> {\n    Value: T\n}\n\nfunc Of<T>(): Type {\n    return typeof(List<T>)\n}\n\nfunc main() {\n    a := typeof(Console)\n    b := typeof(List<>)\n    c := typeof(Dictionary<,>)\n    d := typeof(Func<,>)\n    e := typeof(Box<>)\n    f := typeof(void)\n    g := typeof(nint)\n    h := typeof(ConsoleColor)\n    print a.Name + b.Name + c.Name + d.Name + e.Name + f.Name + g.Name + h.Name + Of<int>().Name\n}"
    assert EhParseCensus(source) == "", EhParseCensus(source)
    analysis := EhAnalyze(source)
    assert EhCensus(analysis) == "", EhCensus(analysis)
    assert EhHasErrors(analysis) == "False"
}

test "467 typeof: an unknown operand is NL201 at the operand, not a silent pass" {
    source := "func main() {\n    t := typeof(Nonexistent)\n    print t.Name\n}"
    assert EhParseCensus(source) == ""
    analysis := EhAnalyze(source)
    assert EhCensus(analysis) == "NL201:TypeNotFound@2:17+11;", EhCensus(analysis)
    assert EhRow(analysis, 1) == "<no-such-error>"
}

test "467 typeof: an unbound generic name with an unknown head is NL201 on the head" {
    source := "func main() {\n    t := typeof(Lst<>)\n    print t.Name\n}"
    assert EhParseCensus(source) == ""
    analysis := EhAnalyze(source)
    assert EhCensus(analysis) == "NL201:TypeNotFound@2:17+3;", EhCensus(analysis)
}

test "467 typeof: an unbound generic name at the wrong arity is NL207, source or external" {
    external := "import System.Collections.Generic\n\nfunc main() {\n    t := typeof(List<,>)\n    print t.Name\n}"
    assert EhParseCensus(external) == ""
    externalAnalysis := EhAnalyze(external)
    assert EhCensus(externalAnalysis) == "NL207:InvalidTypeArgument@4:17+4;", EhCensus(externalAnalysis)

    source := "class Box<T> {\n    Value: T\n}\n\nfunc main() {\n    t := typeof(Box<,>)\n    print t.Name\n}"
    assert EhParseCensus(source) == ""
    sourceAnalysis := EhAnalyze(source)
    assert EhCensus(sourceAnalysis) == "NL207:InvalidTypeArgument@6:17+3;", EhCensus(sourceAnalysis)
}

test "467 typeof: an omitted argument anywhere but a whole unbound list under typeof is still a parse error" {
    assert EhParseCensus("import System.Collections.Generic\n\nfunc main() {\n    t := typeof(List<>[])\n}") != ""
    assert EhParseCensus("import System.Collections.Generic\n\nfunc main() {\n    t := typeof(Dictionary<int,>)\n}") != ""
    assert EhParseCensus("import System.Collections.Generic\n\nfunc main() {\n    t := typeof(List<List<>>)\n}") != ""
    assert EhParseCensus("import System.Collections.Generic\n\nfunc main() {\n    x: List<> = null\n}") != ""
}
