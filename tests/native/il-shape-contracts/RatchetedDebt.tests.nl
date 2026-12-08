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
