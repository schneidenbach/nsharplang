namespace NSharpLang.Compiler.Columnar

import System
import System.Collections.Generic
import System.Text

class ColumnarInterpolationPart {
    IsHole: bool
    Text: string
    Format: string?
    // The hole's `,alignment` clause as written (an optionally signed integer), or null.
    Alignment: string?
    // A hole's expression start in the literal, or -1 for text.
    SourceOffset: int
}

class ColumnarInterpolationSplitter {
    static func TrySplit(literal: string, parts: List<ColumnarInterpolationPart>): bool {
        capacity := literal.Length + 1
        kinds := new int[](capacity)
        texts := new string[](capacity)
        formats := new string[](capacity)
        formatFlags := new int[](capacity)
        sourceOffsets := new int[](capacity)

        count := ColumnarInterpolatedStringParts(literal, kinds, texts, formats, formatFlags, sourceOffsets)
        if count < 0 {
            return false
        }

        i := 0
        while i < count {
            part := new ColumnarInterpolationPart {
                IsHole: kinds[i] == 1,
                Text: texts[i],
                Format: formats[i],
                SourceOffset: sourceOffsets[i]
            }

            if formatFlags[i] == 0 {
                part.Format = null
            }

            // THE ALIGNMENT IS SPLIT OFF THE EXPRESSION BY THE PARSER'S OWN RULE, so `check` and
            // `build` agree about which comma is one.
            if part.IsHole {
                alignmentComma := ParserLiteralFacts.FindAlignmentComma(part.Text)
                if alignmentComma >= 0 {
                    part.Alignment = part.Text.Substring(alignmentComma + 1).Trim()
                    part.Text = part.Text.Substring(0, alignmentComma)
                }
            }

            parts.Add(part)
            i = i + 1
        }

        return true
    }

    static func ColumnarInterpolatedStringParts(literal: string, outKinds: int[], outTexts: string[], outFormats: string[], outFormatFlags: int[], outSourceOffsets: int[]): int {
        if literal.Length < 3 {
            return -1
        }

        if literal[0] != '$' {
            return -1
        }

        partCount := 0
        text := new StringBuilder(literal.Length)
        i := 2
        end := literal.Length - 1
        isRaw := false
        if literal.Length >= 7 && literal[1] == '"' && literal[2] == '"' && literal[3] == '"' && literal[literal.Length - 1] == '"' && literal[literal.Length - 2] == '"' && literal[literal.Length - 3] == '"' {
            i = 4
            end = literal.Length - 3
            isRaw = true
        } else {
            if literal[1] != '"' {
                return -1
            }

            if literal[literal.Length - 1] != '"' {
                return -1
            }
        }

        while i < end {
            c := literal[i]
            if c == '\\' {
                if i + 1 < end {
                    text.Append(c)
                    text.Append(literal[i + 1])
                    i = i + 2
                    continue
                }
            }

            if c == '{' {
                if i + 1 < end {
                    if literal[i + 1] == '{' {
                        text.Append('{')
                        i = i + 2
                        continue
                    }
                }

                close := FindColumnarInterpolatedStringClose(literal, i + 1, end)

                // Raw-string parity with ParseInterpolatedString's `{`-literal heuristic: in a `$"""…"""`
                // literal a `{` with no closing `}`, or whose brace group spans lines (the outer braces of
                // an embedded JSON object), is literal TEXT, not a hole.
                if isRaw && (close < 0 || ColumnarInterpolatedStringRangeSpansLine(literal, i + 1, close)) {
                    text.Append('{')
                    i = i + 1
                    continue
                }

                if close < 0 {
                    return -1
                }

                if close >= end {
                    return -1
                }

                contentStart := i + 1
                contentLength := close - i - 1
                // THE FORMAT CLAUSE STARTS AT THE COLON THE PARSER SAYS STARTS IT: outside every
                // bracket and string, and not the `:` of a conditional (`{a ? b : c}`).
                colon := -1
                contentColon := ParserLiteralFacts.FindFormatSpecifierColon(literal.Substring(contentStart, contentLength))
                if contentColon >= 0 {
                    colon = contentStart + contentColon
                }
                exprStart := contentStart
                exprLength := contentLength
                formatStart := 0
                formatLength := 0
                hasFormat := 0

                if colon >= 0 {
                    exprLength = colon - contentStart
                    formatStart = colon + 1
                    formatLength = close - formatStart
                    hasFormat = 1
                    if formatLength == 0 {
                        return -1
                    }

                    if ColumnarInterpolatedStringFormatHasBoundaryChars(literal, formatStart, formatLength) {
                        return -1
                    }
                }

                // WHAT THE HOLE'S EXPRESSION IS, IS THE EXPRESSION PARSER'S QUESTION. The splitter only
                // finds where each hole begins and ends; the emitter parses the text through the same
                // expression kernels a body uses, so any expression valid outside a string is valid
                // inside one.
                if literal.Substring(exprStart, exprLength).Trim().Length == 0 {
                    return -1
                }

                if text.Length > 0 {
                    partCount = EmitColumnarInterpolatedStringPart(outKinds, outTexts, outFormats, outFormatFlags, outSourceOffsets, partCount, 0, text.ToString(), "", 0, -1)
                    if partCount < 0 {
                        return -1
                    }

                    text = new StringBuilder(literal.Length)
                }

                formatText := ""
                if hasFormat != 0 {
                    formatText = literal.Substring(formatStart, formatLength)
                }

                partCount = EmitColumnarInterpolatedStringPart(outKinds, outTexts, outFormats, outFormatFlags, outSourceOffsets, partCount, 1, literal.Substring(exprStart, exprLength), formatText, hasFormat, exprStart)
                if partCount < 0 {
                    return -1
                }

                i = close + 1
                continue
            }

            if c == '}' {
                if i + 1 < end {
                    if literal[i + 1] == '}' {
                        text.Append('}')
                        i = i + 2
                        continue
                    }
                }

                // Raw-string parity with ParseInterpolatedString: a lone `}` in a `$"""…"""` literal is
                // literal TEXT (the closing brace of an embedded JSON object), not a malformed escape.
                if isRaw {
                    text.Append('}')
                    i = i + 1
                    continue
                }

                return -1
            }

            text.Append(c)
            i = i + 1
        }

        if text.Length > 0 {
            partCount = EmitColumnarInterpolatedStringPart(outKinds, outTexts, outFormats, outFormatFlags, outSourceOffsets, partCount, 0, text.ToString(), "", 0, -1)
            if partCount < 0 {
                return -1
            }
        }

        return partCount
    }

    static func EmitColumnarInterpolatedStringPart(outKinds: int[], outTexts: string[], outFormats: string[], outFormatFlags: int[], outSourceOffsets: int[], partCount: int, kind: int, text: string, format: string, hasFormat: int, sourceOffset: int): int {
        if partCount < 0 {
            return -1
        }

        if partCount >= outKinds.Length {
            return -1
        }

        if partCount >= outTexts.Length {
            return -1
        }

        if partCount >= outFormats.Length {
            return -1
        }

        if partCount >= outFormatFlags.Length {
            return -1
        }

        if partCount >= outSourceOffsets.Length {
            return -1
        }

        outKinds[partCount] = kind
        outTexts[partCount] = text
        outFormats[partCount] = format
        outFormatFlags[partCount] = hasFormat
        outSourceOffsets[partCount] = sourceOffset
        return partCount + 1
    }

    // THE END OF A STRING LITERAL WRITTEN INSIDE A HOLE. `start` is the index of its opening quote
    // and the answer is the index just PAST the closing quote, or -1 when nothing closes it before
    // `end`. A backslash escape consumes the character after it, so `"\""` is one literal and not
    // two -- which is the whole reason this cannot be a search for the next quote.
    //
    // Every hole scan below consults it because a quoted region is OPAQUE to the hole grammar: the
    // `}`, `:` and `,` that decide where a hole ends, where its format specifier begins and where
    // its arguments divide are structure only OUTSIDE quotes. Reading them inside a literal is what
    // made `$"{name.Replace("o", "0")}"` unsplittable.
    static func ColumnarInterpolatedStringQuotedRegionEnd(literal: string, start: int, end: int): int {
        if start < 0 || start >= end || literal[start] != '"' {
            return -1
        }

        i := start + 1
        while i < end {
            ch := literal[i]
            if ch == '\\' {
                i = i + 2
                continue
            }

            if ch == '"' {
                return i + 1
            }

            i = i + 1
        }

        return -1
    }

    // THE `}` THAT CLOSES A HOLE is the first one outside every bracket the hole opened and every
    // string or character literal in it, so `{new H { V: 1 }}` and `{'}'}` close where the expression
    // ends. A bracket that closes more than it opened is malformed and refused.
    static func FindColumnarInterpolatedStringClose(literal: string, start: int, end: int): int {
        depth := 0
        i := start
        while i < end {
            ch := literal[i]
            if ch == '"' {
                quotedEnd := ColumnarInterpolatedStringQuotedRegionEnd(literal, i, end)
                if quotedEnd < 0 {
                    return -1
                }

                i = quotedEnd
                continue
            }

            if ch == '\'' {
                charEnd := ColumnarInterpolatedStringCharLiteralEnd(literal, i, end)
                if charEnd > i {
                    i = charEnd
                    continue
                }
            }

            if ch == '(' || ch == '[' || ch == '{' {
                depth = depth + 1
            } else if ch == ')' || ch == ']' {
                depth = depth - 1
                if depth < 0 {
                    return -1
                }
            } else if ch == '}' {
                if depth == 0 {
                    return i
                }

                depth = depth - 1
            }

            i = i + 1
        }

        return -1
    }

    // The index just past a character literal opening at `start` (`'x'`, `'\n'`, `'\''`), or -1 when
    // the quote does not open one.
    static func ColumnarInterpolatedStringCharLiteralEnd(literal: string, start: int, end: int): int {
        if start + 2 < end && literal[start + 1] != '\\' && literal[start + 2] == '\'' {
            return start + 3
        }

        if start + 3 < end && literal[start + 1] == '\\' && literal[start + 3] == '\'' {
            return start + 4
        }

        return -1
    }

    static func ColumnarInterpolatedStringRangeSpansLine(literal: string, start: int, end: int): bool {
        i := start
        while i < end {
            c := literal[i]
            if c == '\n' || c == '\r' {
                return true
            }

            i = i + 1
        }

        return false
    }

    static func ColumnarInterpolatedStringFormatHasBoundaryChars(literal: string, start: int, length: int): bool {
        i := 0
        while i < length {
            c := literal[start + i]
            if c == '{' {
                return true
            }

            if c == '}' {
                return true
            }

            if c == '"' {
                return true
            }

            if c == '\\' {
                return true
            }

            i = i + 1
        }

        return false
    }

    static func ColumnarInterpolatedStringFindEqualityOperator(literal: string, start: int, length: int): int {
        found := -1
        i := 0
        while i + 1 < length {
            ch := literal[start + i]
            next := literal[start + i + 1]
            if (ch == '=' && next == '=') || (ch == '!' && next == '=') {
                if found >= 0 {
                    return -1
                }

                found = i
                i = i + 2
                continue
            }

            i = i + 1
        }

        return found
    }

    // Locate the single top-level `??` coalesce operator, mirroring the equality-operator scan: the index
    // of the sole `??`, or -1 for none OR a second occurrence (both decline). The C# emitter's coalesce
    // tier previously re-derived this with `text.IndexOf("??")` plus a second-`??` guard; stepping past a
    // match by two characters detects "exactly one `??`" identically to that IndexOf pair.
    static func ColumnarInterpolatedStringFindCoalesceOperator(literal: string, start: int, length: int): int {
        found := -1
        i := 0
        while i + 1 < length {
            ch := literal[start + i]
            next := literal[start + i + 1]
            if ch == '?' && next == '?' {
                if found >= 0 {
                    return -1
                }

                found = i
                i = i + 2
                continue
            }

            i = i + 1
        }

        return found
    }

    static func ColumnarInterpolatedStringIsTrimSpace(ch: char): bool {
        if ch == ' ' {
            return true
        }

        return ch == '\t'
    }

    // Decompose a cast hole (`(int)priority`, `(int)task.Priority`, `(int)error.Code`) into its
    // target-type NAME and operand TEXT — the split decision the C# emitter previously re-derived with
    // its own ad-hoc string slicer. `text` is the already-trimmed hole body: a leading `(`, a first `)`
    // that leaves a non-empty target and a non-empty operand, a trimmed target with no internal
    // whitespace, and a trimmed non-empty operand are all required, so the C# cast tier resolves the
    // target type, plans the operand chain, and emits the numeric conversion mechanically over these two
    // strings. Any other shape returns false so the hole rides the equality/chain/parsed-expression path.
    static func TrySplitCast(text: string, out targetName: string, out operandText: string): bool {
        targetName = ""
        operandText = ""
        length := text.Length
        if length == 0 || text[0] != '(' {
            return false
        }

        close := text.IndexOf(')')
        if close <= 1 || close == length - 1 {
            return false
        }

        targetName = text.Substring(1, close - 1).Trim()
        operandText = text.Substring(close + 1).Trim()
        if targetName.Length == 0 || operandText.Length == 0 {
            return false
        }

        i := 0
        targetLength := targetName.Length
        while i < targetLength {
            ch := targetName[i]
            if ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n' {
                return false
            }

            i = i + 1
        }

        return true
    }

    // Decompose an equality hole (`a == b`, `x != y`) into its left operand, operator, and right operand
    // — the split decision the C# emitter previously re-derived. Exactly one top-level `==`/`!=` operator
    // is required: ColumnarInterpolatedStringFindEqualityOperator returns -1 for none OR a second
    // operator (both decline in the former C# splitter too), and both trimmed sides must be non-empty, so
    // the C# equality tier resolves each side and the operand type mechanically. Any other shape returns
    // false so the hole rides the chain/parsed-expression path unchanged.
    static func TrySplitEquality(text: string, out left: string, out op: string, out right: string): bool {
        left = ""
        op = ""
        right = ""
        found := ColumnarInterpolatedStringFindEqualityOperator(text, 0, text.Length)
        if found < 0 {
            return false
        }

        left = text.Substring(0, found).Trim()
        op = text.Substring(found, 2)
        right = text.Substring(found + 2).Trim()
        return left.Length > 0 && right.Length > 0
    }

    // Decompose a coalesce hole (`email ?? missingEmail`) into its left and right operand text — the last
    // ad-hoc string-split decision the C# emitter previously re-derived inline. Exactly one top-level `??`
    // is required: ColumnarInterpolatedStringFindCoalesceOperator returns -1 for none OR a second operator,
    // and both trimmed sides must be non-empty, so the C# coalesce tier resolves each side and enforces the
    // reference-type/type-equivalence guard mechanically over these two strings. Any other shape returns
    // false so the hole rides the chain/base-call/parsed-expression path unchanged.
    static func TrySplitCoalesce(text: string, out left: string, out right: string): bool {
        left = ""
        right = ""
        found := ColumnarInterpolatedStringFindCoalesceOperator(text, 0, text.Length)
        if found < 0 {
            return false
        }

        left = text.Substring(0, found).Trim()
        right = text.Substring(found + 2).Trim()
        return left.Length > 0 && right.Length > 0
    }

    // Decompose a `base.<name>()` interpolation hole (`base.GetInfo()`) into its base-method NAME — the
    // CLASSIFICATION decision the C# emitter previously re-derived inline. A leading `base.` prefix, a
    // trailing `()` suffix, and a trimmed non-empty name with no internal `.`/`(`/`)` are all required
    // (all Ordinal, matching the former C# StartsWith/EndsWith); the C# base-call tier then resolves the
    // method on the reflected base chain and enforces the return-type guards mechanically over this name.
    // Any other shape returns false so the hole rides the chain/parsed-expression path unchanged.
    static func TrySplitBaseCall(text: string, out methodName: string): bool {
        methodName = ""
        prefix := "base."
        if !text.StartsWith(prefix, StringComparison.Ordinal) {
            return false
        }

        if !text.EndsWith("()", StringComparison.Ordinal) {
            return false
        }

        methodName = text.Substring(prefix.Length, text.Length - prefix.Length - 2).Trim()
        if methodName.Length == 0 {
            return false
        }

        if methodName.IndexOf('.') >= 0 {
            return false
        }

        if methodName.IndexOf('(') >= 0 {
            return false
        }

        if methodName.IndexOf(')') >= 0 {
            return false
        }

        return true
    }

    // Fold an integer-additive constant hole (`{1000 + 1000 - 500}`, `{42}`) to its Int32 VALUE — the
    // planning decision the C# emitter previously re-derived with its own ad-hoc string evaluator. Each
    // digit run must itself fit in Int32 and every +/- step must stay in Int32 range, mirroring the
    // emitter's former per-step checked semantics; a run or step that would overflow, or any non-additive
    // shape, returns false so the hole rides the parsed-expression hole path unchanged.
    static func TryEvaluateIntegerAdditive(text: string, out value: int): bool {
        value = 0
        length := text.Length
        nextPos := 0
        firstValue := 0
        if !ReadIntegerAdditiveTerm(text, 0, out nextPos, out firstValue) {
            return false
        }

        acc := firstValue
        pos := nextPos
        maxInt := 2147483647
        minInt := 0 - 2147483647 - 1
        while pos < length {
            while pos < length && ColumnarInterpolatedStringIsTrimSpace(text[pos]) {
                pos = pos + 1
            }

            if pos >= length {
                value = acc
                return true
            }

            op := text[pos]
            if op != '+' && op != '-' {
                return false
            }

            pos = pos + 1
            rhs := 0
            if !ReadIntegerAdditiveTerm(text, pos, out nextPos, out rhs) {
                return false
            }

            pos = nextPos
            if op == '+' {
                if acc > maxInt - rhs {
                    return false
                }

                acc = acc + rhs
            } else {
                if acc < minInt + rhs {
                    return false
                }

                acc = acc - rhs
            }
        }

        value = acc
        return true
    }

    // Read one non-negative decimal term (skipping leading space/tab), overflow-guarded to Int32 exactly
    // as the version-component parser is; on success writes the term VALUE and the position just past its
    // digits, otherwise returns false.
    static func ReadIntegerAdditiveTerm(text: string, start: int, out newPos: int, out value: int): bool {
        newPos = start
        value = 0
        length := text.Length
        pos := start
        while pos < length && ColumnarInterpolatedStringIsTrimSpace(text[pos]) {
            pos = pos + 1
        }

        digitsStart := pos
        parsed := 0
        while pos < length && ColumnarInterpolatedStringIsAsciiDigit(text[pos]) {
            digit := text[pos] - '0'
            if parsed > 214748364 {
                return false
            }

            if parsed == 214748364 {
                if digit > 7 {
                    return false
                }
            }

            parsed = parsed * 10 + digit
            pos = pos + 1
        }

        if pos == digitsStart {
            return false
        }

        newPos = pos
        value = parsed
        return true
    }

    static func ColumnarInterpolatedStringIsAsciiDigit(ch: char): bool {
        return ch >= '0' && ch <= '9'
    }

}
