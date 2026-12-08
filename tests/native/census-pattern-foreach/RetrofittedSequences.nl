namespace NSharpLang.PatternForeach.Tests

import System.Collections
import System.Collections.Generic
import System.Text.RegularExpressions

// A COLLECTION RETROFITTED WITH `IEnumerable<T>` ITERATES AS `T` (#281). `MatchCollection` and
// `CaptureCollection` keep a public `GetEnumerator()` whose `Current` is `object`, which C#'s pattern
// step would answer; each also implements exactly one `IEnumerable<T>`, and that interface is the
// precise answer. A loop variable with no annotation reads members of the real element type.
class RetrofittedSequences {
    func MatchValues(text: string): string {
        joined := ""
        for m in Regex.Matches(text, "[a-z][0-9]") {
            tag := m.Value
            joined = joined + tag + "@" + m.Index.ToString() + " "
        }

        return joined.Trim()
    }

    // The member read as a call ARGUMENT, which used to decline naming the call instead.
    func MissingWords(words: string, text: string): string {
        missing := ""
        for m in Regex.Matches(text, "[a-z]+") {
            if !words.Contains(" " + m.Value + " ") {
                missing = missing + m.Value + ";"
            }
        }

        return missing
    }

    func CaptureLengths(text: string): int {
        total := 0
        found := Regex.Match(text, "(?:(ab)|(c))+")
        for capture in found.Groups[1].Captures {
            total = total + capture.Length
        }

        return total
    }

    // The same loop in a generator body, which the iterator planner already typed this way.
    func* MatchIndexes(text: string): IEnumerable<int> {
        for m in Regex.Matches(text, "x") {
            yield m.Index
        }
    }

    // A purely NON-GENERIC sequence still iterates as `object`: `ArrayList` implements no
    // `IEnumerable<T>`, so nothing more precise exists to answer.
    func ArrayListElementTypes(values: ArrayList): string {
        names := ""
        for value in values {
            names = names + value.GetType().Name + " "
        }

        return names.Trim()
    }
}
