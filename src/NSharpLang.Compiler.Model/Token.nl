namespace NSharpLang.Compiler

import System

// `Type`, `File` AND `Test` NAME NO KEYWORD. `file` was the file-private type modifier and the
// language does not have one any more; `test` has always been contextual; `type` is CONTEXTUAL, read
// by its text at the one production that expects it (`type Name = Underlying`, a top-level
// declaration head) and an ordinary identifier everywhere else — a member, a parameter, a local, a
// `for type in …` loop variable and the `type` of `x.type`. All three members stay because every
// ordinal ABOVE them is the columnar pipeline's token-kind currency (see ColumnarTokenKindFacts) and
// removing one would renumber them all. What makes each an ordinary identifier is that
// `Lexer.KeywordTextForType` has no arm for it — `Lexer.IsReservedKeyword` is defined as "that table
// answers", so a member with no arm is not reserved however the enum reads.
enum TokenType {
    Identifier,
    IntLiteral,
    FloatLiteral,
    CharLiteral,
    StringLiteral,
    TripleQuoteStringLiteral,
    InterpolatedRawStringLiteral,
    Func,
    Class,
    Struct,
    Interface,
    Duck,
    Union,
    Record,
    Enum,
    Namespace,
    Using,
    Import,
    Package,
    Let,
    Must,
    Const,
    Readonly,
    If,
    Else,
    For,
    Foreach,
    While,
    In,
    Return,
    Yield,
    Match,
    Switch,
    Case,
    Default,
    Break,
    Continue,
    Throw,
    Try,
    Catch,
    Finally,
    New,
    This,
    Base,
    True,
    False,
    Null,
    Is,
    As,
    Typeof,
    Nameof,
    Sizeof,
    Print,
    Where,
    When,
    AndKeyword,
    OrKeyword,
    NotKeyword,
    Virtual,
    Override,
    Abstract,
    Sealed,
    Partial,
    Static,
    Public,
    Private,
    Internal,
    Protected,
    Async,
    Await,
    Immutable,
    With,
    Type,
    Test,
    Assert,
    Operator,
    Required,
    Init,
    Ref,
    Out,
    Lock,
    File,
    Params,
    Checked,
    Unchecked,
    Implicit,
    Explicit,
    Newtype,
    Plus,
    Minus,
    Star,
    Slash,
    Percent,
    Assign,
    PlusAssign,
    MinusAssign,
    StarAssign,
    SlashAssign,
    Equal,
    NotEqual,
    Less,
    LessEqual,
    Greater,
    GreaterEqual,
    And,
    Or,
    Not,
    BitwiseAnd,
    BitwiseOr,
    BitwiseXor,
    BitwiseNot,
    LeftShift,
    RightShift,
    Increment,
    Decrement,
    Question,
    QuestionQuestion,
    QuestionQuestionAssign,
    QuestionDot,
    QuestionBracket,
    Arrow,
    ColonAssign,
    Colon,
    DoubleColon,
    Dot,
    DotDot,
    DotDotDot,
    LeftParen,
    RightParen,
    LeftBrace,
    RightBrace,
    LeftBracket,
    RightBracket,
    Semicolon,
    Comma,
    Eof,
    Newline,
    Unknown,
    PreprocessorDirective,
    Comment,
    MultiLineComment,
    XmlDocComment,
    Lifetime,
    Alloc,
    Allow,
    Stackalloc,
    Unsafe,
    Scoped,
    // The remaining compound assignments, appended so every earlier token keeps its ordinal.
    PercentAssign,
    BitwiseAndAssign,
    BitwiseOrAssign,
    BitwiseXorAssign,
    LeftShiftAssign,
    RightShiftAssign
}

class Token {
    typeValue: TokenType
    valueText: string
    lineValue: int
    columnValue: int
    fileNameValue: string?
    isTerminatedValue: bool
    spellingValue: string?

    Type: TokenType => typeValue
    Value: string => valueText
    Line: int => lineValue
    Column: int => columnValue
    FileName: string? => fileNameValue
    IsTerminated: bool => isTerminatedValue

    // THE TOKEN'S SOURCE SPELLING, CARRIED ONLY WHEN IT DIFFERS FROM `Value`, AND NULL OTHERWISE.
    //
    // Exactly one token kind has one: a numeric literal written with digit separators. `ReadNumber`
    // drops every `_` so that the value it hands on is a numeral the BCL's `Parse` accepts, and that
    // is the right value — but it is not what the author typed, and a formatter that writes the value
    // back turns `2_147_483_647` into `2147483647` in the user's file.
    //
    // NULL IS THE POINT, NOT A PLACEHOLDER. An ordinary numeral, an identifier and every keyword
    // leave this null and allocate nothing for it, so the lexer's hot path is unchanged; only the
    // separator branch pays for a second string, and only the formatter ever reads it.
    Spelling: string? => spellingValue

    constructor(Type: TokenType, Value: string, Line: int, Column: int, FileName: string?) {
        typeValue = Type
        valueText = Value
        lineValue = Line
        columnValue = Column
        fileNameValue = FileName
        isTerminatedValue = true
        spellingValue = null
    }

    constructor(Type: TokenType, Value: string, Line: int, Column: int, FileName: string? = null, IsTerminated: bool = true, Spelling: string? = null) {
        typeValue = Type
        valueText = Value
        lineValue = Line
        columnValue = Column
        fileNameValue = FileName
        isTerminatedValue = IsTerminated
        spellingValue = Spelling
    }

    override func ToString(): string {
        fileText := fileNameValue
        if fileText == null {
            fileText = "?"
        }

        typeText := Enum.GetName(typeof(TokenType), Convert.ToInt32(typeValue))
        if typeText == null {
            typeText = Convert.ToInt32(typeValue).ToString()
        }

        return typeText + " '" + valueText + "' at " + fileText + ":" + lineValue.ToString() + ":" + columnValue.ToString()
    }

    override func Equals(value: object): bool {
        other := value as Token
        if other == null {
            return false
        }

        return typeValue == other.Type && valueText == other.Value && lineValue == other.Line && columnValue == other.Column && fileNameValue == other.FileName && isTerminatedValue == other.IsTerminated
    }

    override func GetHashCode(): int {
        hash := 17
        hash = hash * 23 + Convert.ToInt32(typeValue)
        if valueText != null {
            hash = hash * 23 + valueText.GetHashCode()
        }
        hash = hash * 23 + lineValue
        hash = hash * 23 + columnValue
        if fileNameValue != null {
            hash = hash * 23 + fileNameValue.GetHashCode()
        }
        if isTerminatedValue {
            hash = hash * 23 + 1
        }
        return hash
    }
}

class CommentTrivia {
    lineValue: int
    columnValue: int
    textValue: string
    isMultiLineValue: bool

    Line: int => lineValue
    Column: int => columnValue
    Text: string => textValue
    IsMultiLine: bool => isMultiLineValue

    constructor(Line: int, Column: int, Text: string, IsMultiLine: bool) {
        lineValue = Line
        columnValue = Column
        textValue = Text
        isMultiLineValue = IsMultiLine
    }

    override func Equals(value: object): bool {
        other := value as CommentTrivia
        if other == null {
            return false
        }

        return lineValue == other.Line && columnValue == other.Column && textValue == other.Text && isMultiLineValue == other.IsMultiLine
    }

    override func GetHashCode(): int {
        hash := 17
        hash = hash * 23 + lineValue
        hash = hash * 23 + columnValue
        if textValue != null {
            hash = hash * 23 + textValue.GetHashCode()
        }
        if isMultiLineValue {
            hash = hash * 23 + 1
        }
        return hash
    }
}
