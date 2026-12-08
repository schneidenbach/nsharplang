namespace NSharpLang.Compiler

import System

class ParserLiteralFacts {
    static func IsCompleteStringLiteral(value: string): bool {
        if StartsWithInterpolatedString(value) {
            return HasUnescapedClosingQuote(value, 1)
        }

        if value.Length > 0 && value[0] == '"' {
            return HasUnescapedClosingQuote(value, 0)
        }

        return true
    }

    static func IsCompleteCharLiteral(value: string): bool {
        if value.Length < 3 || value[0] != '\'' || value[value.Length - 1] != '\'' {
            return false
        }

        bodyLength := value.Length - 2
        if bodyLength == 1 {
            return true
        }

        return bodyLength == 2 && value[1] == '\\'
    }

    static func FindFormatSpecifierColon(expression: string): int {
        parenDepth := 0
        bracketDepth := 0
        braceDepth := 0
        ternaryDepth := 0
        inString := false

        index := 0
        while index < expression.Length {
            ch := expression[index]

            if inString {
                if ch == '\\' && index + 1 < expression.Length {
                    index = index + 2
                    continue
                }

                if ch == '"' {
                    inString = false
                }

                index = index + 1
                continue
            }

            if ch == '"' {
                inString = true
            } else if ch == '(' {
                parenDepth = parenDepth + 1
            } else if ch == ')' {
                parenDepth = parenDepth - 1
            } else if ch == '[' {
                bracketDepth = bracketDepth + 1
            } else if ch == ']' {
                bracketDepth = bracketDepth - 1
            } else if ch == '{' {
                braceDepth = braceDepth + 1
            } else if ch == '}' {
                braceDepth = braceDepth - 1
            } else if ch == '?' {
                if IsAtFormatDepth(parenDepth, bracketDepth, braceDepth) {
                    next := '\0'
                    if index + 1 < expression.Length {
                        next = expression[index + 1]
                    }

                    if next == '?' {
                        index = index + 1
                    } else if next != '.' && next != '[' {
                        ternaryDepth = ternaryDepth + 1
                    }
                }
            } else if ch == ':' {
                if IsAtFormatDepth(parenDepth, bracketDepth, braceDepth) {
                    if ternaryDepth > 0 {
                        ternaryDepth = ternaryDepth - 1
                    } else {
                        return index
                    }
                }
            }

            index = index + 1
        }

        return -1
    }

    // THE ALIGNMENT CLAUSE OF AN INTERPOLATION HOLE, `{expr,width}` (the format clause already split
    // off). It is the first comma outside every bracket and string literal, and only when what follows
    // it is an optionally signed integer: that is the whole grammar of an alignment, so a comma that is
    // part of the expression itself (a generic argument list such as `Pair<int, string>`) is never
    // mistaken for one. Answers the comma's index, or -1.
    static func FindAlignmentComma(expression: string): int {
        parenDepth := 0
        bracketDepth := 0
        braceDepth := 0
        inString := false
        inChar := false

        index := 0
        while index < expression.Length {
            ch := expression[index]
            if inString || inChar {
                if ch == '\\' && index + 1 < expression.Length {
                    index = index + 2
                    continue
                }

                if (inString && ch == '"') || (inChar && ch == '\'') {
                    inString = false
                    inChar = false
                }

                index = index + 1
                continue
            }

            if ch == '"' {
                inString = true
            } else if ch == '\'' {
                inChar = true
            } else if ch == '(' {
                parenDepth = parenDepth + 1
            } else if ch == ')' {
                parenDepth = parenDepth - 1
            } else if ch == '[' {
                bracketDepth = bracketDepth + 1
            } else if ch == ']' {
                bracketDepth = bracketDepth - 1
            } else if ch == '{' {
                braceDepth = braceDepth + 1
            } else if ch == '}' {
                braceDepth = braceDepth - 1
            } else if ch == ',' && IsAtFormatDepth(parenDepth, bracketDepth, braceDepth) {
                if IsAlignmentText(expression.Substring(index + 1)) {
                    return index
                }

                return -1
            }

            index = index + 1
        }

        return -1
    }

    // `-8`, `8`, `+ 8`: an optional sign and decimal digits, surrounding whitespace allowed.
    static func IsAlignmentText(text: string): bool {
        trimmed := text.Trim()
        start := 0
        if trimmed.Length > 0 && (trimmed[0] == '-' || trimmed[0] == '+') {
            start = 1
            while start < trimmed.Length && Char.IsWhiteSpace(trimmed[start]) {
                start = start + 1
            }
        }

        if start >= trimmed.Length {
            return false
        }

        index := start
        while index < trimmed.Length {
            if trimmed[index] < '0' || trimmed[index] > '9' {
                return false
            }

            index = index + 1
        }

        return true
    }

    // The alignment as a number, the whitespace between sign and digits removed. Only called on text
    // `IsAlignmentText` admitted.
    static func AlignmentValue(text: string): int {
        return Int32.Parse(text.Replace(" ", "").Replace("\t", "").Trim(), System.Globalization.CultureInfo.InvariantCulture)
    }

    static func StartsWithInterpolatedString(value: string): bool {
        return value.Length >= 2 && value[0] == '$' && value[1] == '"'
    }

    static func HasUnescapedClosingQuote(value: string, openingQuoteIndex: int): bool {
        if value.Length <= openingQuoteIndex + 1 || value[value.Length - 1] != '"' {
            return false
        }

        backslashCount := 0
        index := value.Length - 2
        while index > openingQuoteIndex && value[index] == '\\' {
            backslashCount = backslashCount + 1
            index = index - 1
        }

        return backslashCount % 2 == 0
    }

    static func IsAtFormatDepth(parenDepth: int, bracketDepth: int, braceDepth: int): bool {
        return parenDepth == 0 && bracketDepth == 0 && braceDepth == 0
    }
}
