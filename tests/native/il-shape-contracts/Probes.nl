namespace NSharpLang.IlShapeContracts.Tests

import System
import System.Collections.Generic
import System.Runtime.CompilerServices
import NSharpLang.Runtime

// Self-test probe method exercising 1-byte opcodes, 2-byte (0xFE) opcodes,
// short & long branches, immediates (i4, i8), method/type/field/string tokens,
// box/unbox.any, newarr, ldelem.i4, stelem.i4, and comparisons.
class DecoderSelfTestTarget {
    static tag: int = 7

    static func Sample(arr: int[], idx: int, flag: bool): int {
        acc := tag + 100000
        big := 10000000000L
        if big > 0L {
            acc += arr[idx]
        }
        val := flag ? "yes" : "no"
        acc += val.Length
        boxed: object = acc
        unboxed := (int)boxed
        nums := new int[2]
        nums[0] = unboxed
        return nums[0]
    }
}

struct DirectProbeStruct {
    Value: int

    constructor(value: int) {
        Value = value
    }

    [MethodImpl(MethodImplOptions.NoInlining)]
    func Double(): int {
        return Value * 2
    }
}

class EventBaseProbe {
    virtual event Changed: EventHandler

    protected func RaiseChanged() {
        Changed?.Invoke(this, EventArgs.Empty)
    }
}

class EventDerivedProbe: EventBaseProbe {
    override event Changed: EventHandler

    func SubscribeBase(h: EventHandler): NSharpEventSubscription {
        return on base.Changed h
    }
}

record struct MyRecStruct(A: int, B: int) {
}

union MyValueUnion {
    Alpha
    Beta
    Gamma
}

class GreenProbes {
    [MethodImpl(MethodImplOptions.NoInlining)]
    static func SpanIndexRead(span: Span<int>, i: int): int {
        return span[i]
    }

    [MethodImpl(MethodImplOptions.NoInlining)]
    static func CheckedIntAdd(a: int, b: int): int {
        return checked(a + b)
    }

    [MethodImpl(MethodImplOptions.NoInlining)]
    static func ResultOkRoundTrip(v: int): int {
        r := Result<int, string>.Ok(v)
        if r.IsOk {
            return r.OkValue
        }
        return 0
    }

    [MethodImpl(MethodImplOptions.NoInlining)]
    static func SimdSum(data: int[]): int {
        return SimdReductions.SumInt32(data, 0, data.Length)
    }

    [MethodImpl(MethodImplOptions.NoInlining)]
    static func CallStructMethod(s: DirectProbeStruct): int {
        return s.Double()
    }

    [MethodImpl(MethodImplOptions.NoInlining)]
    static func IntArrayIndexRead(arr: int[], i: int): int {
        return arr[i]
    }

    // Promoted from #483: s.Split(',') resolves String::Split(char, StringSplitOptions) without newarr System.Char.
    [MethodImpl(MethodImplOptions.NoInlining)]
    static func StringSplitChar(s: string): string[] {
        return s.Split(',')
    }

    // Promoted from #478: Convert.ToInt32(3.7) resolves Convert::ToInt32(double) without box System.Double.
    [MethodImpl(MethodImplOptions.NoInlining)]
    static func ConvertDoubleToInt32(): int {
        return Convert.ToInt32(3.7)
    }

    // Promoted from #476/#304: checked((int)big) emits conv.ovf.i4 instead of unchecked conv.i4.
    [MethodImpl(MethodImplOptions.NoInlining)]
    static func CheckedNarrowingCast(big: long): int {
        return checked((int)big)
    }

    // Promoted from #476: checked(aLong + anInt) emits add.ovf instead of plain add.
    [MethodImpl(MethodImplOptions.NoInlining)]
    static func CheckedMixedLongIntAdd(aLong: long, anInt: int): long {
        return checked(aLong + anInt)
    }

    // Promoted from #469: Union<object, string> match dispatches by Index without Union.Is reflection helper.
    [MethodImpl(MethodImplOptions.NoInlining)]
    static func UnionMatchObjectOrString(u: object | string): int {
        return match u {
            string s => s.Length,
            object _ => 0
        }
    }

    // Promoted from #483: byte[] read emits 1-byte ldelem.u1 rather than 5-byte ldelem System.Byte.
    [MethodImpl(MethodImplOptions.NoInlining)]
    static func ByteArrayIndexRead(arr: byte[], i: int): byte {
        return arr[i]
    }
}

class DebtProbes {
    // #483: ReadOnlySpan<int>[i] should call get_Item directly without Slice / MemoryMarshal.
    [MethodImpl(MethodImplOptions.NoInlining)]
    static func ReadOnlySpanIndexRead(span: ReadOnlySpan<int>, i: int): int {
        return span[i]
    }

    // #446: non-capturing lambda () => 42 should cache its delegate and allocate 0 bytes.
    [MethodImpl(MethodImplOptions.NoInlining)]
    static func EvalNonCapturingLambda(): int {
        f: Func<int> = () => 42
        return f()
    }

    // #447: Dictionary<MyRecStruct, int>.TryGetValue should allocate 0 bytes.
    [MethodImpl(MethodImplOptions.NoInlining)]
    static func RecordStructDictLookup(dict: Dictionary<MyRecStruct, int>, key: MyRecStruct): int {
        let found: int = 0
        if dict.TryGetValue(key, out found) {
            return found
        }
        return -1
    }

    // #483: Dictionary<MyValueUnion, int>.TryGetValue should allocate 0 bytes.
    [MethodImpl(MethodImplOptions.NoInlining)]
    static func ValueUnionDictLookup(dict: Dictionary<MyValueUnion, int>, key: MyValueUnion): int {
        let found: int = 0
        if dict.TryGetValue(key, out found) {
            return found
        }
        return -1
    }
}
