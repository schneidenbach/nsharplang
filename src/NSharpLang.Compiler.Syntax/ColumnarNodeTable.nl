namespace NSharpLang.Compiler.Columnar

class ColumnarNodeTable {
    kinds: int[]
    valueStarts: int[]
    valueLengths: int[]
    childStarts: int[]
    childCounts: int[]
    childIndices: int[]
    private childRevision: int
    spanStarts: int[]?
    spanLengths: int[]?
    bindingScope: ColumnarBindingScope?
    enclosingTypeName: string
    visibleTypeParameterNames: string[]
    additionalRootBindingNames: string[]

    Kinds: int[] => kinds
    ValueLengths: int[] => valueLengths
    ChildRevision: int => childRevision
    BindingScope: ColumnarBindingScope? => bindingScope
    EnclosingTypeName: string => enclosingTypeName
    VisibleTypeParameterNames: string[] => visibleTypeParameterNames

    constructor(kindsValue: int[], valueStartsValue: int[], valueLengthsValue: int[], childStartsValue: int[], childCountsValue: int[], childIndicesValue: int[], spanStartsValue: int[]? = null, spanLengthsValue: int[]? = null) {
        this.kinds = kindsValue
        this.valueStarts = valueStartsValue
        this.valueLengths = valueLengthsValue
        this.childStarts = childStartsValue
        this.childCounts = childCountsValue
        this.childIndices = childIndicesValue
        this.childRevision = 0
        this.spanStarts = spanStartsValue
        this.spanLengths = spanLengthsValue
        this.bindingScope = null
        this.enclosingTypeName = ""
        this.visibleTypeParameterNames = new string[](0)
        this.additionalRootBindingNames = new string[](0)
    }

    func SetBindingContext(scope: ColumnarBindingScope, enclosingType: string, typeParameterNames: string[], additionalRootBindingNames: string[]?) {
        if scope == null || enclosingType == null || typeParameterNames == null {
            throw new System.InvalidOperationException("Columnar binding context cannot contain null values.")
        }
        bindingScope = scope
        enclosingTypeName = enclosingType
        visibleTypeParameterNames = typeParameterNames
        this.additionalRootBindingNames = additionalRootBindingNames ?? new string[](0)
    }

    // Expression fragments reparsed from a body (currently interpolation holes) retain the
    // immutable lexical context of that body. The host only routes the two node tables through
    // this N# operation; it never interprets or reconstructs the binding facts.
    static func InheritBindingContext(target: ColumnarNodeTable, source: ColumnarNodeTable): ColumnarNodeTable {
        if target == null || source == null {
            throw new System.InvalidOperationException("Columnar binding context inheritance requires two node tables.")
        }
        target.bindingScope = source.bindingScope
        target.enclosingTypeName = source.enclosingTypeName
        target.visibleTypeParameterNames = source.visibleTypeParameterNames
        target.additionalRootBindingNames = source.additionalRootBindingNames
        return target
    }

    func HasAdditionalRootBinding(name: string): bool {
        for additionalRootBindingName in additionalRootBindingNames {
            if additionalRootBindingName == name {
                return true
            }
        }
        return false
    }

    func Kind(index: int): int => kinds[index]

    func ValueStart(index: int): int => valueStarts[index]

    func ChildCount(index: int): int => childCounts[index]

    func Child(index: int, childOrdinal: int): int => childIndices[childStarts[index] + childOrdinal]

    // REPLACE ONE CHILD EDGE. The single owner that writes here is the named-argument binder, and it
    // writes exactly one thing: an argument list whose `name:` wrappers have been VERIFIED to name
    // the parameters they are already written at is flattened to the arguments underneath them, so
    // every later reader of the table -- including the residual emitter, which knows nothing about
    // names -- sees the positional call the names describe. A binding that MOVES an argument is never
    // flattened: the move is the planner's to emit, and a reader that assumed written order would
    // then be wrong about both the order and the evaluation.
    // PLACE A REPARSED FRAGMENT AT ITS POSITION IN THE FILE. An expression fragment parsed from its own
    // text (an interpolation hole) has offsets relative to that text; moving every node by the
    // fragment's start in the file lets it be read against the file's source and keeps each node's
    // offset the one the analyzer recorded its bindings at. Only a freshly parsed table is moved.
    func PlaceAt(offset: int) {
        if offset == 0 {
            return
        }
        for index := 0; index < valueStarts.Length; index++ {
            if valueStarts[index] >= 0 {
                valueStarts[index] = valueStarts[index] + offset
            }
        }
        spans := spanStarts
        if spans == null {
            return
        }
        for spanIndex := 0; spanIndex < spans.Length; spanIndex++ {
            if spans[spanIndex] >= 0 {
                spans[spanIndex] = spans[spanIndex] + offset
            }
        }
    }

    func SetChild(index: int, childOrdinal: int, node: int) {
        slot := childStarts[index] + childOrdinal
        if childIndices[slot] != node {
            childIndices[slot] = node
            childRevision = childRevision + 1
        }
    }

    func Text(source: string, index: int): string => source.Substring(valueStarts[index], valueLengths[index])

    func SpanStart(index: int): int {
        spans := spanStarts
        if spans == null {
            return valueStarts[index]
        }

        return spans[index]
    }

    func SpanLength(index: int): int {
        spans := spanLengths
        if spans == null {
            return valueLengths[index]
        }

        return spans[index]
    }
}
