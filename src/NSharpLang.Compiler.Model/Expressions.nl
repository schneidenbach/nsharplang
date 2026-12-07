namespace NSharpLang.Compiler.Ast

import System.Collections.Generic


// Base class for all AST nodes
class AstNode {
    Line: int
    Column: int
    // Last source line the node covers. The recovery parser stamps it from the final consumed
    // token of each statement/declaration; it defaults to Line so single-line nodes and nodes
    // from paths that never stamp it stay well-formed. The formatter's blank-line preservation
    // depends on it: gaps are measured from a node's END, not its start.
    EndLine: int

    constructor(Line: int, Column: int) {
        this.Line = Line
        this.Column = Column
        this.EndLine = Line
    }
}

// Base class for all expressions
class Expression: AstNode {
    constructor(Line: int, Column: int): base(Line, Column) {
    }
}

// Literals
// The two numeric literals. `Value` is the numeral every consumer parses; `Spelling` is what the
// author wrote, carried only when digit separators make the two differ, and read only by the
// formatter. Both default to the value-is-the-spelling case, so a hand-built tree is unaffected.
class IntLiteralExpression: Expression {
    Value: string
    Spelling: string?

    constructor(Value: string, Line: int, Column: int, Spelling: string? = null): base(Line, Column) {
        this.Value = Value
        this.Spelling = Spelling
    }
}

class FloatLiteralExpression: Expression {
    Value: string
    Spelling: string?

    constructor(Value: string, Line: int, Column: int, Spelling: string? = null): base(Line, Column) {
        this.Value = Value
        this.Spelling = Spelling
    }
}

class CharLiteralExpression: Expression {
    Value: string

    constructor(Value: string, Line: int, Column: int): base(Line, Column) {
        this.Value = Value
    }
}

// A string literal, held as its SOURCE SPELLING rather than as its decoded text — and the two
// spellings do not agree about their own delimiters, which is why `IsRaw` has to exist.
//
// `Lexer.ReadString` APPENDS the quotes it consumes, so an ordinary literal's `Value` is `"…"` (or
// `$"…"`), escapes and all. `Lexer.ReadTripleQuoteString` ADVANCES PAST both `"""` delimiters
// without appending either, so a raw literal's `Value` is the bare content — its leading newline,
// every interior line's indentation and the indentation before the closing delimiter, and nothing
// else. Nothing in the value distinguishes the two, and the difference is not cosmetic: a consumer
// that writes a raw literal's `Value` back out writes an IDENTIFIER where the author wrote a
// string, which is silent data loss rather than a diagnostic.
//
// It defaults to false so that every hand-built tree — the analyzer's, the linter's and the
// formatter's contracts alike — keeps the meaning it had, exactly as `InterpolatedStringExpression`
// carries the same flag for the same reason.
class StringLiteralExpression: Expression {
    Value: string
    IsRaw: bool

    constructor(Value: string, Line: int, Column: int, IsRaw: bool = false): base(Line, Column) {
        this.Value = Value
        this.IsRaw = IsRaw
    }
}

// Interpolated string: $"Hello, {name}!"
// Decomposed into text segments and expression holes for proper semantic analysis.
class InterpolatedStringExpression: Expression {
    Parts: List<InterpolatedStringPart>
    IsRaw: bool

    constructor(Parts: List<InterpolatedStringPart>, Line: int, Column: int, IsRaw: bool = false): base(Line, Column) {
        this.Parts = Parts
        this.IsRaw = IsRaw
    }
}

class InterpolatedStringPart: AstNode {
    constructor(Line: int, Column: int): base(Line, Column) {
    }
}

// Literal text segment in an interpolated string
class InterpolatedStringText: InterpolatedStringPart {
    Text: string

    constructor(Text: string, Line: int, Column: int): base(Line, Column) {
        this.Text = Text
    }
}

// Expression hole in an interpolated string: {expr}, {expr:format}, {expr,alignment} or
// {expr,alignment:format}. The alignment is kept as written (an optionally signed integer).
class InterpolatedStringHole: InterpolatedStringPart {
    Expression: Expression
    FormatClause: string?
    AlignmentClause: string?

    constructor(Expression: Expression, FormatClause: string?, Line: int, Column: int, AlignmentClause: string? = null): base(Line, Column) {
        this.Expression = Expression
        this.FormatClause = FormatClause
        this.AlignmentClause = AlignmentClause
    }
}

class BoolLiteralExpression: Expression {
    Value: bool

    constructor(Value: bool, Line: int, Column: int): base(Line, Column) {
        this.Value = Value
    }
}

class NullLiteralExpression: Expression {
    constructor(Line: int, Column: int): base(Line, Column) {
    }
}

// Identifier
class IdentifierExpression: Expression {
    Name: string

    constructor(Name: string, Line: int, Column: int): base(Line, Column) {
        this.Name = Name
    }
}

// Range expression (supports open-ended ranges: ..end, start.., start..end, ..)
class RangeExpression: Expression {
    Start: Expression?
    End: Expression?

    constructor(Start: Expression?, End: Expression?, Line: int, Column: int): base(Line, Column) {
        this.Start = Start
        this.End = End
    }
}

// Binary operations
class BinaryExpression: Expression {
    Left: Expression
    Operator: BinaryOperator
    Right: Expression

    constructor(Left: Expression, Operator: BinaryOperator, Right: Expression, Line: int, Column: int): base(Line, Column) {
        this.Left = Left
        this.Operator = Operator
        this.Right = Right
    }
}

// Unary operations
class UnaryExpression: Expression {
    Operator: UnaryOperator
    Operand: Expression

    constructor(Operator: UnaryOperator, Operand: Expression, Line: int, Column: int): base(Line, Column) {
        this.Operator = Operator
        this.Operand = Operand
    }
}

// Explicit nullable unwrap: must value
class MustExpression: Expression {
    Expression: Expression

    constructor(Expression: Expression, Line: int, Column: int): base(Line, Column) {
        this.Expression = Expression
    }
}

// Member access
class MemberAccessExpression: Expression {
    Object: Expression
    MemberName: string
    IsNullConditional: bool

    constructor(Object: Expression, MemberName: string, IsNullConditional: bool, Line: int, Column: int): base(Line, Column) {
        this.Object = Object
        this.MemberName = MemberName
        this.IsNullConditional = IsNullConditional
    }
}

// Index access
class IndexAccessExpression: Expression {
    Object: Expression
    Index: Expression
    IsNullConditional: bool

    constructor(Object: Expression, Index: Expression, IsNullConditional: bool, Line: int, Column: int): base(Line, Column) {
        this.Object = Object
        this.Index = Index
        this.IsNullConditional = IsNullConditional
    }
}

// Function call
class CallExpression: Expression {
    Callee: Expression
    Arguments: List<Argument>
    TypeArguments: List<TypeReference>?
    IsResultFactory: bool?

    constructor(Callee: Expression, Arguments: List<Argument>, TypeArguments: List<TypeReference>?, Line: int, Column: int): base(Line, Column) {
        this.Callee = Callee
        this.Arguments = Arguments
        this.TypeArguments = TypeArguments
    }
}

class Argument {
    Name: string?
    Value: Expression
    Modifier: ArgumentModifier

    constructor(Name: string?, Value: Expression, Modifier: ArgumentModifier = ArgumentModifier.None) {
        this.Name = Name
        this.Value = Value
        this.Modifier = Modifier
    }
}

// Assignment
class AssignmentExpression: Expression {
    Target: Expression
    Operator: AssignmentOperator
    Value: Expression

    constructor(Target: Expression, Operator: AssignmentOperator, Value: Expression, Line: int, Column: int): base(Line, Column) {
        this.Target = Target
        this.Operator = Operator
        this.Value = Value
    }
}

// Lambda expression
// A lambda literal. `IsAsync` is the `async` keyword written in front of it: the body's value is then
// what the target delegate's TASK-LIKE return wraps, exactly as an `async func`'s declared return is
// wrapped, and an exception the body raises lands on that task instead of on the caller.
class LambdaExpression: Expression {
    Parameters: List<Parameter>
    ExpressionBody: Expression?
    BlockBody: BlockStatement?
    IsAsync: bool

    constructor(Parameters: List<Parameter>, ExpressionBody: Expression?, BlockBody: BlockStatement?, Line: int, Column: int, IsAsync: bool = false): base(Line, Column) {
        this.Parameters = Parameters
        this.ExpressionBody = ExpressionBody
        this.BlockBody = BlockBody
        this.IsAsync = IsAsync
    }
}

// Event subscription: `on target.Event (sender, args) => { ... }`.
//
// THE HANDLER IS AN ORDINARY EXPRESSION, not a lambda node. An inline lambda is the common spelling,
// but C#'s `x.E += handler` has to map onto something, and the thing it maps onto is a DELEGATE VALUE
// in handler position — a local, a field, a call result, a method group. Typing this slot as
// `LambdaExpression` made every one of those a parse error, so the slot is as wide as the rule: any
// expression of the event's delegate type. The analyzer checks the type; the parser does not guess.
class OnSubscriptionExpression: Expression {
    Target: Expression
    Handler: Expression

    constructor(Target: Expression, Handler: Expression, Line: int, Column: int): base(Line, Column) {
        this.Target = Target
        this.Handler = Handler
    }
}

// Ternary (conditional) expression
class TernaryExpression: Expression {
    Condition: Expression
    ThenExpression: Expression
    ElseExpression: Expression

    constructor(Condition: Expression, ThenExpression: Expression, ElseExpression: Expression, Line: int, Column: int): base(Line, Column) {
        this.Condition = Condition
        this.ThenExpression = ThenExpression
        this.ElseExpression = ElseExpression
    }
}

// Array literal
class ArrayLiteralExpression: Expression {
    Elements: List<Expression>
    IsImmutable: bool

    constructor(Elements: List<Expression>, IsImmutable: bool, Line: int, Column: int): base(Line, Column) {
        this.Elements = Elements
        this.IsImmutable = IsImmutable
    }
}

// Tuple expression
class TupleExpression: Expression {
    Elements: List<TupleElement>

    constructor(Elements: List<TupleElement>, Line: int, Column: int): base(Line, Column) {
        this.Elements = Elements
    }
}

class TupleElement {
    Name: string?
    Value: Expression

    constructor(Name: string?, Value: Expression) {
        this.Name = Name
        this.Value = Value
    }
}

// Object initializer (for new expressions)
class ObjectInitializerExpression: Expression {
    Properties: List<PropertyInitializer>

    constructor(Properties: List<PropertyInitializer>, Line: int, Column: int): base(Line, Column) {
        this.Properties = Properties
    }
}

// Property or indexer initializer
class PropertyInitializer {
    Name: string?
    IndexExpression: Expression?
    Value: Expression
    NameLine: int
    NameColumn: int

    IsIndexerInitializer: bool => IndexExpression != null

    constructor(Name: string?, IndexExpression: Expression?, Value: Expression, NameLine: int = 0, NameColumn: int = 0) {
        this.Name = Name
        this.IndexExpression = IndexExpression
        this.Value = Value
        this.NameLine = NameLine
        this.NameColumn = NameColumn
    }
}

// New expression
class NewExpression: Expression {
    Type: TypeReference?
    ConstructorArguments: List<Argument>
    Initializer: ObjectInitializerExpression?
    ArrayLengthExpression: Expression?
    // Whether an argument list was WRITTEN, empty or not. It is what separates the target-typed
    // `new() { X: 1 }` from the anonymous object `new { X: 1 }`, whose trees are otherwise identical.
    HasArgumentList: bool

    constructor(Type: TypeReference?, ConstructorArguments: List<Argument>, Initializer: ObjectInitializerExpression?, Line: int, Column: int, ArrayLengthExpression: Expression? = null): base(Line, Column) {
        this.Type = Type
        this.ConstructorArguments = ConstructorArguments
        this.Initializer = Initializer
        this.ArrayLengthExpression = ArrayLengthExpression
    }
}

// Explicit systems allocation marker: alloc new Foo(), alloc [1, 2], alloc $"..."
class AllocExpression: Expression {
    Expression: Expression

    constructor(Expression: Expression, Line: int, Column: int): base(Line, Column) {
        this.Expression = Expression
    }
}

// Safe systems stack allocation: stackalloc byte[64] -> Span<byte>.
class StackAllocExpression: Expression {
    ElementType: TypeReference
    LengthExpression: Expression

    constructor(ElementType: TypeReference, LengthExpression: Expression, Line: int, Column: int): base(Line, Column) {
        this.ElementType = ElementType
        this.LengthExpression = LengthExpression
    }
}

// Type casting
class CastExpression: Expression {
    Expression: Expression
    TargetType: TypeReference
    Kind: CastKind

    constructor(Expression: Expression, TargetType: TypeReference, Kind: CastKind, Line: int, Column: int): base(Line, Column) {
        this.Expression = Expression
        this.TargetType = TargetType
        this.Kind = Kind
    }
}

// Type checking
class IsExpression: Expression {
    Expression: Expression
    Type: TypeReference
    VariableName: string?

    constructor(Expression: Expression, Type: TypeReference, VariableName: string?, Line: int, Column: int): base(Line, Column) {
        this.Expression = Expression
        this.Type = Type
        this.VariableName = VariableName
    }
}

// Match expression
class MatchExpression: Expression {
    Value: Expression
    Cases: List<MatchCase>
    IsExhaustive: bool

    constructor(Value: Expression, Cases: List<MatchCase>, Line: int, Column: int): base(Line, Column) {
        this.Value = Value
        this.Cases = Cases
    }
}

class MatchCase {
    Pattern: Pattern
    Guard: Expression?
    Expression: Expression

    constructor(Pattern: Pattern, Guard: Expression?, Expression: Expression) {
        this.Pattern = Pattern
        this.Guard = Guard
        this.Expression = Expression
    }
}

// Pattern base class
class Pattern {
    Line: int
    Column: int

    constructor(Line: int, Column: int) {
        this.Line = Line
        this.Column = Column
    }
}

class IdentifierPattern: Pattern {
    Name: string

    constructor(Name: string, Line: int, Column: int): base(Line, Column) {
        this.Name = Name
    }
}

class LiteralPattern: Pattern {
    Literal: Expression

    constructor(Literal: Expression, Line: int, Column: int): base(Line, Column) {
        this.Literal = Literal
    }
}

class UnionCasePattern: Pattern {
    CaseName: string
    Properties: List<PropertyPattern>?

    constructor(CaseName: string, Properties: List<PropertyPattern>?, Line: int, Column: int): base(Line, Column) {
        this.CaseName = CaseName
        this.Properties = Properties
    }
}

// Property pattern for nested property matching
class PropertyPattern {
    Name: string
    Pattern: Pattern?
    BindingName: string?
    Line: int
    Column: int

    constructor(Name: string, Pattern: Pattern?, BindingName: string?, Line: int = 0, Column: int = 0) {
        this.Name = Name
        this.Pattern = Pattern
        this.BindingName = BindingName
        this.Line = Line
        this.Column = Column
    }
}

// Relational pattern (< value, >= value, etc.)
class RelationalPattern: Pattern {
    Operator: string
    Value: Expression

    constructor(Operator: string, Value: Expression, Line: int, Column: int): base(Line, Column) {
        this.Operator = Operator
        this.Value = Value
    }
}

// Logical patterns (and, or, not)
class AndPattern: Pattern {
    Left: Pattern
    Right: Pattern

    constructor(Left: Pattern, Right: Pattern, Line: int, Column: int): base(Line, Column) {
        this.Left = Left
        this.Right = Right
    }
}

class OrPattern: Pattern {
    Left: Pattern
    Right: Pattern

    constructor(Left: Pattern, Right: Pattern, Line: int, Column: int): base(Line, Column) {
        this.Left = Left
        this.Right = Right
    }
}

class NotPattern: Pattern {
    Pattern: Pattern

    constructor(Pattern: Pattern, Line: int, Column: int): base(Line, Column) {
        this.Pattern = Pattern
    }
}

// Positional pattern for tuples/deconstructable types
class PositionalPattern: Pattern {
    Patterns: List<Pattern>

    constructor(Patterns: List<Pattern>, Line: int, Column: int): base(Line, Column) {
        this.Patterns = Patterns
    }
}

// Object property pattern for matching arbitrary types (not just unions)
class ObjectPattern: Pattern {
    Properties: List<PropertyPattern>

    constructor(Properties: List<PropertyPattern>, Line: int, Column: int): base(Line, Column) {
        this.Properties = Properties
    }
}

// List pattern for array/list pattern matching (C# 11)
class ListPattern: Pattern {
    Elements: List<Pattern>

    constructor(Elements: List<Pattern>, Line: int, Column: int): base(Line, Column) {
        this.Elements = Elements
    }
}

// Slice pattern for capturing remaining elements in list patterns
class SlicePattern: Pattern {
    BindingName: string?

    constructor(BindingName: string?, Line: int, Column: int): base(Line, Column) {
        this.BindingName = BindingName
    }
}

// Type pattern for type checking and variable binding in match expressions
class TypePattern: Pattern {
    Type: TypeReference
    BindingName: string?

    constructor(Type: TypeReference, BindingName: string?, Line: int, Column: int): base(Line, Column) {
        this.Type = Type
        this.BindingName = BindingName
    }
}

// Spread expression (for arrays and function calls)
class SpreadExpression: Expression {
    Expression: Expression

    constructor(Expression: Expression, Line: int, Column: int): base(Line, Column) {
        this.Expression = Expression
    }
}

// With expression (for records)
class WithExpression: Expression {
    Target: Expression
    Properties: List<PropertyInitializer>

    constructor(Target: Expression, Properties: List<PropertyInitializer>, Line: int, Column: int): base(Line, Column) {
        this.Target = Target
        this.Properties = Properties
    }
}

// Await expression
class AwaitExpression: Expression {
    Expression: Expression

    constructor(Expression: Expression, Line: int, Column: int): base(Line, Column) {
        this.Expression = Expression
    }
}

// Throw expression
class ThrowExpression: Expression {
    Expression: Expression

    constructor(Expression: Expression, Line: int, Column: int): base(Line, Column) {
        this.Expression = Expression
    }
}

// A CONSTRUCTED GENERIC TYPE used as an expression receiver: the `Vector<int>` of
// `Vector<int>.Count`, the `Box<int>` of `Box<int>.Create(42)`. The parser builds this only when the
// `<` after a name (or a dotted name) opens a well-formed type-argument list closed by a `>` that is
// followed DIRECTLY by a `.`; anything else stays a comparison chain. Line/Column anchor on the type
// NAME, so a diagnostic or a hover over the receiver underlines what the developer wrote.
class GenericTypeExpression: Expression {
    Type: GenericTypeReference

    constructor(Type: GenericTypeReference, Line: int, Column: int): base(Line, Column) {
        this.Type = Type
    }
}

// Typeof expression
class TypeOfExpression: Expression {
    Type: TypeReference

    constructor(Type: TypeReference, Line: int, Column: int): base(Line, Column) {
        this.Type = Type
    }
}

// Nameof expression
class NameofExpression: Expression {
    Target: Expression

    constructor(Target: Expression, Line: int, Column: int): base(Line, Column) {
        this.Target = Target
    }
}

// Sizeof expression
class SizeOfExpression: Expression {
    Type: TypeReference

    constructor(Type: TypeReference, Line: int, Column: int): base(Line, Column) {
        this.Type = Type
    }
}

// Checked expression - throws on arithmetic overflow
class CheckedExpression: Expression {
    Expression: Expression

    constructor(Expression: Expression, Line: int, Column: int): base(Line, Column) {
        this.Expression = Expression
    }
}

// Unchecked expression - wraps on arithmetic overflow
class UncheckedExpression: Expression {
    Expression: Expression

    constructor(Expression: Expression, Line: int, Column: int): base(Line, Column) {
        this.Expression = Expression
    }
}

// This expression
class ThisExpression: Expression {
    constructor(Line: int, Column: int): base(Line, Column) {
    }
}

// Base expression
class BaseExpression: Expression {
    constructor(Line: int, Column: int): base(Line, Column) {
    }
}

// Default expression: target-typed default value for any type
class DefaultExpression: Expression {
    constructor(Line: int, Column: int): base(Line, Column) {
    }
}

// Parenthesized expression: (expr)
class ParenthesizedExpression: Expression {
    Inner: Expression

    constructor(Inner: Expression, Line: int, Column: int): base(Line, Column) {
        this.Inner = Inner
    }
}
