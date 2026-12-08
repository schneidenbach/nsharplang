namespace NSharpLang.MetadataAbiContracts.Tests

import System
import System.Collections.Generic
import System.IO
import System.Reflection.Metadata
import System.Reflection.Metadata.Ecma335
import System.Reflection.PortableExecutable
import System.Text

// ─── RAW PE METADATA INSPECTOR ────────────────────────────────────────────────────────────────
//
// Reads emitted .NET PE assemblies directly through `System.Reflection.Metadata.PEReader` and
// `MetadataReader`, without loading the assembly into the CLR runtime. Every fact is extracted
// into managed snapshot objects before the `PEReader` and stream are disposed in `finally`.

class PeCustomAttributeFact {
    AttributeFullName: string
    BlobBytes: byte[]

    constructor(attributeFullName: string, blobBytes: byte[]) {
        AttributeFullName = attributeFullName
        BlobBytes = blobBytes
    }

    func BlobHex(): string {
        return PeFormatHex(BlobBytes)
    }
}

class PeParameterFact {
    SequenceNumber: int
    Name: string
    Attributes: int
    CustomAttributes: List<PeCustomAttributeFact>

    constructor(sequenceNumber: int, name: string, attributes: int, customAttributes: List<PeCustomAttributeFact>) {
        SequenceNumber = sequenceNumber
        Name = name
        Attributes = attributes
        CustomAttributes = customAttributes
    }

    func HasAttribute(fullName: string): bool {
        return PeHasAttribute(CustomAttributes, fullName)
    }

    func NullableAttributeFlags(): string {
        return PeDecodeNullableAttributeFlags(CustomAttributes)
    }
}

class PeMethodFact {
    Name: string
    Attributes: int
    ImplAttributes: int
    IsPinvokeImpl: bool
    PinvokeEntryPoint: string
    PinvokeModule: string
    CustomAttributes: List<PeCustomAttributeFact>
    Parameters: List<PeParameterFact>

    constructor(
        name: string,
        attributes: int,
        implAttributes: int,
        isPinvokeImpl: bool,
        pinvokeEntryPoint: string,
        pinvokeModule: string,
        customAttributes: List<PeCustomAttributeFact>,
        parameters: List<PeParameterFact>
    ) {
        Name = name
        Attributes = attributes
        ImplAttributes = implAttributes
        IsPinvokeImpl = isPinvokeImpl
        PinvokeEntryPoint = pinvokeEntryPoint
        PinvokeModule = pinvokeModule
        CustomAttributes = customAttributes
        Parameters = parameters
    }

    func VisibilityName(): string {
        // MethodAttributes.MemberAccessMask = 0x0007
        // 0 = PrivateScope, 1 = Private, 2 = FamANDAssem, 3 = Assembly, 4 = Family, 5 = FamORAssem, 6 = Public
        access := Attributes & 7
        if access == 1 {
            return "Private"
        }
        if access == 2 {
            return "FamANDAssem"
        }
        if access == 3 {
            return "Assembly"
        }
        if access == 4 {
            return "Family"
        }
        if access == 5 {
            return "FamORAssem"
        }
        if access == 6 {
            return "Public"
        }
        return "PrivateScope"
    }

    func HasAttribute(fullName: string): bool {
        return PeHasAttribute(CustomAttributes, fullName)
    }

    func ReturnParameter(): PeParameterFact? {
        for param in Parameters {
            if param.SequenceNumber == 0 {
                return param
            }
        }
        return null
    }

    func ParameterAt(sequenceNumber: int): PeParameterFact? {
        for param in Parameters {
            if param.SequenceNumber == sequenceNumber {
                return param
            }
        }
        return null
    }

    func ReturnNullableFlags(): string {
        retParam := ReturnParameter()
        if retParam != null {
            flags := retParam.NullableAttributeFlags()
            if flags != "<none>" {
                return flags
            }
        }
        // Fallback: check NullableAttribute on the method itself (unlikely for return, but informative)
        return "<none>"
    }
}

class PeTypeFact {
    FullName: string
    Attributes: int
    CustomAttributes: List<PeCustomAttributeFact>
    Interfaces: List<string>
    Methods: List<PeMethodFact>

    constructor(
        fullName: string,
        attributes: int,
        customAttributes: List<PeCustomAttributeFact>,
        interfaces: List<string>,
        methods: List<PeMethodFact>
    ) {
        FullName = fullName
        Attributes = attributes
        CustomAttributes = customAttributes
        Interfaces = interfaces
        Methods = methods
    }

    func VisibilityName(): string {
        // TypeAttributes.VisibilityMask = 0x00000007
        // 0 = NotPublic, 1 = Public, 2 = NestedPublic, 3 = NestedPrivate, 4 = NestedFamily,
        // 5 = NestedAssembly, 6 = NestedFamANDAssem, 7 = NestedFamORAssem
        vis := Attributes & 7
        if vis == 0 {
            return "NotPublic"
        }
        if vis == 1 {
            return "Public"
        }
        if vis == 2 {
            return "NestedPublic"
        }
        if vis == 3 {
            return "NestedPrivate"
        }
        if vis == 4 {
            return "NestedFamily"
        }
        if vis == 5 {
            return "NestedAssembly"
        }
        if vis == 6 {
            return "NestedFamANDAssem"
        }
        return "NestedFamORAssem"
    }

    func LayoutName(): string {
        // TypeAttributes.LayoutMask = 0x00000018
        // 0x00 = AutoLayout, 0x08 = SequentialLayout, 0x10 = ExplicitLayout
        layout := Attributes & 24
        if layout == 8 {
            return "SequentialLayout"
        }
        if layout == 16 {
            return "ExplicitLayout"
        }
        return "AutoLayout"
    }

    func HasAttribute(fullName: string): bool {
        return PeHasAttribute(CustomAttributes, fullName)
    }

    func FindAttribute(fullName: string): PeCustomAttributeFact? {
        for attr in CustomAttributes {
            if attr.AttributeFullName == fullName {
                return attr
            }
        }
        return null
    }

    func FindMethod(name: string): PeMethodFact? {
        for method in Methods {
            if method.Name == name {
                return method
            }
        }
        return null
    }

    func HasInterfaceContaining(token: string): bool {
        for iface in Interfaces {
            if iface.Contains(token, StringComparison.Ordinal) {
                return true
            }
        }
        return false
    }
}

class PeAbiSnapshot {
    AssemblyReferences: List<string>
    AssemblyCustomAttributes: List<PeCustomAttributeFact>
    Types: Dictionary<string, PeTypeFact>

    constructor(
        assemblyReferences: List<string>,
        assemblyCustomAttributes: List<PeCustomAttributeFact>,
        types: Dictionary<string, PeTypeFact>
    ) {
        AssemblyReferences = assemblyReferences
        AssemblyCustomAttributes = assemblyCustomAttributes
        Types = types
    }

    func RequireType(fullName: string): PeTypeFact {
        if Types.ContainsKey(fullName) {
            return Types[fullName]
        }
        throw new InvalidOperationException("Type '" + fullName + "' not found in PE metadata.")
    }

    func HasAssemblyReference(name: string): bool {
        for asmRef in AssemblyReferences {
            if asmRef == name {
                return true
            }
        }
        return false
    }

    func HasAssemblyAttribute(fullName: string): bool {
        return PeHasAttribute(AssemblyCustomAttributes, fullName)
    }
}

// ─── METADATA READER EXTRACTION ───────────────────────────────────────────────────────────────

func PeInspectAssembly(assemblyPath: string): PeAbiSnapshot {
    bytes := File.ReadAllBytes(assemblyPath)
    stream := new MemoryStream(bytes, false)
    peReader: PEReader? = null
    try {
        peReader = new PEReader(stream, PEStreamOptions.PrefetchMetadata)
        if !peReader.HasMetadata {
            throw new InvalidOperationException("Assembly has no CLI metadata: " + assemblyPath)
        }

        reader := peReader.GetMetadataReader()

        // 1. Assembly references
        asmRefs := new List<string>()
        asmRefCount := reader.AssemblyReferences.Count
        asmRow := 1
        while asmRow <= asmRefCount {
            asmRef := reader.GetAssemblyReference(MetadataTokens.AssemblyReferenceHandle(asmRow))
            asmRefs.Add(reader.GetString(asmRef.Name))
            asmRow = asmRow + 1
        }
        asmRefs.Sort(StringComparer.Ordinal)

        // 2. Group all custom attributes by parent token (int) in one table pass.
        attrsByParent := new Dictionary<int, List<PeCustomAttributeFact>>()
        attrCount := reader.CustomAttributes.Count
        attrRow := 1
        while attrRow <= attrCount {
            attr := reader.GetCustomAttribute(MetadataTokens.CustomAttributeHandle(attrRow))
            parentToken := MetadataTokens.GetToken(attr.Parent)
            attrTypeName := PeResolveAttributeTypeName(reader, attr.Constructor)
            blobBytes := reader.GetBlobBytes(attr.Value)
            fact := new PeCustomAttributeFact(attrTypeName, blobBytes)
            if !attrsByParent.ContainsKey(parentToken) {
                attrsByParent[parentToken] = new List<PeCustomAttributeFact>()
            }
            attrsByParent[parentToken].Add(fact)
            attrRow = attrRow + 1
        }

        // Assembly-level attributes
        asmHandle: EntityHandle = EntityHandle.AssemblyDefinition
        asmAttrs := PeGetAttributesForToken(attrsByParent, MetadataTokens.GetToken(asmHandle))

        // 3. Type definitions
        types := new Dictionary<string, PeTypeFact>(StringComparer.Ordinal)
        typeCount := reader.TypeDefinitions.Count
        typeRow := 1
        while typeRow <= typeCount {
            typeHandle := MetadataTokens.TypeDefinitionHandle(typeRow)
            typeDef := reader.GetTypeDefinition(typeHandle)
            typeFullName := PeQualifiedName(reader.GetString(typeDef.Namespace), reader.GetString(typeDef.Name))

            typeEntityHandle: EntityHandle = typeHandle
            typeAttrs := PeGetAttributesForToken(attrsByParent, MetadataTokens.GetToken(typeEntityHandle))

            // Interfaces implemented by this type
            interfaces := new List<string>()
            for implHandle in typeDef.GetInterfaceImplementations() {
                impl := reader.GetInterfaceImplementation(implHandle)
                interfaces.Add(PeResolveInterfaceName(reader, impl.Interface))
            }

            // Methods declared by this type
            methods := new List<PeMethodFact>()
            for methodHandle in typeDef.GetMethods() {
                methodDef := reader.GetMethodDefinition(methodHandle)
                methodName := reader.GetString(methodDef.Name)
                methodFlags := Convert.ToInt32(methodDef.Attributes)
                implFlags := Convert.ToInt32(methodDef.ImplAttributes)
                isPinvoke := (methodFlags & 8192) != 0 // MethodAttributes.PinvokeImpl = 0x2000

                entryPoint := ""
                moduleName := ""
                if isPinvoke {
                    methodImport := methodDef.GetImport()
                    if !methodImport.Name.IsNil {
                        entryPoint = reader.GetString(methodImport.Name)
                    }
                    if !methodImport.Module.IsNil {
                        modRef := reader.GetModuleReference(methodImport.Module)
                        moduleName = reader.GetString(modRef.Name)
                    }
                }

                methodEntityHandle: EntityHandle = methodHandle
                methodAttrs := PeGetAttributesForToken(attrsByParent, MetadataTokens.GetToken(methodEntityHandle))

                parameters := new List<PeParameterFact>()
                for paramHandle in methodDef.GetParameters() {
                    param := reader.GetParameter(paramHandle)
                    paramName := reader.GetString(param.Name)
                    paramEntityHandle: EntityHandle = paramHandle
                    paramAttrs := PeGetAttributesForToken(attrsByParent, MetadataTokens.GetToken(paramEntityHandle))
                    parameters.Add(new PeParameterFact(param.SequenceNumber, paramName, Convert.ToInt32(param.Attributes), paramAttrs))
                }

                methods.Add(new PeMethodFact(methodName, methodFlags, implFlags, isPinvoke, entryPoint, moduleName, methodAttrs, parameters))
            }

            types[typeFullName] = new PeTypeFact(typeFullName, Convert.ToInt32(typeDef.Attributes), typeAttrs, interfaces, methods)
            typeRow = typeRow + 1
        }

        return new PeAbiSnapshot(asmRefs, asmAttrs, types)
    } finally {
        if peReader != null {
            peReader.Dispose()
        }
        stream.Dispose()
    }
}

func PeGetAttributesForToken(attrsByParent: Dictionary<int, List<PeCustomAttributeFact>>, token: int): List<PeCustomAttributeFact> {
    if attrsByParent.ContainsKey(token) {
        return attrsByParent[token]
    }
    return new List<PeCustomAttributeFact>()
}

func PeQualifiedName(ns: string, name: string): string {
    if ns.Length == 0 {
        return name
    }
    return ns + "." + name
}

func PeResolveAttributeTypeName(reader: MetadataReader, ctorHandle: EntityHandle): string {
    if ctorHandle.Kind == HandleKind.MemberReference {
        memberRef := reader.GetMemberReference(MetadataTokens.MemberReferenceHandle(MetadataTokens.GetRowNumber(ctorHandle)))
        return PeResolveTypeHandleName(reader, memberRef.Parent)
    }
    if ctorHandle.Kind == HandleKind.MethodDefinition {
        methodDef := reader.GetMethodDefinition(MetadataTokens.MethodDefinitionHandle(MetadataTokens.GetRowNumber(ctorHandle)))
        declType := reader.GetTypeDefinition(methodDef.GetDeclaringType())
        return PeQualifiedName(reader.GetString(declType.Namespace), reader.GetString(declType.Name))
    }
    return "<unknown-ctor-kind>"
}

func PeResolveTypeHandleName(reader: MetadataReader, handle: EntityHandle): string {
    if handle.Kind == HandleKind.TypeReference {
        typeRef := reader.GetTypeReference(MetadataTokens.TypeReferenceHandle(MetadataTokens.GetRowNumber(handle)))
        return PeQualifiedName(reader.GetString(typeRef.Namespace), reader.GetString(typeRef.Name))
    }
    if handle.Kind == HandleKind.TypeDefinition {
        typeDef := reader.GetTypeDefinition(MetadataTokens.TypeDefinitionHandle(MetadataTokens.GetRowNumber(handle)))
        return PeQualifiedName(reader.GetString(typeDef.Namespace), reader.GetString(typeDef.Name))
    }
    if handle.Kind == HandleKind.TypeSpecification {
        return PeDecodeTypeSpecHead(reader, MetadataTokens.TypeSpecificationHandle(MetadataTokens.GetRowNumber(handle)))
    }
    return "<handle-kind:" + handle.Kind.ToString() + ">"
}

func PeResolveInterfaceName(reader: MetadataReader, handle: EntityHandle): string {
    return PeResolveTypeHandleName(reader, handle)
}

// Decodes a generic-instantiation TypeSpecification signature blob (ECMA-335 II.23.2.12):
//   0x15 (GENERICINST) (0x12 CLASS | 0x11 VALUETYPE) <TypeDefOrRefEncoded> <genArgCount> <args...>
// Returns "<GenericDefFullName>[...]" so we can identify e.g. `System.IEquatable`1`.
func PeDecodeTypeSpecHead(reader: MetadataReader, handle: TypeSpecificationHandle): string {
    typeSpec := reader.GetTypeSpecification(handle)
    blob := reader.GetBlobReader(typeSpec.Signature)
    if blob.RemainingBytes < 3 {
        return "<short-typespec>"
    }
    kind := Convert.ToInt32(blob.ReadByte())
    if kind == 21 { // ELEMENT_TYPE_GENERICINST (0x15)
        _classOrValue := blob.ReadByte()
        codedHandle := blob.ReadTypeHandle()
        headName := PeResolveTypeHandleName(reader, codedHandle)
        argCount := blob.ReadCompressedInteger()
        return headName + "<" + argCount.ToString() + " args>"
    }
    return "<typespec:0x" + PeByteHex(kind) + ">"
}

func PeHasAttribute(attributes: List<PeCustomAttributeFact>, fullName: string): bool {
    for attr in attributes {
        if attr.AttributeFullName == fullName {
            return true
        }
    }
    return false
}

// Decodes a `System.Runtime.CompilerServices.NullableAttribute` custom attribute blob:
//   - `NullableAttribute(byte)`   -> 01 00 <flag> 00 00                -> "[<flag>]"
//   - `NullableAttribute(byte[])` -> 01 00 <len:i32> <f0>..<fN> 00 00  -> "[<f0>, ..., <fN>]"
func PeDecodeNullableAttributeFlags(attributes: List<PeCustomAttributeFact>): string {
    for attr in attributes {
        if attr.AttributeFullName == "System.Runtime.CompilerServices.NullableAttribute" {
            blob := attr.BlobBytes
            if blob.Length == 5 && Convert.ToInt32(blob[0]) == 1 && Convert.ToInt32(blob[1]) == 0 {
                return "[" + Convert.ToInt32(blob[2]).ToString() + "]"
            }
            if blob.Length >= 8 && Convert.ToInt32(blob[0]) == 1 && Convert.ToInt32(blob[1]) == 0 {
                len := Convert.ToInt32(blob[2]) + (Convert.ToInt32(blob[3]) * 256) + (Convert.ToInt32(blob[4]) * 65536) + (Convert.ToInt32(blob[5]) * 16777216)
                if len >= 0 && 6 + len + 2 == blob.Length {
                    builder := new StringBuilder()
                    builder.Append('[')
                    i := 0
                    while i < len {
                        if i > 0 {
                            builder.Append(", ")
                        }
                        builder.Append(Convert.ToInt32(blob[6 + i]).ToString())
                        i = i + 1
                    }
                    builder.Append(']')
                    return builder.ToString()
                }
            }
            return "<malformed:" + PeFormatHex(blob) + ">"
        }
    }
    return "<none>"
}

// Decodes the ECMA-335 II.23.3 FieldOrPropType tag byte for a single boxed `object` fixed argument
// in a custom attribute constructor blob (`01 00 <elementTypeTag> <valueBytes...> 00 00`).
func PeDecodeBoxedObjectArgTag(blob: byte[]): string {
    if blob.Length < 5 || Convert.ToInt32(blob[0]) != 1 || Convert.ToInt32(blob[1]) != 0 {
        return "<invalid-blob:" + PeFormatHex(blob) + ">"
    }
    tag := Convert.ToInt32(blob[2])
    if tag == 12 { // 0x0C
        return "ELEMENT_TYPE_R4"
    }
    if tag == 13 { // 0x0D
        return "ELEMENT_TYPE_R8"
    }
    if tag == 8 { // 0x08
        return "ELEMENT_TYPE_I4"
    }
    if tag == 14 { // 0x0E
        return "ELEMENT_TYPE_STRING"
    }
    return "ELEMENT_TYPE_0x" + PeByteHex(tag)
}

func PeByteHex(value: int): string {
    digits := "0123456789ABCDEF"
    hi := (value / 16) % 16
    lo := value % 16
    return digits[hi].ToString() + digits[lo].ToString()
}

func PeFormatHex(bytes: byte[]): string {
    builder := new StringBuilder()
    index := 0
    while index < bytes.Length {
        if index > 0 {
            builder.Append(' ')
        }
        builder.Append(PeByteHex(Convert.ToInt32(bytes[index])))
        index = index + 1
    }
    return builder.ToString()
}
