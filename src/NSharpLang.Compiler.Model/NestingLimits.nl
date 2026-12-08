namespace NSharpLang.Compiler

// The recovering parser reports NL111 when source exceeds MaxDepth. Blocks, nested bodies,
// expressions, types and patterns share the counter. Sibling lists and else-if arms do not
// accumulate depth. See website/docs/errors/NL111.md for the source-level rules.
class NestingLimits {
    static MaxDepth: int => 512

    // Columnar kernels and planners count recursion frames, including the precedence ladder
    // and repeated dispatch through wrappers. Allow multiple frames per source level.
    static DescentCeiling: int => 16 * MaxDepth
}
