namespace NSharpLang.IlShapeContracts.Tests

import System
import System.Collections.Generic
import System.Reflection
import System.Text

// Reusable ECMA-335 CIL bytecode & metadata token decoder for IL-shape contract tests.
//
// Decodes all 1-byte and 2-byte (0xFE-prefixed) ECMA-335 opcodes with exact operand widths
// and resolves metadata tokens through the owning Module into deterministic, readable lines:
//   - "call System.Span<System.Int32>::get_Item"
//   - "callvirt MyBase::add_Changed"
//   - "newobj System.Func<System.Int32>"
//   - "box System.Double"
//   - "newarr System.Char"
//   - "ldelem.u1"
//   - "add.ovf"

class IlOperandKind {
    const Unknown: int = 0
    const None: int = 1
    const ShortBr: int = 2
    const I1: int = 3
    const Var1: int = 4
    const Var2: int = 5
    const Br4: int = 6
    const I4: int = 7
    const R4: int = 8
    const I8: int = 9
    const R8: int = 10
    const Method: int = 11
    const Type: int = 12
    const Field: int = 13
    const Str: int = 14
    const Sig: int = 15
    const Tok: int = 16
    const Switch: int = 17
    const NewObj: int = 18
}

class IlInstruction {
    Offset: int
    OpcodeValue: int
    Opcode: string
    Operand: string
    Token: int
    Text: string

    constructor(offset: int, opcodeValue: int, opcode: string, operand: string, token: int) {
        Offset = offset
        OpcodeValue = opcodeValue
        Opcode = opcode
        Operand = operand
        Token = token
        Text = operand.Length > 0 ? opcode + " " + operand : opcode
    }
}

class IlDisassembly {
    MethodName: string
    Instructions: List<IlInstruction>

    constructor(methodName: string, instructions: List<IlInstruction>) {
        MethodName = methodName
        Instructions = instructions
    }

    func HasOpcode(opcode: string): bool {
        for inst in Instructions {
            if inst.Opcode == opcode {
                return true
            }
        }
        return false
    }

    func CountOpcode(opcode: string): int {
        count := 0
        for inst in Instructions {
            if inst.Opcode == opcode {
                count += 1
            }
        }
        return count
    }

    func HasLine(exactText: string): bool {
        for inst in Instructions {
            if inst.Text == exactText {
                return true
            }
        }
        return false
    }

    func HasLineContaining(substring: string): bool {
        for inst in Instructions {
            if inst.Text.Contains(substring) {
                return true
            }
        }
        return false
    }

    func HasOpcodeWithOperandContaining(opcode: string, operandSubstring: string): bool {
        for inst in Instructions {
            if inst.Opcode == opcode && inst.Operand.Contains(operandSubstring) {
                return true
            }
        }
        return false
    }

    func Lines(): List<string> {
        result := new List<string>()
        for inst in Instructions {
            result.Add(inst.Text)
        }
        return result
    }

    func Dump(): string {
        sb := new StringBuilder()
        sb.Append(MethodName)
        sb.AppendLine(":")
        for inst in Instructions {
            sb.Append("  IL_")
            sb.Append(inst.Offset.ToString("x4"))
            sb.Append(": ")
            sb.AppendLine(inst.Text)
        }
        return sb.ToString()
    }
}

class IlInspector {
    static initialized: bool = false
    static readonly singleNames: List<string> = new List<string>()
    static readonly singleKinds: List<int> = new List<int>()
    static readonly feNames: List<string> = new List<string>()
    static readonly feKinds: List<int> = new List<int>()

    static func EnsureTables() {
        if initialized {
            return
        }
        i := 0
        while i < 256 {
            singleNames.Add("")
            singleKinds.Add(IlOperandKind.Unknown)
            feNames.Add("")
            feKinds.Add(IlOperandKind.Unknown)
            i += 1
        }

        // 1-byte ECMA-335 opcodes (0x00 .. 0xE0)
        Reg1(0x00, "nop", IlOperandKind.None)
        Reg1(0x01, "break", IlOperandKind.None)
        Reg1(0x02, "ldarg.0", IlOperandKind.None)
        Reg1(0x03, "ldarg.1", IlOperandKind.None)
        Reg1(0x04, "ldarg.2", IlOperandKind.None)
        Reg1(0x05, "ldarg.3", IlOperandKind.None)
        Reg1(0x06, "ldloc.0", IlOperandKind.None)
        Reg1(0x07, "ldloc.1", IlOperandKind.None)
        Reg1(0x08, "ldloc.2", IlOperandKind.None)
        Reg1(0x09, "ldloc.3", IlOperandKind.None)
        Reg1(0x0A, "stloc.0", IlOperandKind.None)
        Reg1(0x0B, "stloc.1", IlOperandKind.None)
        Reg1(0x0C, "stloc.2", IlOperandKind.None)
        Reg1(0x0D, "stloc.3", IlOperandKind.None)
        Reg1(0x0E, "ldarg.s", IlOperandKind.Var1)
        Reg1(0x0F, "ldarga.s", IlOperandKind.Var1)
        Reg1(0x10, "starg.s", IlOperandKind.Var1)
        Reg1(0x11, "ldloc.s", IlOperandKind.Var1)
        Reg1(0x12, "ldloca.s", IlOperandKind.Var1)
        Reg1(0x13, "stloc.s", IlOperandKind.Var1)
        Reg1(0x14, "ldnull", IlOperandKind.None)
        Reg1(0x15, "ldc.i4.m1", IlOperandKind.None)
        Reg1(0x16, "ldc.i4.0", IlOperandKind.None)
        Reg1(0x17, "ldc.i4.1", IlOperandKind.None)
        Reg1(0x18, "ldc.i4.2", IlOperandKind.None)
        Reg1(0x19, "ldc.i4.3", IlOperandKind.None)
        Reg1(0x1A, "ldc.i4.4", IlOperandKind.None)
        Reg1(0x1B, "ldc.i4.5", IlOperandKind.None)
        Reg1(0x1C, "ldc.i4.6", IlOperandKind.None)
        Reg1(0x1D, "ldc.i4.7", IlOperandKind.None)
        Reg1(0x1E, "ldc.i4.8", IlOperandKind.None)
        Reg1(0x1F, "ldc.i4.s", IlOperandKind.I1)
        Reg1(0x20, "ldc.i4", IlOperandKind.I4)
        Reg1(0x21, "ldc.i8", IlOperandKind.I8)
        Reg1(0x22, "ldc.r4", IlOperandKind.R4)
        Reg1(0x23, "ldc.r8", IlOperandKind.R8)
        Reg1(0x25, "dup", IlOperandKind.None)
        Reg1(0x26, "pop", IlOperandKind.None)
        Reg1(0x27, "jmp", IlOperandKind.Method)
        Reg1(0x28, "call", IlOperandKind.Method)
        Reg1(0x29, "calli", IlOperandKind.Sig)
        Reg1(0x2A, "ret", IlOperandKind.None)
        Reg1(0x2B, "br.s", IlOperandKind.ShortBr)
        Reg1(0x2C, "brfalse.s", IlOperandKind.ShortBr)
        Reg1(0x2D, "brtrue.s", IlOperandKind.ShortBr)
        Reg1(0x2E, "beq.s", IlOperandKind.ShortBr)
        Reg1(0x2F, "bge.s", IlOperandKind.ShortBr)
        Reg1(0x30, "bgt.s", IlOperandKind.ShortBr)
        Reg1(0x31, "ble.s", IlOperandKind.ShortBr)
        Reg1(0x32, "blt.s", IlOperandKind.ShortBr)
        Reg1(0x33, "bne.un.s", IlOperandKind.ShortBr)
        Reg1(0x34, "bge.un.s", IlOperandKind.ShortBr)
        Reg1(0x35, "bgt.un.s", IlOperandKind.ShortBr)
        Reg1(0x36, "ble.un.s", IlOperandKind.ShortBr)
        Reg1(0x37, "blt.un.s", IlOperandKind.ShortBr)
        Reg1(0x38, "br", IlOperandKind.Br4)
        Reg1(0x39, "brfalse", IlOperandKind.Br4)
        Reg1(0x3A, "brtrue", IlOperandKind.Br4)
        Reg1(0x3B, "beq", IlOperandKind.Br4)
        Reg1(0x3C, "bge", IlOperandKind.Br4)
        Reg1(0x3D, "bgt", IlOperandKind.Br4)
        Reg1(0x3E, "ble", IlOperandKind.Br4)
        Reg1(0x3F, "blt", IlOperandKind.Br4)
        Reg1(0x40, "bne.un", IlOperandKind.Br4)
        Reg1(0x41, "bge.un", IlOperandKind.Br4)
        Reg1(0x42, "bgt.un", IlOperandKind.Br4)
        Reg1(0x43, "ble.un", IlOperandKind.Br4)
        Reg1(0x44, "blt.un", IlOperandKind.Br4)
        Reg1(0x45, "switch", IlOperandKind.Switch)
        Reg1(0x46, "ldind.i1", IlOperandKind.None)
        Reg1(0x47, "ldind.u1", IlOperandKind.None)
        Reg1(0x48, "ldind.i2", IlOperandKind.None)
        Reg1(0x49, "ldind.u2", IlOperandKind.None)
        Reg1(0x4A, "ldind.i4", IlOperandKind.None)
        Reg1(0x4B, "ldind.u4", IlOperandKind.None)
        Reg1(0x4C, "ldind.i8", IlOperandKind.None)
        Reg1(0x4D, "ldind.i", IlOperandKind.None)
        Reg1(0x4E, "ldind.r4", IlOperandKind.None)
        Reg1(0x4F, "ldind.r8", IlOperandKind.None)
        Reg1(0x50, "ldind.ref", IlOperandKind.None)
        Reg1(0x51, "stind.ref", IlOperandKind.None)
        Reg1(0x52, "stind.i1", IlOperandKind.None)
        Reg1(0x53, "stind.i2", IlOperandKind.None)
        Reg1(0x54, "stind.i4", IlOperandKind.None)
        Reg1(0x55, "stind.i8", IlOperandKind.None)
        Reg1(0x56, "stind.r4", IlOperandKind.None)
        Reg1(0x57, "stind.r8", IlOperandKind.None)
        Reg1(0x58, "add", IlOperandKind.None)
        Reg1(0x59, "sub", IlOperandKind.None)
        Reg1(0x5A, "mul", IlOperandKind.None)
        Reg1(0x5B, "div", IlOperandKind.None)
        Reg1(0x5C, "div.un", IlOperandKind.None)
        Reg1(0x5D, "rem", IlOperandKind.None)
        Reg1(0x5E, "rem.un", IlOperandKind.None)
        Reg1(0x5F, "and", IlOperandKind.None)
        Reg1(0x60, "or", IlOperandKind.None)
        Reg1(0x61, "xor", IlOperandKind.None)
        Reg1(0x62, "shl", IlOperandKind.None)
        Reg1(0x63, "shr", IlOperandKind.None)
        Reg1(0x64, "shr.un", IlOperandKind.None)
        Reg1(0x65, "neg", IlOperandKind.None)
        Reg1(0x66, "not", IlOperandKind.None)
        Reg1(0x67, "conv.i1", IlOperandKind.None)
        Reg1(0x68, "conv.i2", IlOperandKind.None)
        Reg1(0x69, "conv.i4", IlOperandKind.None)
        Reg1(0x6A, "conv.i8", IlOperandKind.None)
        Reg1(0x6B, "conv.r4", IlOperandKind.None)
        Reg1(0x6C, "conv.r8", IlOperandKind.None)
        Reg1(0x6D, "conv.u4", IlOperandKind.None)
        Reg1(0x6E, "conv.u8", IlOperandKind.None)
        Reg1(0x6F, "callvirt", IlOperandKind.Method)
        Reg1(0x70, "cpobj", IlOperandKind.Type)
        Reg1(0x71, "ldobj", IlOperandKind.Type)
        Reg1(0x72, "ldstr", IlOperandKind.Str)
        Reg1(0x73, "newobj", IlOperandKind.NewObj)
        Reg1(0x74, "castclass", IlOperandKind.Type)
        Reg1(0x75, "isinst", IlOperandKind.Type)
        Reg1(0x76, "conv.r.un", IlOperandKind.None)
        Reg1(0x79, "unbox", IlOperandKind.Type)
        Reg1(0x7A, "throw", IlOperandKind.None)
        Reg1(0x7B, "ldfld", IlOperandKind.Field)
        Reg1(0x7C, "ldflda", IlOperandKind.Field)
        Reg1(0x7D, "stfld", IlOperandKind.Field)
        Reg1(0x7E, "ldsfld", IlOperandKind.Field)
        Reg1(0x7F, "ldsflda", IlOperandKind.Field)
        Reg1(0x80, "stsfld", IlOperandKind.Field)
        Reg1(0x81, "stobj", IlOperandKind.Type)
        Reg1(0x82, "conv.ovf.i1.un", IlOperandKind.None)
        Reg1(0x83, "conv.ovf.i2.un", IlOperandKind.None)
        Reg1(0x84, "conv.ovf.i4.un", IlOperandKind.None)
        Reg1(0x85, "conv.ovf.i8.un", IlOperandKind.None)
        Reg1(0x86, "conv.ovf.u1.un", IlOperandKind.None)
        Reg1(0x87, "conv.ovf.u2.un", IlOperandKind.None)
        Reg1(0x88, "conv.ovf.u4.un", IlOperandKind.None)
        Reg1(0x89, "conv.ovf.u8.un", IlOperandKind.None)
        Reg1(0x8A, "conv.ovf.i.un", IlOperandKind.None)
        Reg1(0x8B, "conv.ovf.u.un", IlOperandKind.None)
        Reg1(0x8C, "box", IlOperandKind.Type)
        Reg1(0x8D, "newarr", IlOperandKind.Type)
        Reg1(0x8E, "ldlen", IlOperandKind.None)
        Reg1(0x8F, "ldelema", IlOperandKind.Type)
        Reg1(0x90, "ldelem.i1", IlOperandKind.None)
        Reg1(0x91, "ldelem.u1", IlOperandKind.None)
        Reg1(0x92, "ldelem.i2", IlOperandKind.None)
        Reg1(0x93, "ldelem.u2", IlOperandKind.None)
        Reg1(0x94, "ldelem.i4", IlOperandKind.None)
        Reg1(0x95, "ldelem.u4", IlOperandKind.None)
        Reg1(0x96, "ldelem.i8", IlOperandKind.None)
        Reg1(0x97, "ldelem.i", IlOperandKind.None)
        Reg1(0x98, "ldelem.r4", IlOperandKind.None)
        Reg1(0x99, "ldelem.r8", IlOperandKind.None)
        Reg1(0x9A, "ldelem.ref", IlOperandKind.None)
        Reg1(0x9B, "stelem.i", IlOperandKind.None)
        Reg1(0x9C, "stelem.i1", IlOperandKind.None)
        Reg1(0x9D, "stelem.i2", IlOperandKind.None)
        Reg1(0x9E, "stelem.i4", IlOperandKind.None)
        Reg1(0x9F, "stelem.i8", IlOperandKind.None)
        Reg1(0xA0, "stelem.r4", IlOperandKind.None)
        Reg1(0xA1, "stelem.r8", IlOperandKind.None)
        Reg1(0xA2, "stelem.ref", IlOperandKind.None)
        Reg1(0xA3, "ldelem", IlOperandKind.Type)
        Reg1(0xA4, "stelem", IlOperandKind.Type)
        Reg1(0xA5, "unbox.any", IlOperandKind.Type)
        Reg1(0xB3, "conv.ovf.i1", IlOperandKind.None)
        Reg1(0xB4, "conv.ovf.u1", IlOperandKind.None)
        Reg1(0xB5, "conv.ovf.i2", IlOperandKind.None)
        Reg1(0xB6, "conv.ovf.u2", IlOperandKind.None)
        Reg1(0xB7, "conv.ovf.i4", IlOperandKind.None)
        Reg1(0xB8, "conv.ovf.u4", IlOperandKind.None)
        Reg1(0xB9, "conv.ovf.i8", IlOperandKind.None)
        Reg1(0xBA, "conv.ovf.u8", IlOperandKind.None)
        Reg1(0xC2, "refanyval", IlOperandKind.Type)
        Reg1(0xC3, "ckfinite", IlOperandKind.None)
        Reg1(0xC6, "mkrefany", IlOperandKind.Type)
        Reg1(0xD0, "ldtoken", IlOperandKind.Tok)
        Reg1(0xD1, "conv.u2", IlOperandKind.None)
        Reg1(0xD2, "conv.u1", IlOperandKind.None)
        Reg1(0xD3, "conv.i", IlOperandKind.None)
        Reg1(0xD4, "conv.ovf.i", IlOperandKind.None)
        Reg1(0xD5, "conv.ovf.u", IlOperandKind.None)
        Reg1(0xD6, "add.ovf", IlOperandKind.None)
        Reg1(0xD7, "add.ovf.un", IlOperandKind.None)
        Reg1(0xD8, "mul.ovf", IlOperandKind.None)
        Reg1(0xD9, "mul.ovf.un", IlOperandKind.None)
        Reg1(0xDA, "sub.ovf", IlOperandKind.None)
        Reg1(0xDB, "sub.ovf.un", IlOperandKind.None)
        Reg1(0xDC, "endfinally", IlOperandKind.None)
        Reg1(0xDD, "leave", IlOperandKind.Br4)
        Reg1(0xDE, "leave.s", IlOperandKind.ShortBr)
        Reg1(0xDF, "stind.i", IlOperandKind.None)
        Reg1(0xE0, "conv.u", IlOperandKind.None)

        // 2-byte ECMA-335 opcodes (0xFE 0x00 .. 0xFE 0x1E)
        RegFe(0x00, "arglist", IlOperandKind.None)
        RegFe(0x01, "ceq", IlOperandKind.None)
        RegFe(0x02, "cgt", IlOperandKind.None)
        RegFe(0x03, "cgt.un", IlOperandKind.None)
        RegFe(0x04, "clt", IlOperandKind.None)
        RegFe(0x05, "clt.un", IlOperandKind.None)
        RegFe(0x06, "ldftn", IlOperandKind.Method)
        RegFe(0x07, "ldvirtftn", IlOperandKind.Method)
        RegFe(0x09, "ldarg", IlOperandKind.Var2)
        RegFe(0x0A, "ldarga", IlOperandKind.Var2)
        RegFe(0x0B, "starg", IlOperandKind.Var2)
        RegFe(0x0C, "ldloc", IlOperandKind.Var2)
        RegFe(0x0D, "ldloca", IlOperandKind.Var2)
        RegFe(0x0E, "stloc", IlOperandKind.Var2)
        RegFe(0x0F, "localloc", IlOperandKind.None)
        RegFe(0x11, "endfilter", IlOperandKind.None)
        RegFe(0x12, "unaligned.", IlOperandKind.I1)
        RegFe(0x13, "volatile.", IlOperandKind.None)
        RegFe(0x14, "tail.", IlOperandKind.None)
        RegFe(0x15, "initobj", IlOperandKind.Type)
        RegFe(0x16, "constrained.", IlOperandKind.Type)
        RegFe(0x17, "cpblk", IlOperandKind.None)
        RegFe(0x18, "initblk", IlOperandKind.None)
        RegFe(0x1A, "rethrow", IlOperandKind.None)
        RegFe(0x1C, "sizeof", IlOperandKind.Type)
        RegFe(0x1D, "refanytype", IlOperandKind.None)
        RegFe(0x1E, "readonly.", IlOperandKind.None)

        initialized = true
    }

    static func Reg1(code: int, name: string, kind: int) {
        singleNames[code] = name
        singleKinds[code] = kind
    }

    static func RegFe(code: int, name: string, kind: int) {
        feNames[code] = name
        feKinds[code] = kind
    }

    static func LookupSingleName(code: int): string {
        EnsureTables()
        return singleNames[code]
    }

    static func LookupSingleKind(code: int): int {
        EnsureTables()
        return singleKinds[code]
    }

    static func LookupFeName(code: int): string {
        EnsureTables()
        return feNames[code]
    }

    static func LookupFeKind(code: int): int {
        EnsureTables()
        return feKinds[code]
    }

    static func RequireMethod(owner: Type, methodName: string): MethodInfo {
        flags := BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Static | BindingFlags.Instance | BindingFlags.DeclaredOnly
        method := owner.GetMethod(methodName, flags)
        if method == null {
            throw new InvalidOperationException("Method '" + owner.FullName + "::" + methodName + "' was not found.")
        }
        return method
    }

    static func Disassemble(owner: Type, methodName: string): IlDisassembly {
        return DisassembleMethod(RequireMethod(owner, methodName))
    }

    static func DisassembleMethod(method: MethodBase): IlDisassembly {
        EnsureTables()
        body := method.GetMethodBody()
        if body == null {
            throw new InvalidOperationException("Method '" + FormatMember(method) + "' has no IL method body.")
        }
        il := body.GetILAsByteArray()
        if il == null {
            throw new InvalidOperationException("Method '" + FormatMember(method) + "' returned a null IL byte array.")
        }

        mod := method.Module
        typeGenArgs := Type.EmptyTypes
        if method.DeclaringType != null && method.DeclaringType.IsGenericType {
            typeGenArgs = method.DeclaringType.GetGenericArguments()
        }
        methodGenArgs := Type.EmptyTypes
        if method.IsGenericMethod {
            methodGenArgs = method.GetGenericArguments()
        }

        instructions := new List<IlInstruction>()
        pos := 0
        len := il.Length
        while pos < len {
            offset := pos
            b0 := (int)il[pos]
            pos += 1

            opcodeValue := b0
            opName := ""
            opKind := IlOperandKind.Unknown
            if b0 == 0xFE {
                if pos >= len {
                    throw new InvalidOperationException("Truncated 0xFE opcode at IL offset " + offset.ToString())
                }
                b1 := (int)il[pos]
                pos += 1
                opcodeValue = 0xFE00 | b1
                opName = feNames[b1]
                opKind = feKinds[b1]
            } else {
                opName = singleNames[b0]
                opKind = singleKinds[b0]
            }

            if opKind == IlOperandKind.Unknown {
                throw new InvalidOperationException("Unknown CIL opcode 0x" + opcodeValue.ToString("X") + " at IL offset " + offset.ToString() + " in " + FormatMember(method))
            }

            operand := ""
            token := 0

            if opKind == IlOperandKind.None {
                operand = ""
            } else if opKind == IlOperandKind.ShortBr {
                raw := (int)il[pos]
                pos += 1
                delta := raw >= 128 ? raw - 256 : raw
                target := pos + delta
                operand = "IL_" + target.ToString("x4")
            } else if opKind == IlOperandKind.I1 {
                raw := (int)il[pos]
                pos += 1
                signedVal := raw >= 128 ? raw - 256 : raw
                operand = signedVal.ToString()
            } else if opKind == IlOperandKind.Var1 {
                varIdx := (int)il[pos]
                pos += 1
                operand = varIdx.ToString()
            } else if opKind == IlOperandKind.Var2 {
                varIdx := (int)BitConverter.ToUInt16(il, pos)
                pos += 2
                operand = varIdx.ToString()
            } else if opKind == IlOperandKind.Br4 {
                delta := BitConverter.ToInt32(il, pos)
                pos += 4
                target := pos + delta
                operand = "IL_" + target.ToString("x4")
            } else if opKind == IlOperandKind.I4 {
                val := BitConverter.ToInt32(il, pos)
                pos += 4
                operand = val.ToString()
            } else if opKind == IlOperandKind.R4 {
                val := BitConverter.ToSingle(il, pos)
                pos += 4
                operand = val.ToString()
            } else if opKind == IlOperandKind.I8 {
                val := BitConverter.ToInt64(il, pos)
                pos += 8
                operand = val.ToString()
            } else if opKind == IlOperandKind.R8 {
                val := BitConverter.ToDouble(il, pos)
                pos += 8
                operand = val.ToString()
            } else if opKind == IlOperandKind.Method {
                token = BitConverter.ToInt32(il, pos)
                pos += 4
                resolved := mod.ResolveMethod(token, typeGenArgs, methodGenArgs)
                operand = resolved != null ? FormatMember(resolved) : "0x" + token.ToString("x8")
            } else if opKind == IlOperandKind.NewObj {
                token = BitConverter.ToInt32(il, pos)
                pos += 4
                resolved := mod.ResolveMethod(token, typeGenArgs, methodGenArgs)
                if resolved != null && resolved.DeclaringType != null {
                    operand = FormatType(resolved.DeclaringType)
                } else {
                    operand = "0x" + token.ToString("x8")
                }
            } else if opKind == IlOperandKind.Type {
                token = BitConverter.ToInt32(il, pos)
                pos += 4
                resolved := mod.ResolveType(token, typeGenArgs, methodGenArgs)
                operand = resolved != null ? FormatType(resolved) : "0x" + token.ToString("x8")
            } else if opKind == IlOperandKind.Field {
                token = BitConverter.ToInt32(il, pos)
                pos += 4
                resolved := mod.ResolveField(token, typeGenArgs, methodGenArgs)
                operand = resolved != null ? FormatField(resolved) : "0x" + token.ToString("x8")
            } else if opKind == IlOperandKind.Str {
                token = BitConverter.ToInt32(il, pos)
                pos += 4
                resolved := mod.ResolveString(token)
                operand = "\"" + resolved + "\""
            } else if opKind == IlOperandKind.Sig {
                token = BitConverter.ToInt32(il, pos)
                pos += 4
                operand = "sig(0x" + token.ToString("x8") + ")"
            } else if opKind == IlOperandKind.Tok {
                token = BitConverter.ToInt32(il, pos)
                pos += 4
                resolved := mod.ResolveMember(token, typeGenArgs, methodGenArgs)
                operand = resolved != null ? FormatAnyMember(resolved) : "0x" + token.ToString("x8")
            } else if opKind == IlOperandKind.Switch {
                count := BitConverter.ToInt32(il, pos)
                pos += 4
                basePos := pos + count * 4
                sb := new StringBuilder()
                sb.Append("(")
                k := 0
                while k < count {
                    if k > 0 {
                        sb.Append(", ")
                    }
                    delta := BitConverter.ToInt32(il, pos)
                    pos += 4
                    target := basePos + delta
                    sb.Append("IL_")
                    sb.Append(target.ToString("x4"))
                    k += 1
                }
                sb.Append(")")
                operand = sb.ToString()
            }

            instructions.Add(new IlInstruction(offset, opcodeValue, opName, operand, token))
        }

        return new IlDisassembly(FormatMember(method), instructions)
    }

    static func FormatType(t: Type): string {
        if t.IsByRef {
            elem := t.GetElementType()
            return elem != null ? FormatType(elem) + "&" : t.Name
        }
        if t.IsPointer {
            elem := t.GetElementType()
            return elem != null ? FormatType(elem) + "*" : t.Name
        }
        if t.IsArray {
            elem := t.GetElementType()
            return elem != null ? FormatType(elem) + "[]" : t.Name
        }
        if t.IsGenericParameter {
            return t.Name
        }

        baseName := ""
        if t.DeclaringType != null {
            baseName = FormatType(t.DeclaringType) + "+" + StripArity(t.Name)
        } else if t.Namespace != null && t.Namespace.Length > 0 {
            baseName = t.Namespace + "." + StripArity(t.Name)
        } else {
            baseName = StripArity(t.Name)
        }

        if t.IsGenericType {
            args := t.GetGenericArguments()
            sb := new StringBuilder()
            sb.Append(baseName)
            sb.Append("<")
            i := 0
            while i < args.Length {
                if i > 0 {
                    sb.Append(", ")
                }
                sb.Append(FormatType(args[i]))
                i += 1
            }
            sb.Append(">")
            return sb.ToString()
        }

        return baseName
    }

    static func StripArity(name: string): string {
        tick := name.IndexOf('`')
        if tick >= 0 {
            return name.Substring(0, tick)
        }
        return name
    }

    static func FormatMember(member: MethodBase): string {
        owner := member.DeclaringType != null ? FormatType(member.DeclaringType) : "<global>"
        name := member.Name
        if member.IsGenericMethod {
            args := member.GetGenericArguments()
            sb := new StringBuilder()
            sb.Append(owner)
            sb.Append("::")
            sb.Append(name)
            sb.Append("<")
            i := 0
            while i < args.Length {
                if i > 0 {
                    sb.Append(", ")
                }
                sb.Append(FormatType(args[i]))
                i += 1
            }
            sb.Append(">")
            return sb.ToString()
        }
        return owner + "::" + name
    }

    static func FormatField(field: FieldInfo): string {
        owner := field.DeclaringType != null ? FormatType(field.DeclaringType) : "<global>"
        return owner + "::" + field.Name
    }

    static func FormatAnyMember(member: MemberInfo): string {
        if member is Type {
            return FormatType((Type)member)
        }
        if member is MethodBase {
            return FormatMember((MethodBase)member)
        }
        if member is FieldInfo {
            return FormatField((FieldInfo)member)
        }
        owner := member.DeclaringType != null ? FormatType(member.DeclaringType) : "<global>"
        return owner + "::" + member.Name
    }
}
