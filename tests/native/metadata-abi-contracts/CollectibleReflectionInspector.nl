namespace NSharpLang.MetadataAbiContracts.Tests

import System
import System.Collections.Generic
import System.IO
import System.Reflection
import System.Runtime.CompilerServices
import System.Runtime.Loader

// ─── COLLECTIBLE ALC & NULLABILITYINFOCONTEXT INSPECTOR ───────────────────────────────────────
//
// Loads the emitted N# library into a collectible `AssemblyLoadContext` from an in-memory byte
// stream (never pinning into `AssemblyLoadContext.Default` and never locking the DLL on disk),
// reads runtime reflection + `NullabilityInfoContext` facts, and unloads the context in `finally`.

class ReflectionAbiSnapshot {
    WasCollectibleContext: bool
    ReturnNullability: Dictionary<string, string>
    MetricRecordImplementsIEquatable: bool
    BoxedFloatRuntimeArgType: string

    constructor(
        wasCollectibleContext: bool,
        returnNullability: Dictionary<string, string>,
        metricRecordImplementsIEquatable: bool,
        boxedFloatRuntimeArgType: string
    ) {
        WasCollectibleContext = wasCollectibleContext
        ReturnNullability = returnNullability
        MetricRecordImplementsIEquatable = metricRecordImplementsIEquatable
        BoxedFloatRuntimeArgType = boxedFloatRuntimeArgType
    }

    func ReturnState(methodName: string): string {
        if ReturnNullability.ContainsKey(methodName) {
            return ReturnNullability[methodName]
        }
        return "<missing>"
    }
}

class CollectibleReflectionInspector {
    [MethodImpl(MethodImplOptions.NoInlining)]
    static func Inspect(assemblyPath: string): ReflectionAbiSnapshot {
        assemblyBytes := File.ReadAllBytes(assemblyPath)
        alc := new AssemblyLoadContext("AbiMetadataInspection", true)
        stream := new MemoryStream(assemblyBytes, false)
        try {
            assembly := alc.LoadFromStream(stream)
            loadedContext := AssemblyLoadContext.GetLoadContext(assembly)
            isCollectible := loadedContext != null && loadedContext.IsCollectible && !Object.ReferenceEquals(loadedContext, AssemblyLoadContext.Default)

            // 1. NullabilityInfoContext on NullabilitySurface return parameters
            nullabilityMap := new Dictionary<string, string>(StringComparer.Ordinal)
            nullSurface := assembly.GetType("AbiFixture.NullabilitySurface")
            if nullSurface != null {
                ctx := new NullabilityInfoContext()
                methodNames := ["GetStrList", "GetDict", "GetList", "GetNullableString", "GetNonNullString"]
                for methodName in methodNames {
                    method := nullSurface.GetMethod(methodName, BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Instance | BindingFlags.Static)
                    if method == null {
                        nullabilityMap[methodName] = "<no-method>"
                    } else {
                        info := ctx.Create(method.get_ReturnParameter())
                        nullabilityMap[methodName] = DescribeNullability(info)
                    }
                }
            }

            // 2. record struct IEquatable<T> check
            implementsIEquatable := false
            metricType := assembly.GetType("AbiFixture.MetricRecord")
            if metricType != null {
                for iface in metricType.GetInterfaces() {
                    if iface.IsGenericType && iface.GetGenericTypeDefinition().FullName == "System.IEquatable`1" {
                        args := iface.GetGenericArguments()
                        if args.Length == 1 && args[0] == metricType {
                            implementsIEquatable = true
                        }
                    }
                }
            }

            // 3. Boxed float attribute runtime arg type via CustomAttributeData
            boxedArgType := "<missing>"
            carrierType := assembly.GetType("AbiFixture.BoxedFloatCarrier")
            if carrierType != null {
                for attrData in carrierType.GetCustomAttributesData() {
                    if attrData.AttributeType.FullName == "AbiFixture.PayloadAttribute" {
                        ctorArgs := attrData.ConstructorArguments
                        if ctorArgs.Count == 1 {
                            val := ctorArgs[0].Value
                            if val == null {
                                boxedArgType = "<null>"
                            } else {
                                boxedArgType = val.GetType().FullName ?? "<unknown>"
                            }
                        }
                    }
                }
            }

            return new ReflectionAbiSnapshot(isCollectible, nullabilityMap, implementsIEquatable, boxedArgType)
        } finally {
            stream.Dispose()
            alc.Unload()
        }
    }

    static func DescribeNullability(info: NullabilityInfo): string {
        text := StateWord(info.get_ReadState())
        arguments := info.get_GenericTypeArguments()
        if arguments != null && arguments.Length > 0 {
            text = text + "<"
            index := 0
            while index < arguments.Length {
                if index > 0 {
                    text = text + ","
                }
                text = text + DescribeNullability(arguments[index])
                index = index + 1
            }
            text = text + ">"
        }
        element := info.get_ElementType()
        if element != null {
            text = text + "[" + DescribeNullability(element) + "]"
        }
        return text
    }

    static func StateWord(state: NullabilityState): string {
        if state == NullabilityState.Nullable {
            return "?"
        }
        if state == NullabilityState.NotNull {
            return "!"
        }
        return "oblivious"
    }
}
