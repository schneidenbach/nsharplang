namespace NSharpLang.StorageReadModifyWrite.Tests

import System
import System.Threading.Tasks
import System.Collections.Generic

// ISSUE #361: `x ??= v` assigns only when the storage holds no value, and evaluates `v` only then.
class LazyCache {
    value: string?
    Loads: int

    func Load(): string {
        Loads++
        return "loaded"
    }

    func Get(): string {
        return value ??= Load()
    }
}

func CoalesceLocals(s: string?, z: int?): string {
    s ??= "dflt"
    z ??= 9
    return s + " " + z.ToString()
}

func CoalesceElements(): string {
    names := new string?[](2)
    names[1] = "kept"
    names[0] ??= "filled"
    names[1] ??= "lost"
    map := new Dictionary<string, string?>()
    map["k"] = null
    map["k"] ??= "x"
    return (names[0] ?? "") + " " + (names[1] ?? "") + " " + (map["k"] ?? "")
}

// `(z ??= 9)` over an `int?` is an `int`: the value the storage ends up holding.
func CoalesceValue(z: int?): int {
    result := (z ??= 9)
    return result + 1
}

// ISSUE #286: a static property of a referenced type is assigned like any other storage.
func SetAndReadExitCode(code: int): int {
    previous := Environment.ExitCode
    Environment.ExitCode = code
    Environment.ExitCode += 1
    observed := Environment.ExitCode
    Environment.ExitCode = previous
    return observed
}

// ISSUE #362: operators over two different integral widths promote as C# does, and the unary
// operators promote a small type to `int`.
func MixedWidthOperators(): string {
    a: uint = 3
    b := -1
    small: byte = 5
    wide: long = 1L << 40
    lifted := a + b
    widened := wide | small
    shifted := small << 4
    negated := -small
    complemented := ~small
    unsignedNegated := -a
    return lifted.ToString() + " " + widened.ToString() + " " + shifted.ToString() + " " + negated.ToString() + " " + complemented.ToString() + " " + unsignedNegated.ToString()
}

// ISSUE #363: `uint` widens implicitly to `long`, `ulong`, `float` and `double` (by zero-extension),
// and `ushort` to `uint`.
func TakeDouble(value: double): double => value
func TakeLong(value: long): long => value

func UnsignedWidening(): string {
    u: uint = 4294967295
    asLong: long = u
    asULong: ulong = u
    asDouble: double = u
    us: ushort = 65535
    asUInt: uint = us
    cast := (double)u
    castLong := (long)u
    return asLong.ToString() + " " + asULong.ToString() + " " + asDouble.ToString() + " " + asUInt.ToString() + " " + TakeDouble(u).ToString() + " " + TakeLong(u).ToString() + " " + cast.ToString() + " " + castLong.ToString() + " " + Math.Sqrt(u).ToString("F0")
}

async func ReadAfterAsyncStaticStoreAndPromotion(left: uint, right: short): Task<string> {
    await Task.Yield()
    original := Environment.ExitCode
    try {
        Environment.ExitCode = 7
        return "value=" + (left - right) + ", code=" + Environment.ExitCode
    } finally {
        Environment.ExitCode = original
    }
}
