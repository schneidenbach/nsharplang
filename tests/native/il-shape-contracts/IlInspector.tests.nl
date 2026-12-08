namespace NSharpLang.IlShapeContracts.Tests

import System
import System.Reflection
import System.Reflection.Emit

test "IlInspector opcode table matches System.Reflection.Emit.OpCodes" {
    IlInspector.EnsureTables()
    fields := typeof(OpCodes).GetFields(BindingFlags.Public | BindingFlags.Static)
    checkedCount := 0
    for field in fields {
        if field.FieldType != typeof(OpCode) {
            continue
        }
        raw := field.GetValue(null)
        op := (OpCode)raw
        opName := op.Name ?? ""
        if opName.StartsWith("prefix") {
            // Prefix1..Prefix7, Prefixref are multi-byte prefix markers (0xF8..0xFF), not standalone opcodes.
            continue
        }
        val := (int)op.Value
        tableName := ""
        tableKind := IlOperandKind.Unknown
        if op.Size == 1 {
            code := val & 0xFF
            tableName = IlInspector.LookupSingleName(code)
            tableKind = IlInspector.LookupSingleKind(code)
        } else {
            code := val & 0xFF
            tableName = IlInspector.LookupFeName(code)
            tableKind = IlInspector.LookupFeKind(code)
        }
        ContractAssert.Require(tableKind != IlOperandKind.Unknown, "Missing opcode in IlInspector table: " + op.Name + " (0x" + val.ToString("X") + ")")
        ContractAssert.Require(tableName == op.Name, "Opcode name mismatch for 0x" + val.ToString("X") + ": table='" + tableName + "' vs BCL='" + op.Name + "'")

        // Verify operand byte width matches BCL OperandType.
        expectedBytes := 0
        if op.OperandType == OperandType.InlineNone {
            expectedBytes = 0
        } else if op.OperandType == OperandType.ShortInlineBrTarget || op.OperandType == OperandType.ShortInlineI || op.OperandType == OperandType.ShortInlineVar {
            expectedBytes = 1
        } else if op.OperandType == OperandType.InlineVar {
            expectedBytes = 2
        } else if op.OperandType == OperandType.InlineBrTarget || op.OperandType == OperandType.InlineField || op.OperandType == OperandType.InlineI || op.OperandType == OperandType.InlineMethod || op.OperandType == OperandType.InlineSig || op.OperandType == OperandType.InlineString || op.OperandType == OperandType.InlineTok || op.OperandType == OperandType.InlineType || op.OperandType == OperandType.ShortInlineR {
            expectedBytes = 4
        } else if op.OperandType == OperandType.InlineI8 || op.OperandType == OperandType.InlineR {
            expectedBytes = 8
        } else if op.OperandType == OperandType.InlineSwitch {
            expectedBytes = -1
        }

        actualBytes := 0
        if tableKind == IlOperandKind.None {
            actualBytes = 0
        } else if tableKind == IlOperandKind.ShortBr || tableKind == IlOperandKind.I1 || tableKind == IlOperandKind.Var1 {
            actualBytes = 1
        } else if tableKind == IlOperandKind.Var2 {
            actualBytes = 2
        } else if tableKind == IlOperandKind.I8 || tableKind == IlOperandKind.R8 {
            actualBytes = 8
        } else if tableKind == IlOperandKind.Switch {
            actualBytes = -1
        } else {
            actualBytes = 4
        }
        ContractAssert.Require(actualBytes == expectedBytes, "Operand width mismatch for '" + op.Name + "': table=" + actualBytes.ToString() + " vs BCL=" + expectedBytes.ToString())
        checkedCount += 1
    }
    ContractAssert.Require(checkedCount >= 215, "Expected >= 215 ECMA-335 opcodes validated, got " + checkedCount.ToString())
}

test "IlInspector accurately decodes opcodes and metadata tokens on known method" {
    disasm := IlInspector.Disassemble(typeof(DecoderSelfTestTarget), "Sample")

    ContractAssert.RequireIl(disasm.Instructions.Count > 10, "Expected decoded instructions for Sample", disasm)
    ContractAssert.RequireIl(disasm.HasLine("ldsfld NSharpLang.IlShapeContracts.Tests.DecoderSelfTestTarget::tag"), "Expected resolved ldsfld token", disasm)
    ContractAssert.RequireIl(disasm.HasLine("ldc.i4 100000"), "Expected 4-byte ldc.i4 immediate", disasm)
    ContractAssert.RequireIl(disasm.HasLine("ldc.i8 10000000000"), "Expected 8-byte ldc.i8 immediate", disasm)
    ContractAssert.RequireIl(disasm.HasOpcode("ldelem.i4"), "Expected ldelem.i4 opcode", disasm)
    ContractAssert.RequireIl(disasm.HasLine("ldstr \"yes\""), "Expected resolved string token \"yes\"", disasm)
    ContractAssert.RequireIl(disasm.HasLine("ldstr \"no\""), "Expected resolved string token \"no\"", disasm)
    ContractAssert.RequireIl(disasm.HasLine("callvirt System.String::get_Length"), "Expected resolved callvirt System.String::get_Length", disasm)
    ContractAssert.RequireIl(disasm.HasLine("box System.Int32"), "Expected resolved box System.Int32", disasm)
    ContractAssert.RequireIl(disasm.HasLine("unbox.any System.Int32"), "Expected resolved unbox.any System.Int32", disasm)
    ContractAssert.RequireIl(disasm.HasLine("newarr System.Int32"), "Expected resolved newarr System.Int32", disasm)
    ContractAssert.RequireIl(disasm.HasOpcode("stelem.i4"), "Expected stelem.i4 opcode", disasm)
    ContractAssert.RequireIl(disasm.HasOpcode("ret"), "Expected ret opcode", disasm)
}

test "AllocProbe measures 0 bytes for no-op and >0 bytes for allocating action" {
    sink := 0
    noop: Action = () => {
        sink += 1
    }
    zeroBytes := AllocProbe.MeasureTotalBytes(noop, 5, 100)
    ContractAssert.Require(zeroBytes == 0L, "Expected 0 bytes for no-op action, got " + zeroBytes.ToString())
    ContractAssert.Require(sink == 105, "Expected 105 invocations (5 warmup + 100 measured), got " + sink.ToString())

    allocSink := 0
    allocating: Action = () => {
        arr := new int[16]
        allocSink += arr.Length
    }
    allocBytes := AllocProbe.MeasureTotalBytes(allocating, 5, 100)
    ContractAssert.Require(allocBytes > 0L, "Expected >0 bytes for allocating action, got " + allocBytes.ToString())
    ContractAssert.Require(allocSink == 105 * 16, "Expected 105 * 16 elements")
}

test "ContractAssert debt ratchets fail loudly with promotion message when a debt passes" {
    disasm := IlInspector.Disassemble(typeof(GreenProbes), "CheckedIntAdd")

    promotedIl := false
    try {
        ContractAssert.RatchetDebtIl("demo-il", 999, true, false, "plain add", disasm)
    } catch (ex: InvalidOperationException) {
        promotedIl = ex.Message.Contains("Debt 'demo-il' (#999) now PASSES — promote to active green contract!")
    }
    ContractAssert.Require(promotedIl, "Expected RatchetDebtIl to throw promotion message when isCleanNow=true.")

    shiftedIl := false
    try {
        ContractAssert.RatchetDebtIl("demo-il", 999, false, false, "plain add", disasm)
    } catch (ex: InvalidOperationException) {
        shiftedIl = ex.Message.Contains("changed shape without becoming clean")
    }
    ContractAssert.Require(shiftedIl, "Expected RatchetDebtIl to fail when pinned debt shape changes unexpectedly.")

    promotedAlloc := false
    try {
        ContractAssert.RatchetDebtAlloc("demo-alloc", 998, 0L, 100, 1000L, "boxing")
    } catch (ex: InvalidOperationException) {
        promotedAlloc = ex.Message.Contains("Debt 'demo-alloc' (#998) now PASSES — promote to active green contract!")
    }
    ContractAssert.Require(promotedAlloc, "Expected RatchetDebtAlloc to throw promotion message when totalBytes=0.")
}
