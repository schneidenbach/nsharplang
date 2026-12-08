namespace NSharpLang.IlShapeContracts.Tests

import System
import System.Collections.Generic

// Strict Exact-Match Ratcheted Known-Debt Contracts.
//
// Each test pins the EXACT current broken IL or allocation behavior of an open compiler issue.
// When an issue is fixed, its test MUST fail with:
//   "Debt '<id>' (#NNN) now PASSES — promote to active green contract!"
// And if the broken IL/alloc shape shifts without becoming clean, it fails loudly so the change
// cannot go unnoticed.

func MakeRecordStructDict(key: MyRecStruct): Dictionary<MyRecStruct, int> {
    d := new Dictionary<MyRecStruct, int>()
    d[key] = 99
    return d
}

func MakeValueUnionDict(key: MyValueUnion): Dictionary<MyValueUnion, int> {
    d := new Dictionary<MyValueUnion, int>()
    d[key] = 77
    return d
}

test "debt: readonlyspan-index-no-slice (#483)" {
    disasm := IlInspector.Disassemble(typeof(DebtProbes), "ReadOnlySpanIndexRead")

    callsGetItem := disasm.HasLine("call System.ReadOnlySpan<System.Int32>::get_Item")
    callsSlice := disasm.HasLine("call System.ReadOnlySpan<System.Int32>::Slice")
    callsAsBytes := disasm.HasLine("call System.Runtime.InteropServices.MemoryMarshal::AsBytes<System.Int32>")
    callsRead := disasm.HasLine("call System.Runtime.InteropServices.MemoryMarshal::Read<System.Int32>")

    isCleanNow := callsGetItem && !callsSlice && !callsAsBytes && !callsRead
    matchesPinnedDebt := !callsGetItem && callsSlice && callsAsBytes && callsRead

    ContractAssert.RatchetDebtIl(
        "readonlyspan-index-no-slice",
        483,
        isCleanNow,
        matchesPinnedDebt,
        "ReadOnlySpan<int>::Slice + MemoryMarshal::AsBytes<int> + MemoryMarshal::Read<int>",
        disasm
    )

    data := [10, 20, 30]
    ContractAssert.Require(DebtProbes.ReadOnlySpanIndexRead(new ReadOnlySpan<int>(data), 1) == 20, "ReadOnlySpanIndexRead returned wrong value.")
}

// Note: `checked { x += 1 }` does not parse yet (N# has no checked block syntax) and
// `checked(x += 1)` is declined at emit.expression-statement.unsupported /
// emit.expression.unhandled-kind. This ratchet pins the closest compilable #476 checked-overflow
// shape (`checked((int)big)` emitting unchecked `conv.i4` instead of `conv.ovf.i4`).
test "debt: checked-compound-add-ovf (#476 closest compilable: checked narrowing cast)" {
    disasm := IlInspector.Disassemble(typeof(DebtProbes), "CheckedNarrowingCast")

    hasConvOvfI4 := disasm.HasOpcode("conv.ovf.i4")
    hasPlainConvI4 := disasm.HasOpcode("conv.i4")

    isCleanNow := hasConvOvfI4 && !hasPlainConvI4
    matchesPinnedDebt := !hasConvOvfI4 && hasPlainConvI4

    ContractAssert.RatchetDebtIl(
        "checked-compound-add-ovf",
        476,
        isCleanNow,
        matchesPinnedDebt,
        "unchecked conv.i4 instead of conv.ovf.i4 inside checked((int)big)",
        disasm
    )

    ContractAssert.Require(DebtProbes.CheckedNarrowingCast(42L) == 42, "CheckedNarrowingCast returned wrong value.")
}

test "debt: checked-mixed-long-int-add-ovf (#476)" {
    disasm := IlInspector.Disassemble(typeof(DebtProbes), "CheckedMixedLongIntAdd")

    hasAddOvf := disasm.HasOpcode("add.ovf")
    hasPlainAdd := disasm.HasOpcode("add")

    isCleanNow := hasAddOvf && !hasPlainAdd
    matchesPinnedDebt := !hasAddOvf && hasPlainAdd

    ContractAssert.RatchetDebtIl(
        "checked-mixed-long-int-add-ovf",
        476,
        isCleanNow,
        matchesPinnedDebt,
        "plain unchecked add instead of add.ovf for checked(aLong + anInt)",
        disasm
    )

    ContractAssert.Require(DebtProbes.CheckedMixedLongIntAdd(40L, 2) == 42L, "CheckedMixedLongIntAdd returned wrong value.")
}

test "debt: on-base-event-nonvirtual (#470)" {
    disasm := IlInspector.Disassemble(typeof(EventDerivedProbe), "SubscribeBase")

    hasNonVirtualAdd := disasm.HasLine("call NSharpLang.IlShapeContracts.Tests.EventBaseProbe::add_Changed")
    hasVirtualAdd := disasm.HasLine("callvirt NSharpLang.IlShapeContracts.Tests.EventBaseProbe::add_Changed")
    hasNonVirtualRemove := disasm.HasLine("ldftn NSharpLang.IlShapeContracts.Tests.EventBaseProbe::remove_Changed")
    hasVirtualRemove := disasm.HasLine("ldvirtftn NSharpLang.IlShapeContracts.Tests.EventBaseProbe::remove_Changed")

    isCleanNow := hasNonVirtualAdd && !hasVirtualAdd && hasNonVirtualRemove && !hasVirtualRemove
    matchesPinnedDebt := !hasNonVirtualAdd && hasVirtualAdd && !hasNonVirtualRemove && hasVirtualRemove

    ContractAssert.RatchetDebtIl(
        "on-base-event-nonvirtual",
        470,
        isCleanNow,
        matchesPinnedDebt,
        "callvirt EventBaseProbe::add_Changed + ldvirtftn EventBaseProbe::remove_Changed",
        disasm
    )
}

test "debt: union-match-no-is-reflection (#469)" {
    disasm := IlInspector.Disassemble(typeof(DebtProbes), "UnionMatchObjectOrString")

    callsUnionIsString := disasm.HasLine("call NSharpLang.Runtime.Union<System.Object, System.String>::Is<System.String>")
    callsUnionIsAny := disasm.HasOpcodeWithOperandContaining("call", "NSharpLang.Runtime.Union<System.Object, System.String>::Is<")

    isCleanNow := !callsUnionIsAny
    matchesPinnedDebt := callsUnionIsString

    ContractAssert.RatchetDebtIl(
        "union-match-no-is-reflection",
        469,
        isCleanNow,
        matchesPinnedDebt,
        "call NSharpLang.Runtime.Union<System.Object, System.String>::Is<System.String>",
        disasm
    )

    ContractAssert.Require(DebtProbes.UnionMatchObjectOrString("hello") == 5, "UnionMatchObjectOrString returned wrong length.")
}

test "debt: byte-array-ldelem-u1 (#483)" {
    disasm := IlInspector.Disassemble(typeof(DebtProbes), "ByteArrayIndexRead")

    hasLdelemU1 := disasm.HasOpcode("ldelem.u1")
    hasGenericLdelemByte := disasm.HasLine("ldelem System.Byte")

    isCleanNow := hasLdelemU1 && !hasGenericLdelemByte
    matchesPinnedDebt := !hasLdelemU1 && hasGenericLdelemByte

    ContractAssert.RatchetDebtIl(
        "byte-array-ldelem-u1",
        483,
        isCleanNow,
        matchesPinnedDebt,
        "5-byte ldelem System.Byte instead of 1-byte ldelem.u1",
        disasm
    )

    buf: byte[] = [(byte)10, (byte)42, (byte)99]
    ContractAssert.Require((int)DebtProbes.ByteArrayIndexRead(buf, 1) == 42, "ByteArrayIndexRead returned wrong byte.")
}

test "debt: non-capturing-lambda-zero-alloc (#446)" {
    disasm := IlInspector.Disassemble(typeof(DebtProbes), "EvalNonCapturingLambda")
    allocatesNewDelegate := disasm.HasLine("newobj System.Func<System.Int32>")

    sink := 0
    action: Action = () => {
        sink += DebtProbes.EvalNonCapturingLambda()
    }
    totalBytes := AllocProbe.MeasureTotalBytes(action, 5, 100)

    ContractAssert.Require(sink == 105 * 42, "Unexpected lambda sink: " + sink.ToString())
    ContractAssert.RatchetDebtIl(
        "non-capturing-lambda-zero-alloc",
        446,
        !allocatesNewDelegate,
        allocatesNewDelegate,
        "newobj System.Func<System.Int32> per invocation",
        disasm
    )
    ContractAssert.RatchetDebtAlloc(
        "non-capturing-lambda-zero-alloc",
        446,
        totalBytes,
        100,
        3200L,
        "per-call Func<int> allocation (64 bytes/call = 6400 bytes over 100 iters)"
    )
}

test "debt: record-struct-dict-zero-alloc (#447)" {
    key := new MyRecStruct(1, 2)
    dict := MakeRecordStructDict(key)
    sink := 0
    action: Action = () => {
        sink += DebtProbes.RecordStructDictLookup(dict, key)
    }
    totalBytes := AllocProbe.MeasureTotalBytes(action, 5, 100)

    ContractAssert.Require(sink == 105 * 99, "Unexpected record struct lookup sink: " + sink.ToString())
    ContractAssert.RatchetDebtAlloc(
        "record-struct-dict-zero-alloc",
        447,
        totalBytes,
        100,
        1600L,
        "per-lookup boxing of MyRecStruct in Dictionary.TryGetValue (24 bytes/call = 2400 bytes over 100 iters)"
    )
}

test "debt: value-union-dict-zero-alloc (#483)" {
    ContractAssert.Require(typeof(MyValueUnion).IsValueType, "Expected MyValueUnion to emit as a value-struct union.")

    key := new MyValueUnion.Alpha()
    dict := MakeValueUnionDict(key)
    sink := 0
    action: Action = () => {
        sink += DebtProbes.ValueUnionDictLookup(dict, key)
    }
    totalBytes := AllocProbe.MeasureTotalBytes(action, 5, 100)

    ContractAssert.Require(sink == 105 * 77, "Unexpected value union lookup sink: " + sink.ToString())
    ContractAssert.RatchetDebtAlloc(
        "value-union-dict-zero-alloc",
        483,
        totalBytes,
        100,
        2400L,
        "per-lookup boxing of MyValueUnion in Dictionary.TryGetValue (72 bytes/call = 7200 bytes over 100 iters)"
    )
}
