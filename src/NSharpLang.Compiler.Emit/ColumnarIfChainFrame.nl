namespace NSharpLang.Compiler.Columnar

import System.Collections.Generic
import System.Reflection.Emit


// ONE ARM OF AN `if … else …` WHOSE ELSE IS STILL BEING EMITTED.
//
// `ColumnarIlEmitter.EmitStatement` emits an `else if` chain with a loop rather than by recursing into
// each arm's else statement: an `else if` chain is a sibling list in the source (`NestingLimits`), and
// the emitter's statement frame is large enough that recursing once per arm overflowed a 64 MB stack at
// about 7,000 arms. Everything the recursive emission held in locals between emitting an arm's else
// branch and finishing that arm — the narrowing facts, the locals in scope, the merge label and what
// the then-branch proved — is parked here, and the arms are finished innermost first, exactly in the
// order the recursion returned.
class ColumnarIfChainFrame {
    ThenStatement: int
    ElseStatement: int
    ThenFacts: List<string>
    ElseFacts: List<string>
    ThenLeaves: bool
    ThenFallsThrough: bool
    ThenExitNarrowed: HashSet<string>
    BeforeElseLocals: HashSet<string>
    ElseNarrowed: List<string>
    EndLabel: Label

    constructor(ThenStatement: int, ElseStatement: int, ThenFacts: List<string>, ElseFacts: List<string>, ThenLeaves: bool, ThenFallsThrough: bool, ThenExitNarrowed: HashSet<string>, BeforeElseLocals: HashSet<string>, ElseNarrowed: List<string>, EndLabel: Label) {
        this.ThenStatement = ThenStatement
        this.ElseStatement = ElseStatement
        this.ThenFacts = ThenFacts
        this.ElseFacts = ElseFacts
        this.ThenLeaves = ThenLeaves
        this.ThenFallsThrough = ThenFallsThrough
        this.ThenExitNarrowed = ThenExitNarrowed
        this.BeforeElseLocals = BeforeElseLocals
        this.ElseNarrowed = ElseNarrowed
        this.EndLabel = EndLabel
    }
}
