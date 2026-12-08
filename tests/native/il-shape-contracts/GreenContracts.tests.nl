namespace NSharpLang.IlShapeContracts.Tests

import System

// Active GREEN IL-shape and zero-allocation contracts.
// Every test in this file must strictly PASS on the current tip compiler.

test "green: Span<int>[i] calls get_Item and avoids MemoryMarshal.AsBytes / MemoryMarshal.Read" {
    disasm := IlInspector.Disassemble(typeof(GreenProbes), "SpanIndexRead")

    ContractAssert.RequireIl(
        disasm.HasLine("call System.Span<System.Int32>::get_Item"),
        "Expected Span<int>[i] to emit 'call System.Span<System.Int32>::get_Item'.",
        disasm
    )
    ContractAssert.RequireIl(
        !disasm.HasLineContaining("MemoryMarshal::AsBytes"),
        "Span<int>[i] must not call MemoryMarshal.AsBytes.",
        disasm
    )
    ContractAssert.RequireIl(
        !disasm.HasLineContaining("MemoryMarshal::Read"),
        "Span<int>[i] must not call MemoryMarshal.Read.",
        disasm
    )

    data := [10, 20, 30]
    ContractAssert.Require(GreenProbes.SpanIndexRead(new Span<int>(data), 1) == 20, "SpanIndexRead returned wrong value.")
}

test "green: checked(a + b) on int emits add.ovf and not plain add" {
    disasm := IlInspector.Disassemble(typeof(GreenProbes), "CheckedIntAdd")

    ContractAssert.RequireIl(
        disasm.HasOpcode("add.ovf"),
        "Expected checked(a + b) on int to emit add.ovf.",
        disasm
    )
    ContractAssert.RequireIl(
        !disasm.HasOpcode("add"),
        "checked(a + b) on int must not emit plain unchecked add.",
        disasm
    )
    ContractAssert.Require(GreenProbes.CheckedIntAdd(19, 23) == 42, "CheckedIntAdd returned wrong value.")
}

test "green: Result<int, string>.Ok(42) construction + IsOk/OkValue allocates 0 bytes" {
    sink := 0
    action: Action = () => {
        sink += GreenProbes.ResultOkRoundTrip(42)
    }
    totalBytes := AllocProbe.MeasureTotalBytes(action, 5, 100)
    ContractAssert.Require(
        totalBytes == 0L,
        "Expected 0 bytes allocated for Result<int, string>.Ok(42) + IsOk/OkValue over 100 iterations, got " + totalBytes.ToString()
    )
    ContractAssert.Require(sink == 105 * 42, "Unexpected sink value: " + sink.ToString())
}

func MakeSequentialInts(count: int): int[] {
    arr := new int[](count)
    i := 0
    while i < count {
        arr[i] = i + 1
        i += 1
    }
    return arr
}

test "green: SimdReductions.SumInt32 on int[] allocates 0 bytes" {
    data := MakeSequentialInts(128)
    expected := (128 * 129) / 2
    sink := 0
    action: Action = () => {
        sink = GreenProbes.SimdSum(data)
    }
    totalBytes := AllocProbe.MeasureTotalBytes(action, 5, 100)
    ContractAssert.Require(
        totalBytes == 0L,
        "Expected 0 bytes allocated for SimdReductions.SumInt32 over 100 iterations, got " + totalBytes.ToString()
    )
    ContractAssert.Require(sink == expected, "Expected SimdSum=" + expected.ToString() + ", got " + sink.ToString())
}

test "green: direct call on a struct method emits call and not callvirt" {
    disasm := IlInspector.Disassemble(typeof(GreenProbes), "CallStructMethod")

    ContractAssert.RequireIl(
        disasm.HasLine("call NSharpLang.IlShapeContracts.Tests.DirectProbeStruct::Double"),
        "Expected direct call on struct method to emit 'call DirectProbeStruct::Double'.",
        disasm
    )
    ContractAssert.RequireIl(
        !disasm.HasOpcode("callvirt"),
        "Direct call on a struct method must not emit callvirt.",
        disasm
    )
    ContractAssert.Require(GreenProbes.CallStructMethod(new DirectProbeStruct(21)) == 42, "CallStructMethod returned wrong value.")
}

test "green: direct int[] indexing emits ldelem.i4" {
    disasm := IlInspector.Disassemble(typeof(GreenProbes), "IntArrayIndexRead")

    ContractAssert.RequireIl(
        disasm.HasOpcode("ldelem.i4"),
        "Expected direct int[] indexing to emit ldelem.i4.",
        disasm
    )
    ContractAssert.RequireIl(
        !disasm.HasOpcode("ldelem"),
        "Direct int[] indexing must not emit 5-byte generic ldelem.",
        disasm
    )
    ContractAssert.Require(GreenProbes.IntArrayIndexRead([7, 11, 13], 2) == 13, "IntArrayIndexRead returned wrong value.")
}

// Already fixed on tip (promoted from #483 string-split-char-no-newarr to active green contract).
test "green: s.Split(',') calls String.Split(char, StringSplitOptions) without newarr System.Char (#483)" {
    disasm := IlInspector.Disassemble(typeof(GreenProbes), "StringSplitChar")

    ContractAssert.RequireIl(
        disasm.HasLine("callvirt System.String::Split"),
        "Expected s.Split(',') to emit 'callvirt System.String::Split'.",
        disasm
    )
    ContractAssert.RequireIl(
        !disasm.HasLine("newarr System.Char"),
        "s.Split(',') must not emit 'newarr System.Char'.",
        disasm
    )
    ContractAssert.RequireIl(
        !disasm.HasOpcode("newarr"),
        "s.Split(',') must not emit any newarr.",
        disasm
    )
    parts := GreenProbes.StringSplitChar("a,b,c")
    ContractAssert.Require(parts.Length == 3 && parts[0] == "a" && parts[1] == "b" && parts[2] == "c", "StringSplitChar returned wrong parts.")
}

// Already fixed on tip (promoted from #478 convert-toint32-no-box to active green contract).
test "green: Convert.ToInt32(3.7) calls Convert.ToInt32(double) without box System.Double (#478)" {
    disasm := IlInspector.Disassemble(typeof(GreenProbes), "ConvertDoubleToInt32")

    ContractAssert.RequireIl(
        disasm.HasLine("call System.Convert::ToInt32"),
        "Expected Convert.ToInt32(3.7) to emit 'call System.Convert::ToInt32'.",
        disasm
    )
    ContractAssert.RequireIl(
        !disasm.HasLine("box System.Double"),
        "Convert.ToInt32(3.7) must not emit 'box System.Double'.",
        disasm
    )
    ContractAssert.RequireIl(
        !disasm.HasOpcode("box"),
        "Convert.ToInt32(3.7) must not emit any box instruction.",
        disasm
    )
    ContractAssert.Require(GreenProbes.ConvertDoubleToInt32() == 4, "ConvertDoubleToInt32 returned wrong value.")
}

// Promoted from #476/#304 checked narrowing cast debt ratchet.
test "green: checked((int)big) emits conv.ovf.i4 and not plain conv.i4 (#476)" {
    disasm := IlInspector.Disassemble(typeof(GreenProbes), "CheckedNarrowingCast")

    ContractAssert.RequireIl(
        disasm.HasOpcode("conv.ovf.i4"),
        "Expected checked((int)big) to emit conv.ovf.i4.",
        disasm
    )
    ContractAssert.RequireIl(
        !disasm.HasOpcode("conv.i4"),
        "checked((int)big) must not emit plain unchecked conv.i4.",
        disasm
    )
    ContractAssert.Require(GreenProbes.CheckedNarrowingCast(42L) == 42, "CheckedNarrowingCast returned wrong value.")
}

// Promoted from #476 checked mixed long + int debt ratchet.
test "green: checked(aLong + anInt) emits add.ovf and not plain add (#476)" {
    disasm := IlInspector.Disassemble(typeof(GreenProbes), "CheckedMixedLongIntAdd")

    ContractAssert.RequireIl(
        disasm.HasOpcode("add.ovf"),
        "Expected checked(aLong + anInt) to emit add.ovf.",
        disasm
    )
    ContractAssert.RequireIl(
        !disasm.HasOpcode("add"),
        "checked(aLong + anInt) must not emit plain unchecked add.",
        disasm
    )
    ContractAssert.Require(GreenProbes.CheckedMixedLongIntAdd(40L, 2) == 42L, "CheckedMixedLongIntAdd returned wrong value.")
}

// Promoted from #470 on-base-event-nonvirtual debt ratchet.
test "green: on base.Changed emits non-virtual call/ldftn on EventBaseProbe (#470)" {
    disasm := IlInspector.Disassemble(typeof(EventDerivedProbe), "SubscribeBase")

    ContractAssert.RequireIl(
        disasm.HasLine("call NSharpLang.IlShapeContracts.Tests.EventBaseProbe::add_Changed"),
        "Expected on base.Changed to emit non-virtual call EventBaseProbe::add_Changed.",
        disasm
    )
    ContractAssert.RequireIl(
        !disasm.HasLine("callvirt NSharpLang.IlShapeContracts.Tests.EventBaseProbe::add_Changed"),
        "on base.Changed must not emit callvirt EventBaseProbe::add_Changed.",
        disasm
    )
    ContractAssert.RequireIl(
        disasm.HasLine("ldftn NSharpLang.IlShapeContracts.Tests.EventBaseProbe::remove_Changed"),
        "Expected on base.Changed to emit non-virtual ldftn EventBaseProbe::remove_Changed.",
        disasm
    )
    ContractAssert.RequireIl(
        !disasm.HasLine("ldvirtftn NSharpLang.IlShapeContracts.Tests.EventBaseProbe::remove_Changed"),
        "on base.Changed must not emit ldvirtftn EventBaseProbe::remove_Changed.",
        disasm
    )
}

// Promoted from #469 union-match-no-is-reflection debt ratchet.
test "green: Union<object, string> match dispatches via get_Index without Union.Is (#469)" {
    disasm := IlInspector.Disassemble(typeof(GreenProbes), "UnionMatchObjectOrString")

    ContractAssert.RequireIl(
        !disasm.HasOpcodeWithOperandContaining("call", "NSharpLang.Runtime.Union<System.Object, System.String>::Is<"),
        "Union<object, string> match must not call Union::Is<T>.",
        disasm
    )
    ContractAssert.RequireIl(
        disasm.HasLine("call NSharpLang.Runtime.Union<System.Object, System.String>::get_Index"),
        "Expected Union<object, string> match to dispatch via Union::get_Index.",
        disasm
    )
    ContractAssert.Require(GreenProbes.UnionMatchObjectOrString("hello") == 5, "UnionMatchObjectOrString returned wrong length.")
}

// Promoted from #483 byte-array-ldelem-u1 debt ratchet.
test "green: direct byte[] indexing emits 1-byte ldelem.u1 (#483)" {
    disasm := IlInspector.Disassemble(typeof(GreenProbes), "ByteArrayIndexRead")

    ContractAssert.RequireIl(
        disasm.HasOpcode("ldelem.u1"),
        "Expected direct byte[] indexing to emit ldelem.u1.",
        disasm
    )
    ContractAssert.RequireIl(
        !disasm.HasLine("ldelem System.Byte"),
        "Direct byte[] indexing must not emit 5-byte generic ldelem System.Byte.",
        disasm
    )
    buf: byte[] = [(byte)10, (byte)42, (byte)99]
    ContractAssert.Require((int)GreenProbes.ByteArrayIndexRead(buf, 1) == 42, "ByteArrayIndexRead returned wrong byte.")
}
