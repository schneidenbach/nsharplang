namespace NSharpLang.Compiler.Columnar

import System
import System.Collections.Concurrent
import System.Collections.Generic
import System.Runtime.ExceptionServices
import System.Threading
import NSharpLang.Compiler


// Materializes the parser kernels' flat output columns into the durable program-input model used by
// the columnar emitter. The kernels own syntax decisions; this owner preserves declaration order,
// partial failure state, source-file attribution, and the retained node-table shape.
// ONE FILE'S COLUMNAR PARSE, AS A PARALLEL WORKER LEAVES IT: the program it built (or null), the
// decline records its parse made, and the exception it threw, if any.
class ColumnarFileBuildOutcome {
    Built: bool
    Program: ColumnarProgramInput?
    Declines: IReadOnlyList<ColumnarDeclineReason>
    Failure: Exception?
    // Until a worker reaches the file.
    Pending: bool

    constructor(built: bool, program: ColumnarProgramInput?, declines: IReadOnlyList<ColumnarDeclineReason>, failure: Exception?, pending: bool) {
        Built = built
        Program = program
        Declines = declines
        Failure = failure
        Pending = pending
    }
}

// What the per-file parse workers share: the inputs, a FIFO queue of file indices and one outcome
// slot per file.
class ColumnarFileBuildWork {
    Sources: IReadOnlyList<string>
    SourceFiles: ColumnarSourceFile[]
    Outcomes: ColumnarFileBuildOutcome[]
    Queue: ConcurrentQueue<int>

    constructor(sources: IReadOnlyList<string>, sourceFiles: ColumnarSourceFile[], outcomes: ColumnarFileBuildOutcome[], queue: ConcurrentQueue<int>) {
        Sources = sources
        SourceFiles = sourceFiles
        Outcomes = outcomes
        Queue = queue
    }
}

sealed class ColumnarProgramInputBuilder {
    private constructor() {
    }

    private static func Decline(decline: ColumnarParseDecline, spanStart: int, spanLength: int, memberName: string): bool {
        ColumnarDeclineTrace.Record(decline.SiteId, decline.Message, spanStart, spanLength, memberName)
        return false
    }

    private static func DeclineAtToken(decline: ColumnarParseDecline, tokenStarts: int[], tokenValueLengths: int[], tokenIndex: int, memberName: string): bool {
        if tokenIndex >= 0 && tokenIndex < tokenStarts.Length {
            return Decline(decline, tokenStarts[tokenIndex], tokenValueLengths[tokenIndex], memberName)
        }

        return Decline(decline, -1, 0, memberName)
    }

    // Body parsers use token-count-sized scratch columns. Retain only the populated node rows plus
    // one sentinel row, and only the reachable prefix of the flat child-index column.
    private static func BuildTrimmedNodeTable(kinds: int[], valueStarts: int[], valueLengths: int[], childStarts: int[], childCounts: int[], childIndices: int[], spanStarts: int[], spanLengths: int[], nodeCount: int): ColumnarNodeTable {
        rowCount := Math.Min(nodeCount + 1, kinds.Length)
        childLimit := 0
        i := 0
        while i < nodeCount {
            childEnd := childStarts[i] + childCounts[i]
            if childEnd > childLimit {
                childLimit = childEnd
            }
            i = i + 1
        }
        childLimit = Math.Clamp(childLimit, 0, childIndices.Length)

        trimmedKinds := kinds[..rowCount]
        trimmedValueStarts := valueStarts[..rowCount]
        trimmedValueLengths := valueLengths[..rowCount]
        trimmedChildStarts := childStarts[..rowCount]
        trimmedChildCounts := childCounts[..rowCount]
        trimmedChildIndices := childIndices[..childLimit]
        trimmedSpanStarts := spanStarts[..rowCount]
        trimmedSpanLengths := spanLengths[..rowCount]
        return new ColumnarNodeTable(
            trimmedKinds,
            trimmedValueStarts,
            trimmedValueLengths,
            trimmedChildStarts,
            trimmedChildCounts,
            trimmedChildIndices,
            trimmedSpanStarts,
            trimmedSpanLengths
        )
    }

    // Parse one interpolation hole with the same expression kernels as a source body. The caller
    // supplies the enclosing table separately so it can inherit the live binding context. The hole is
    // the owner of its parse: a parse that exhausts its scratch grows the scale and runs again (see
    // `ColumnarScratch`).
    static func TryBuildExpressionNodeTable(source: string, out nodes: ColumnarNodeTable, out root: int): bool {
        nodes = null
        root = -1
        openedScale := ColumnarScratch.OpenGrowthScope()
        try {
            while true {
                try {
                    return TryBuildExpressionNodeTableOnce(source, out nodes, out root)
                } catch exhausted: ColumnarScratchExhaustedException {
                    ColumnarScratch.Grow()
                }
            }
        } finally {
            ColumnarScratch.CloseGrowthScope(openedScale)
        }
    }

    private static func TryBuildExpressionNodeTableOnce(source: string, out nodes: ColumnarNodeTable, out root: int): bool {
        nodes = null
        root = -1
        if source == null || source.Length == 0 {
            return false
        }
        tokens: ColumnarTokenizedSource = null
        if !TryTokenizeColumnarSource(source, out tokens) {
            return false
        }
        return TryBuildExpressionSpanNodeTable(source, tokens.Kinds, tokens.Starts, tokens.ValueLengths, tokens.Count, 0, source.Length, out nodes, out root)
    }

    private static func TryBuildExpressionSpanNodeTable(
        source: string,
        tokenKinds: int[],
        tokenStarts: int[],
        tokenValueLengths: int[],
        tokenCount: int,
        spanStart: int,
        spanLength: int,
        out nodes: ColumnarNodeTable,
        out root: int
    ): bool {
        nodes = null
        root = -1
        if spanStart < 0 || spanLength <= 0 || spanStart + spanLength > source.Length {
            return false
        }

        spanEnd := spanStart + spanLength
        firstToken := -1
        lastTokenExclusive := -1
        tokenIndex := 0
        while tokenIndex < tokenCount {
            tokenStart := tokenStarts[tokenIndex]
            tokenEnd := tokenStart + tokenValueLengths[tokenIndex]
            if firstToken < 0 && tokenStart == spanStart {
                firstToken = tokenIndex
            }
            if firstToken >= 0 {
                if tokenEnd > spanEnd {
                    return false
                }
                if tokenEnd == spanEnd {
                    lastTokenExclusive = tokenIndex + 1
                    break
                }
            }
            tokenIndex = tokenIndex + 1
        }
        if firstToken < 0 || lastTokenExclusive <= firstToken {
            return false
        }

        expressionTokenCount := lastTokenExclusive - firstToken
        expressionKinds := new int[](expressionTokenCount)
        expressionStarts := new int[](expressionTokenCount)
        expressionValueLengths := new int[](expressionTokenCount)
        copyIndex := 0
        while copyIndex < expressionTokenCount {
            sourceTokenIndex := firstToken + copyIndex
            expressionKinds[copyIndex] = tokenKinds[sourceTokenIndex]
            expressionStarts[copyIndex] = tokenStarts[sourceTokenIndex]
            expressionValueLengths[copyIndex] = tokenValueLengths[sourceTokenIndex]
            copyIndex = copyIndex + 1
        }

        nodeCapacity := ColumnarScratch.Capacity(Math.Max(expressionTokenCount * 4 + 4, 8))
        childCapacity := ColumnarScratch.Capacity(Math.Max(expressionTokenCount * 16 + 16, 16))
        nodeKinds := new int[](nodeCapacity)
        valueStarts := new int[](nodeCapacity)
        valueLengths := new int[](nodeCapacity)
        childStarts := new int[](nodeCapacity)
        childCounts := new int[](nodeCapacity)
        childIndices := new int[](childCapacity)
        spanStarts := new int[](nodeCapacity)
        spanLengths := new int[](nodeCapacity)
        parseResult := new int[](3)
        nodeCount := ParseColumnarExpressionInto(
            source,
            expressionKinds,
            expressionStarts,
            expressionValueLengths,
            expressionTokenCount,
            nodeKinds,
            valueStarts,
            valueLengths,
            childStarts,
            childCounts,
            childIndices,
            spanStarts,
            spanLengths,
            parseResult
        )
        if nodeCount <= 0 || parseResult[0] < 0 || parseResult[0] >= nodeCount || parseResult[1] != nodeCount {
            return false
        }

        nodes = BuildTrimmedNodeTable(
            nodeKinds,
            valueStarts,
            valueLengths,
            childStarts,
            childCounts,
            childIndices,
            spanStarts,
            spanLengths,
            nodeCount
        )
        root = parseResult[0]
        return true
    }

    // ONE SOURCE FILE'S PROGRAM INPUT, AND THE OWNER OF ITS PARSE'S SCRATCH. Every column the
    // declaration kernels write is sized from an estimate (`ColumnarScratch`); when a parse exhausts
    // one, the declines that attempt recorded are dropped, the growth scale doubles and the file is
    // parsed again from its first token, so a program the analyzer accepted is never refused, or
    // crashed, by the size of a table.
    private static func TryBuild(source: string, out program: ColumnarProgramInput): bool {
        program = null
        // One source file read by the columnar IL pipeline (CompilerWorkCounters, `--stats`).
        CompilerWorkCounters.Shared.CountEmitParse()
        declineMark := ColumnarDeclineTrace.Mark()
        openedScale := ColumnarScratch.OpenGrowthScope()
        try {
            while true {
                try {
                    return TryBuildOnce(source, out program)
                } catch exhausted: ColumnarScratchExhaustedException {
                    ColumnarDeclineTrace.RollbackTo(declineMark)
                    ColumnarScratch.Grow()
                }
            }
        } finally {
            ColumnarScratch.CloseGrowthScope(openedScale)
        }
    }

    private static func TryBuildOnce(source: string, out program: ColumnarProgramInput): bool {
        program = null
        tokens: ColumnarTokenizedSource = null
        if !TryTokenizeColumnarSource(source, out tokens) {
            return Decline(ColumnarParseDeclines.Tokenize, -1, 0, "")
        }

        n := tokens.Count
        funcIndices := new int[](ColumnarScratch.Capacity(n + 1))
        funcAsyncFlags := new int[](ColumnarScratch.Capacity(n + 1))
        funcGeneratorFlags := new int[](ColumnarScratch.Capacity(n + 1))
        enumIndices := new int[](ColumnarScratch.Capacity(n + 1))
        unionIndices := new int[](ColumnarScratch.Capacity(n + 1))
        interfaceIndices := new int[](ColumnarScratch.Capacity(n + 1))
        structIndices := new int[](ColumnarScratch.Capacity(n + 1))
        structReferenceFlags := new int[](ColumnarScratch.Capacity(n + 1))
        structRecordFlags := new int[](ColumnarScratch.Capacity(n + 1))
        structVisibilityFlags := new int[](ColumnarScratch.Capacity(n + 1))
        structEnclosingTypeNames := new string[](ColumnarScratch.Capacity(n + 1))
        declarationResult := new int[](6)
        declarationRowCount := ColumnarProgramDeclarationIndicesInto(
            source,
            tokens.RawKinds,
            tokens.RawStarts,
            tokens.RawValueLengths,
            tokens.RawCount,
            tokens.Kinds,
            tokens.Starts,
            tokens.ValueLengths,
            n,
            funcIndices,
            funcAsyncFlags,
            funcGeneratorFlags,
            enumIndices,
            unionIndices,
            interfaceIndices,
            structIndices,
            structReferenceFlags,
            structRecordFlags,
            structVisibilityFlags,
            structEnclosingTypeNames,
            declarationResult
        )
        if declarationRowCount < 0 {
            if declarationRowCount <= -1000000000 {
                failureOffset := -1000000000 - declarationRowCount
                failureTokenIndex := -1
                failureToken := 0
                while failureToken < tokens.Count {
                    if tokens.Starts[failureToken] == failureOffset {
                        failureTokenIndex = failureToken
                        break
                    }
                    failureToken = failureToken + 1
                }
                tokenLength := 0
                if failureTokenIndex >= 0 {
                    tokenLength = tokens.ValueLengths[failureTokenIndex]
                }
                return DeclineAtToken(
                    ColumnarParseDeclines.UnmodeledDeclaration(source, failureOffset, tokenLength),
                    tokens.Starts,
                    tokens.ValueLengths,
                    failureTokenIndex,
                    ""
                )
            }

            return DeclineAtToken(
                ColumnarParseDeclines.DeclarationScan(declarationRowCount),
                tokens.Starts,
                tokens.ValueLengths,
                0,
                ""
            )
        }

        inputs: List<ColumnarFunctionInput> = null
        if !TryGetColumnarFunctionInputs(
            source,
            tokens,
            funcIndices,
            funcAsyncFlags,
            funcGeneratorFlags,
            declarationResult[1],
            out inputs
        ) {
            return Decline(ColumnarParseDeclines.FunctionMaterialization, -1, 0, "")
        }

        enums: List<ColumnarEnumInput> = null
        if !TryGetColumnarEnumInputs(source, tokens, enumIndices, declarationResult[2], out enums) {
            return Decline(ColumnarParseDeclines.EnumMaterialization, -1, 0, "")
        }

        structs: List<ColumnarStructInput> = null
        if !TryGetColumnarStructInputs(
            source,
            tokens,
            structIndices,
            structReferenceFlags,
            structRecordFlags,
            structVisibilityFlags,
            structEnclosingTypeNames,
            declarationResult[5],
            out structs
        ) {
            return Decline(ColumnarParseDeclines.StructMaterialization, -1, 0, "")
        }

        unions: List<ColumnarUnionInput> = null
        if !TryGetColumnarUnionInputs(source, tokens, unionIndices, declarationResult[3], out unions) {
            return Decline(ColumnarParseDeclines.UnionMaterialization, -1, 0, "")
        }

        interfaceInputs: List<ColumnarInterfaceInput> = null
        if !TryGetColumnarInterfaceInputs(source, tokens, interfaceIndices, declarationResult[4], out interfaceInputs) {
            return Decline(ColumnarParseDeclines.InterfaceMaterialization, -1, 0, "")
        }

        testInputs: List<ColumnarTestInput>? = null
        if !TryGetColumnarTestInputs(source, tokens, out testInputs) {
            return Decline(ColumnarParseDeclines.TestMaterialization, -1, 0, "")
        }

        if !TryGetColumnarNewtypeInputs(source, tokens, structs) {
            return Decline(ColumnarParseDeclines.NewtypeMaterialization, -1, 0, "")
        }

        program = ColumnarProgramInput.CreateSingleSource(
            source,
            inputs,
            enums,
            structs,
            unions,
            interfaceInputs,
            testInputs
        )
        return true
    }

    static func TryBuildMultiFile(sources: IReadOnlyList<string>, fileNames: IReadOnlyList<string>, projectRoot: string, out program: ColumnarProgramInput): bool {
        return TryBuildMultiFile(sources, fileNames, projectRoot, out program, 0)
    }

    // WITH A WARM CALLER'S CACHE (`ColumnarFileProgramCache`): every file whose text and position are
    // unchanged takes its kept parse, the rest are parsed by the workers, and the result -- program,
    // decline trace, refusal -- is the one `TryBuildMultiFile` without a cache gives. The parses are
    // merged in file order and the trace is appended in file order, stopping at the first file that
    // declined or threw, exactly as the parallel path does.
    static func TryBuildMultiFile(sources: IReadOnlyList<string>, fileNames: IReadOnlyList<string>, projectRoot: string, out program: ColumnarProgramInput, workersOverride: int, cache: ColumnarFileProgramCache?): bool {
        if cache == null {
            return TryBuildMultiFile(sources, fileNames, projectRoot, out program, workersOverride)
        }

        program = null
        fileCache: ColumnarFileProgramCache = cache
        sourceFiles := ColumnarEmissionPlanner.BuildSourceFilesFromLists(sources, fileNames)
        programs := new ColumnarProgramInput[](sources.Count)
        outcomes := new ColumnarFileBuildOutcome[](sources.Count)
        reused := new bool[](sources.Count)
        queue := new ConcurrentQueue<int>()
        noDeclines: IReadOnlyList<ColumnarDeclineReason> = System.Array.Empty<ColumnarDeclineReason>()
        missingCharacters := 0L
        missingFiles := 0
        index := 0
        while index < sources.Count {
            cached := fileCache.TryGet(fileNames[index], sources[index], sourceFiles[index].FileId)
            if cached != null {
                outcomes[index] = new ColumnarFileBuildOutcome(true, cached.Program, cached.Declines, null, false)
                reused[index] = true
            } else {
                outcomes[index] = new ColumnarFileBuildOutcome(false, null, noDeclines, null, true)
                queue.Enqueue(index)
                missingCharacters = missingCharacters + sources[index].Length
                missingFiles = missingFiles + 1
            }
            index = index + 1
        }

        if missingFiles > 0 {
            workers := CompilerParallelism.WorkerCount(missingFiles, missingCharacters)
            if workersOverride > 0 {
                workers = Math.Min(workersOverride, missingFiles)
            }
            RunFileBuildWorkers(new ColumnarFileBuildWork(sources, sourceFiles, outcomes, queue), Math.Max(workers, 1))
        }
        fileCache.LastReused = sources.Count - missingFiles
        fileCache.LastParsed = missingFiles
        fileCache.RetainOnly(fileNames)

        file := 0
        while file < outcomes.Length {
            outcome := outcomes[file]
            if outcome.Pending {
                throw new InvalidOperationException("Columnar parse produced no outcome for file " + file.ToString() + ".")
            }
            ColumnarDeclineTrace.Append(outcome.Declines)
            failure := outcome.Failure
            if failure != null {
                // Only a fatal or cancellation exception is carried out of a worker; it is rethrown
                // with the worker's own stack.
                ExceptionDispatchInfo.Capture(failure).Throw()
            }
            built := outcome.Program
            if !outcome.Built || built == null {
                return false
            }
            programs[file] = built
            if !reused[file] {
                fileCache.Store(fileNames[file], sources[file], sourceFiles[file].FileId, built, outcome.Declines)
            }
            file = file + 1
        }

        program = ColumnarProgramInput.MergeSourceFilesAtProjectRoot(sourceFiles, programs, projectRoot)
        return true
    }

    // `workersOverride` (0 = `CompilerParallelism` decides) is the driver's `MultiFileCompiler.Workers`.
    static func TryBuildMultiFile(sources: IReadOnlyList<string>, fileNames: IReadOnlyList<string>, projectRoot: string, out program: ColumnarProgramInput, workersOverride: int): bool {
        program = null
        sourceFiles := ColumnarEmissionPlanner.BuildSourceFilesFromLists(sources, fileNames)
        programs := new ColumnarProgramInput[](sources.Count)
        totalCharacters := 0L
        for counted in sources {
            totalCharacters = totalCharacters + counted.Length
        }
        workers := CompilerParallelism.WorkerCount(sources.Count, totalCharacters)
        if workersOverride > 0 {
            workers = Math.Min(workersOverride, Math.Max(sources.Count, 1))
        }
        if workers > 1 {
            if !TryBuildFilesInParallel(sources, sourceFiles, programs, workers) {
                return false
            }
            program = ColumnarProgramInput.MergeSourceFilesAtProjectRoot(sourceFiles, programs, projectRoot)
            return true
        }

        i := 0
        while i < sources.Count {
            sourceFileId := sourceFiles[i].FileId
            ColumnarDeclineTrace.SetSourceFileId(sourceFileId)
            try {
                fileProgram: ColumnarProgramInput = null
                if !TryBuildFile(sources[i], sourceFileId, out fileProgram) {
                    return false
                }
                programs[i] = fileProgram
            } finally {
                ColumnarDeclineTrace.ClearSourceFileId()
            }
            i = i + 1
        }

        program = ColumnarProgramInput.MergeSourceFilesAtProjectRoot(sourceFiles, programs, projectRoot)
        return true
    }

    // THE PER-FILE PARSE, FANNED OUT. Each file's `TryBuild` reads only its own source and writes only
    // its own program, so the files are parsed by `workers` threads taking indices from a FIFO queue.
    // The decline trace is thread-local, so each worker resets it per file and keeps that file's
    // records with its outcome. Then, IN FILE ORDER, each file's records are appended to this
    // (the emission) thread's trace and its program taken, stopping at the first file that declined or
    // threw -- exactly where the serial loop would have stopped, with exactly the trace it would have
    // left. The workers run on wide stacks for the same reason the emission thread does.
    private static func TryBuildFilesInParallel(sources: IReadOnlyList<string>, sourceFiles: ColumnarSourceFile[], programs: ColumnarProgramInput[], workers: int): bool {
        queue := new ConcurrentQueue<int>()
        index := 0
        while index < sources.Count {
            queue.Enqueue(index)
            index = index + 1
        }

        outcomes := new ColumnarFileBuildOutcome[](sources.Count)
        noDeclines: IReadOnlyList<ColumnarDeclineReason> = System.Array.Empty<ColumnarDeclineReason>()
        pendingIndex := 0
        while pendingIndex < outcomes.Length {
            outcomes[pendingIndex] = new ColumnarFileBuildOutcome(false, null, noDeclines, null, true)
            pendingIndex = pendingIndex + 1
        }
        RunFileBuildWorkers(new ColumnarFileBuildWork(sources, sourceFiles, outcomes, queue), workers)

        file := 0
        while file < outcomes.Length {
            outcome := outcomes[file]
            if outcome.Pending {
                throw new InvalidOperationException("Parallel columnar parse produced no outcome for file " + file.ToString() + ".")
            }
            ColumnarDeclineTrace.Append(outcome.Declines)
            failure := outcome.Failure
            if failure != null {
                // Only a fatal or cancellation exception is carried out of a worker; it is rethrown
                // with the worker's own stack.
                ExceptionDispatchInfo.Capture(failure).Throw()
            }
            built := outcome.Program
            if !outcome.Built || built == null {
                return false
            }
            programs[file] = built
            file = file + 1
        }

        return true
    }

    // THE PARSE STAGE'S FAULT BOUNDARY: one file's columnar parse. A shape the kernels cannot model
    // DECLINES inside `TryBuild`; an EXCEPTION out of it is a bug in the parser, and is recorded as an
    // internal compiler error of the parse stage (`CompilerFault`) with its type and whole stack, so the
    // report names the stage that failed rather than the code generator the emission thread's own
    // boundary would have blamed. Fatal and cancellation exceptions are not converted.
    private static func TryBuildFile(source: string, sourceFileId: int, out program: ColumnarProgramInput): bool {
        program = null
        ColumnarDeclineTrace.LeaveParseDeclaration(null)
        ColumnarDeclineTrace.TakeFaultedParseDeclaration()
        try {
            built: ColumnarProgramInput = null
            if !TryBuild(source, out built) {
                return false
            }
            ColumnarProgramInput.AssignSourceFileId(built, sourceFileId)
            program = built
            return true
        } catch ex: Exception {
            if CompilerFault.IsNotConverted(ex) {
                throw
            }
            spanStart := -1
            spanLength := 0
            memberName := ""
            declaration := ColumnarDeclineTrace.TakeFaultedParseDeclaration()
            if declaration != null {
                spanStart = declaration.Start
                spanLength = declaration.Length
                memberName = declaration.Name
            }
            ColumnarDeclineTrace.RecordFault(CompilerFault.FromException(CompilerFault.ParseStage, memberName, ex), spanStart, spanLength)
            return false
        } finally {
            ColumnarDeclineTrace.LeaveParseDeclaration(null)
        }
    }

    // Track the declaration's source name and start while the parser is working in it.
    private static func EnterOwnedParseDeclaration(cs: int[], cv: int[], n: int, index: int, ownerName: string): ColumnarParseDeclaration? {
        if index < 0 || index >= n {
            return ColumnarDeclineTrace.EnterParseDeclaration(-1, 0, ownerName)
        }
        return ColumnarDeclineTrace.EnterParseDeclaration(cs[index], cv[index], ownerName)
    }

    // The test seam (`CompilerFaultInjection`) at every declaration parse scope, keyed by the scope's
    // name; it throws from inside the scope, as a real parser fault there would.
    private static func ThrowInjectedParseFault(): void {
        declaration := ColumnarDeclineTrace.CurrentParseDeclaration()
        if declaration == null {
            return
        }
        injected := CompilerFaultInjection.Fault(CompilerFault.ParseStage, declaration.Name)
        if injected != null {
            throw injected
        }
    }

    // `workers` threads on wide stacks, each taking queued file indices until the queue is empty.
    private static func RunFileBuildWorkers(work: ColumnarFileBuildWork, workers: int): void {
        threads := new List<Thread>(workers)
        worker := 0
        while worker < workers {
            start: ThreadStart = () => RunFileBuildWorker(work)
            thread := new Thread(start, 64 * 1024 * 1024)
            thread.IsBackground = true
            thread.Name = "nsharp-columnar-parse-" + worker.ToString()
            threads.Add(thread)
            worker = worker + 1
        }
        for started in threads {
            started.Start()
        }
        for joined in threads {
            joined.Join()
        }
    }

    // Not private: the thread-start closure that calls it is emitted outside this class.
    static func RunFileBuildWorker(work: ColumnarFileBuildWork): void {
        next := 0
        while work.Queue.TryDequeue(out next) {
            ColumnarDeclineTrace.Reset()
            sourceFileId := work.SourceFiles[next].FileId
            ColumnarDeclineTrace.SetSourceFileId(sourceFileId)
            try {
                fileProgram: ColumnarProgramInput = null
                if TryBuildFile(work.Sources[next], sourceFileId, out fileProgram) {
                    work.Outcomes[next] = new ColumnarFileBuildOutcome(true, fileProgram, ColumnarDeclineTrace.Snapshot(), null, false)
                } else {
                    work.Outcomes[next] = new ColumnarFileBuildOutcome(false, null, ColumnarDeclineTrace.Snapshot(), null, false)
                }
            } catch ex: Exception {
                // Only a fatal or cancellation exception reaches here (`TryBuildFile` records every
                // other one as a parse fault); the merging thread rethrows it with its stack intact.
                work.Outcomes[next] = new ColumnarFileBuildOutcome(false, null, ColumnarDeclineTrace.Snapshot(), ex, false)
            } finally {
                ColumnarDeclineTrace.ClearSourceFileId()
            }
        }
        ColumnarDeclineTrace.Reset()
    }

    // A newtype is represented by the same readonly record-struct shape the emitter already owns:
    // one `Value` field and one synthesized primary-constructor initializer.
    private static func TryGetColumnarNewtypeInputs(source: string, tokens: ColumnarTokenizedSource, structs: List<ColumnarStructInput>): bool {
        n := tokens.Count
        indices := new int[](ColumnarScratch.Capacity(n + 1))
        nameStarts := new int[](ColumnarScratch.Capacity(n + 1))
        nameLengths := new int[](ColumnarScratch.Capacity(n + 1))
        typeStarts := new int[](ColumnarScratch.Capacity(n + 1))
        typeLengths := new int[](ColumnarScratch.Capacity(n + 1))
        scan := new int[](1)
        newtypeCount := TopLevelColumnarNewtypeDeclarationIndicesInto(
            source,
            tokens.Kinds,
            tokens.Starts,
            tokens.ValueLengths,
            n,
            indices,
            nameStarts,
            nameLengths,
            typeStarts,
            typeLengths,
            scan
        )
        if newtypeCount < 0 {
            return Decline(ColumnarParseDeclines.NewtypeScan, -1, 0, "")
        }

        t := 0
        while t < newtypeCount {
            name := source.Substring(nameStarts[t], nameLengths[t])
            underlying := source.Substring(typeStarts[t], typeLengths[t])
            emptyBlockKinds := [25]
            emptyBlockValueStarts := [-1]
            emptyBlockValueLengths := [0]
            emptyBlockChildStarts := [0]
            emptyBlockChildCounts := [0]
            emptyBlockChildIndices: int[] = System.Array.Empty<int>()
            emptyBlockSpanStarts := [0]
            emptyBlockSpanLengths := [0]
            emptyBlock := new ColumnarNodeTable(
                emptyBlockKinds,
                emptyBlockValueStarts,
                emptyBlockValueLengths,
                emptyBlockChildStarts,
                emptyBlockChildCounts,
                emptyBlockChildIndices,
                emptyBlockSpanStarts,
                emptyBlockSpanLengths
            )
            ctorBody := new ColumnarFunctionInput(
                "constructor",
                "void",
                ["Value"],
                [underlying],
                emptyBlock,
                0,
                false,
                null,
                null,
                null,
                null,
                null,
                null,
                null,
                false,
                0,
                0,
                false,
                "",
                ""
            )
            ctor := new ColumnarConstructorInput(
                ctorBody,
                0,
                System.Array.Empty<int>(),
                System.Array.Empty<string>(),
                [-1],
                [""],
                true,
                0
            )
            structs.Add(new ColumnarStructInput(
                name,
                ["Value"],
                [underlying],
                System.Array.Empty<ColumnarFunctionInput>(),
                [ctor],
                System.Array.Empty<ColumnarPropertyInput>(),
                false,
                null,
                null,
                null,
                null,
                true,
                null,
                [true],
                0,
                true,
                false,
                null,
                0,
                null,
                null,
                null,
                null
            ))
            t = t + 1
        }
        return true
    }

    private static func TryGetColumnarTestInputs(source: string, tokens: ColumnarTokenizedSource, out tests: List<ColumnarTestInput>?): bool {
        tests = null
        ck := tokens.Kinds
        cs := tokens.Starts
        cv := tokens.ValueLengths
        n := tokens.Count

        testIndices := new int[](ColumnarScratch.Capacity(n + 1))
        testScan := new int[](1)
        testCount := TopLevelColumnarTestDeclarationIndicesInto(source, ck, cs, cv, n, testIndices, testScan)
        if testCount < 0 {
            return Decline(ColumnarParseDeclines.TestScan, -1, 0, "")
        }

        t := 0
        while t < testCount {
            testInput: ColumnarTestInput = null
            if !TryParseColumnarTestAt(ck, cs, cv, n, testIndices[t], source, out testInput) {
                return DeclineAtToken(ColumnarParseDeclines.TestDeclaration, cs, cv, testIndices[t], "")
            }
            if tests == null {
                tests = new List<ColumnarTestInput>()
            }
            tests.Add(testInput)
            t = t + 1
        }
        return true
    }

    // THE ATTRIBUTES WRITTEN ABOVE A TEST, read from the same preamble scan every other declaration's
    // attributes are read from. The entry a test scan records is the `test` keyword for a plain test
    // and a ROW's opening `(` for a table-driven one, so the head is resolved first — a row does not
    // carry its own attributes, the declaration above it does, and all of that declaration's rows
    // carry the same ones.
    private static func ColumnarTestSourceAttributes(ck: int[], cs: int[], cv: int[], n: int, testIndex: int, source: string): ColumnarSourceAttributeInput[] {
        tokens := new ParserDeclarationTokenTable(ck, cs, cv)
        entry := new int[](2)
        if !ResolveColumnarTestCaseEntry(source, tokens, n, testIndex, entry) {
            return System.Array.Empty<ColumnarSourceAttributeInput>()
        }

        return ColumnarSourceAttributes.Read(source, ck, cs, cv, entry[0])
    }

    // The declaration's parse scope (`ColumnarDeclineTrace.EnterParseDeclaration`), so a parse-stage
    // fault inside it names the declaration and its position.
    private static func TryParseColumnarTestAt(ck: int[], cs: int[], cv: int[], n: int, testIndex: int, source: string, out input: ColumnarTestInput): bool {
        name := "test"
        if testIndex >= 0 && testIndex + 1 < n {
            descriptionStart := cs[testIndex + 1]
            descriptionLength := cv[testIndex + 1]
            if descriptionStart >= 0 && descriptionLength > 1 && descriptionStart + descriptionLength <= source.Length && source[descriptionStart] == '"' {
                name = "test " + StringLiteralDecoder.Decode(source.Substring(descriptionStart, descriptionLength), false)
            }
        }
        previous := EnterOwnedParseDeclaration(cs, cv, n, testIndex, name)
        try {
            ThrowInjectedParseFault()
            return TryParseColumnarTestAtCore(ck, cs, cv, n, testIndex, source, out input)
        } catch {
            ColumnarDeclineTrace.NoteParseFault()
            throw
        } finally {
            ColumnarDeclineTrace.LeaveParseDeclaration(previous)
        }
    }

    private static func TryParseColumnarTestAtCore(ck: int[], cs: int[], cv: int[], n: int, testIndex: int, source: string, out input: ColumnarTestInput): bool {
        input = null
        cap := ColumnarTestDeclarationScratchCapacity(source, ck, cs, cv, n, testIndex)
        bk := new int[](cap)
        bvs := new int[](cap)
        bvl := new int[](cap)
        bcs := new int[](cap)
        bcc := new int[](cap)
        bci := new int[](cap)
        bss := new int[](cap)
        bsl := new int[](cap)
        result := new int[](6)
        bodyNodeCount := ParseColumnarTestInfoInto(
            source,
            ck,
            cs,
            cv,
            n,
            testIndex,
            bk,
            bvs,
            bvl,
            bcs,
            bcc,
            bci,
            bss,
            bsl,
            result
        )
        if bodyNodeCount <= 0 {
            return false
        }

        bodyRoot := result[2]
        if bodyRoot < 0 || bodyRoot >= bodyNodeCount || result[0] < 0 || result[1] <= 0 || result[0] + result[1] > source.Length {
            return false
        }

        description := ColumnarTestCaseLabel(source, result)
        bodyNodes := BuildTrimmedNodeTable(bk, bvs, bvl, bcs, bcc, bci, bss, bsl, bodyNodeCount)
        asyncTestBody := ColumnarTestBodyHasSuspension(bodyNodes, bodyRoot)
        body := new ColumnarFunctionInput(
            "test " + description,
            asyncTestBody ? "Task" : "void",
            System.Array.Empty<string>(),
            System.Array.Empty<string>(),
            bodyNodes,
            bodyRoot,
            false,
            null,
            null,
            null,
            null,
            null,
            null,
            null,
            asyncTestBody,
            0,
            0,
            false,
            "",
            ""
        )
        input = new ColumnarTestInput(description, body, ColumnarTestSourceAttributes(ck, cs, cv, n, testIndex, source))
        return true
    }

    // A test block is async only when its own body has a suspension construct. That keeps the
    // established void test method shape for ordinary tests, while `await`, `await using`, and
    // `await foreach` use the same Task state-machine path as async functions.
    private static func ColumnarTestBodyHasSuspension(nodes: ColumnarNodeTable, node: int): bool {
        kind := nodes.Kind(node)
        if kind == ColumnarExpressionNodeKind.AwaitExpression || kind == ColumnarStatementNodeKind.AwaitForeachStatement || kind == ColumnarStatementNodeKind.AwaitUsingStatement {
            return true
        }
        // A nested lambda or local function owns its own state machine. Its awaits do not make the
        // containing test method asynchronous unless the test body itself awaits the callable.
        if ColumnarLambdaNodeFacts.IsLambda(kind) || kind == ColumnarStatementNodeKind.LocalFunctionDeclaration {
            return false
        }
        child := 0
        while child < nodes.ChildCount(node) {
            if ColumnarTestBodyHasSuspension(nodes, nodes.Child(node, child)) {
                return true
            }
            child += 1
        }
        return false
    }

    private static func TryTokenizeColumnarSource(source: string, out tokens: ColumnarTokenizedSource): bool {
        tokens = null
        capacity := 3 * (source.Length + 1) + 8
        rawKinds := new int[](capacity)
        rawStarts := new int[](capacity)
        rawValueLengths := new int[](capacity)
        kinds := new int[](capacity)
        starts := new int[](capacity)
        valueLengths := new int[](capacity)
        resultCounts := new int[](2)
        count := TokenizeColumnarSourceInto(
            source,
            rawKinds,
            rawStarts,
            rawValueLengths,
            kinds,
            starts,
            valueLengths,
            resultCounts
        )
        rawCount := resultCounts[0]
        if rawCount < 0 || rawCount > capacity || count < 0 || count > rawCount || count != resultCounts[1] {
            return Decline(ColumnarParseDeclines.TokenizeInvalidResult, -1, 0, "")
        }

        tokens = new ColumnarTokenizedSource(
            rawKinds,
            rawStarts,
            rawValueLengths,
            rawCount,
            kinds,
            starts,
            valueLengths,
            count
        )
        return true
    }

    private static func TryGetColumnarFunctionInputs(source: string, tokens: ColumnarTokenizedSource, funcIndices: int[], funcAsyncFlags: int[], funcGeneratorFlags: int[], funcIndexCount: int, out inputs: List<ColumnarFunctionInput>): bool {
        inputs = new List<ColumnarFunctionInput>()
        ck := tokens.Kinds
        cs := tokens.Starts
        cv := tokens.ValueLengths
        n := tokens.Count
        declarationTokens := new ParserDeclarationTokenTable(ck, cs, cv)
        fi := 0
        while fi < funcIndexCount {
            modifierFlags := ColumnarFunctionModifierFlagsForGenerator(funcGeneratorFlags[fi])
            funcIndex := funcIndices[fi]
            nativeImport := ColumnarHasNativeImportAttribute(source, declarationTokens, funcIndex)
            if nativeImport {
                modifierFlags = modifierFlags | ColumnarFunctionModifierFlags.NativeImportModifierFlag()
            }
            input: ColumnarFunctionInput = null
            if !TryParseColumnarFunctionAt(
                ck,
                cs,
                cv,
                n,
                funcIndex,
                source,
                out input,
                nativeImport,
                funcAsyncFlags[fi] == 1,
                false,
                modifierFlags,
                nativeImport,
                false
            ) {
                return DeclineAtToken(ColumnarParseDeclines.FunctionDeclaration, cs, cv, funcIndices[fi], "")
            }
            input.SourceDeclarationStart = cs[funcIndices[fi]]
            // THE VISIBILITY WORD, IN ITS OWN COLUMN. `public func helper()` is exported despite its
            // casing, and both free-function identity and the emitted method's accessibility read
            // this column: the modifier column beside it carries `async`/`generator`/`native import`
            // and would lose the word among them.
            input.VisibilityModifierFlags = ColumnarStructDeclarationMetadataModifierFlagsAt(ck, funcIndices[fi])
            inputs.Add(input)
            fi = fi + 1
        }
        return true
    }

    private static func TryGetColumnarEnumInputs(source: string, tokens: ColumnarTokenizedSource, enumIndices: int[], enumIndexCount: int, out enums: List<ColumnarEnumInput>): bool {
        enums = new List<ColumnarEnumInput>()
        ck := tokens.Kinds
        cs := tokens.Starts
        cv := tokens.ValueLengths
        n := tokens.Count

        enumSlot := 0
        while enumSlot < enumIndexCount {
            enumIndex := enumIndices[enumSlot]
            cap := ColumnarDeclarationScratchCapacity(ck, n, enumIndex)
            outNameTexts := new string[](cap)
            outMemberValues := new int[](cap)
            outMemberStringValues := new string[](cap)
            outEnumNameTexts := new string[](1)
            outResult := new int[](3)
            outMemberDeclTokens := new int[](cap)
            memberCount := ParseColumnarEnumInfoInto(
                source,
                ck,
                cs,
                cv,
                n,
                enumIndex,
                outNameTexts,
                outMemberValues,
                outMemberStringValues,
                outEnumNameTexts,
                outResult,
                outMemberDeclTokens
            )
            if memberCount < 0 || outResult[1] <= 0 {
                return DeclineAtToken(ColumnarParseDeclines.EnumDeclaration, cs, cv, enumIndex, "")
            }

            enumName := outEnumNameTexts[0]
            isStringBacked := outResult[2] == 1
            memberNames := new string[](memberCount)
            memberValues := new int[](memberCount)
            memberStringValues := isStringBacked ? new string[](memberCount) : System.Array.Empty<string>()
            m := 0
            while m < memberCount {
                memberName := outNameTexts[m]
                memberNames[m] = memberName
                memberValues[m] = outMemberValues[m]
                if isStringBacked {
                    rawValue := outMemberStringValues[m]
                    memberStringValues[m] = StringLiteralDecoder.Decode(rawValue ?? memberName, false)
                }
                m = m + 1
            }
            // A MEMBER'S ATTRIBUTES ARE READ FROM ITS OWN DECLARATION POSITION, exactly as a field's
            // are: the member scan records each member's name-token index and the same backward walk
            // collects the `[...]` groups written above it.
            memberSourceAttributes := new ColumnarSourceAttributeInput[]?[](memberCount)
            m = 0
            while m < memberCount {
                memberSourceAttributes[m] = ColumnarSourceAttributes.Read(source, ck, cs, cv, outMemberDeclTokens[m])
                m = m + 1
            }
            enumInput := new ColumnarEnumInput(
                enumName,
                memberNames,
                memberValues,
                isStringBacked,
                memberStringValues,
                0
            )
            enumInput.SourceAttributes = ColumnarSourceAttributes.Read(source, ck, cs, cv, enumIndex)
            enumInput.MemberSourceAttributes = memberSourceAttributes
            enumInput.VisibilityModifierFlags = VisibilityModifierFlagsBeforeDeclaration(ck, enumIndex)
            enums.Add(enumInput)
            enumSlot = enumSlot + 1
        }
        return true
    }

    private static func TryGetColumnarStructInputs(source: string, tokens: ColumnarTokenizedSource, declIndices: int[], declReferenceFlags: int[], declRecordFlags: int[], declVisibilityFlags: int[], declEnclosingTypeNames: string[], declCount: int, out structs: List<ColumnarStructInput>): bool {
        structs = new List<ColumnarStructInput>()
        ck := tokens.Kinds
        cs := tokens.Starts
        cv := tokens.ValueLengths
        n := tokens.Count

        if declCount < 0 {
            return Decline(ColumnarParseDeclines.StructInvalidCount, -1, 0, "")
        }
        declSlot := 0
        while declSlot < declCount {
            structIndex := declIndices[declSlot]
            isReference := declReferenceFlags[declSlot] == 1
            isRecord := declRecordFlags[declSlot] == 1
            isRefStruct := !isReference && structIndex > 0 && ColumnarTokenKindFacts.IsRefStructModifierKind(ck[structIndex - 1])
            cap := ColumnarDeclarationScratchCapacity(ck, n, structIndex)
            outFieldNameTexts := new string[](cap)
            outFieldTypeTexts := new string[](cap)
            outFieldStaticFlags := new int[](cap)
            outFieldInitKinds := new int[](cap)
            outFieldInitTexts := new string[](cap)
            outFieldDeclTokens := new int[](cap)
            outMethodFuncIndices := new int[](cap)
            outMethodStaticFlags := new int[](cap)
            outCtorIndices := new int[](cap)
            outPropIndices := new int[](cap)
            outPropStaticFlags := new int[](cap)
            outTypeParamTexts := new string[](cap)
            outBaseNameTexts := new string[](cap)
            outStructNameTexts := new string[](1)
            outWhereOwnerTexts := new string[](cap)
            outWhereItemCodes := new int[](cap)
            outWhereTypeTexts := new string[](cap)
            outResult := new int[](11)
            staticInitCap := cap * 4
            outStaticInitNodeKinds := new int[](staticInitCap)
            outStaticInitValueStarts := new int[](staticInitCap)
            outStaticInitValueLengths := new int[](staticInitCap)
            outStaticInitChildStart := new int[](staticInitCap)
            outStaticInitChildCount := new int[](staticInitCap)
            outStaticInitChildIndices := new int[](staticInitCap)
            outStaticInitSpanStarts := new int[](staticInitCap)
            outStaticInitSpanLengths := new int[](staticInitCap)
            outStaticInitResult := new int[](6)
            fieldCount := ParseColumnarStructInfoInto(
                source,
                ck,
                cs,
                cv,
                n,
                structIndex,
                isReference ? 1 : 0,
                isRecord ? 1 : 0,
                outFieldNameTexts,
                outFieldTypeTexts,
                outFieldStaticFlags,
                outFieldInitKinds,
                outFieldInitTexts,
                outFieldDeclTokens,
                outMethodFuncIndices,
                outMethodStaticFlags,
                outCtorIndices,
                outPropIndices,
                outPropStaticFlags,
                outTypeParamTexts,
                outBaseNameTexts,
                outStructNameTexts,
                outWhereOwnerTexts,
                outWhereItemCodes,
                outWhereTypeTexts,
                outResult,
                outStaticInitNodeKinds,
                outStaticInitValueStarts,
                outStaticInitValueLengths,
                outStaticInitChildStart,
                outStaticInitChildCount,
                outStaticInitChildIndices,
                outStaticInitSpanStarts,
                outStaticInitSpanLengths,
                outStaticInitResult
            )
            if fieldCount < 0 || outResult[1] <= 0 {
                return DeclineAtToken(ColumnarParseDeclines.StructDeclaration, cs, cv, structIndex, "")
            }

            structName := outStructNameTexts[0]
            baseNames := ColumnarConstraintColumns.TrimTexts(outBaseNameTexts, outResult[8])
            typeParamCount := outResult[7]
            typeParamNames := ColumnarConstraintColumns.TrimTexts(outTypeParamTexts, typeParamCount)
            whereRowCount := outResult[10]
            typeParamSpecials := ColumnarConstraintColumns.BuildSpecials(
                outWhereOwnerTexts,
                outWhereItemCodes,
                typeParamNames,
                whereRowCount
            )
            typeParamTypeConstraints := ColumnarConstraintColumns.BuildTypeConstraints(
                outWhereOwnerTexts,
                outWhereItemCodes,
                outWhereTypeTexts,
                typeParamNames,
                whereRowCount
            )

            fieldColumns := ColumnarStructFieldColumns.Build(
                outFieldNameTexts,
                outFieldTypeTexts,
                outFieldStaticFlags,
                outFieldInitKinds,
                outFieldInitTexts,
                fieldCount
            )
            fieldNames := fieldColumns.FieldNames
            fieldTypes := fieldColumns.FieldTypeCanonicals
            fieldStatics := fieldColumns.FieldStaticFlags
            fieldReadonlyFlags := fieldColumns.FieldReadonlyFlags
            fieldPrivateFlags := fieldColumns.FieldPrivateFlags
            fieldVisibilityFlags := fieldColumns.FieldVisibilityFlags
            fieldThreadStaticFlags := fieldColumns.FieldThreadStaticFlags
            fieldConstFlags := fieldColumns.FieldConstFlags
            fieldInitKinds := fieldColumns.FieldInitKinds
            fieldInitTexts := fieldColumns.FieldInitTexts

            methodCount := outResult[2]
            methods := new List<ColumnarFunctionInput>(methodCount)
            m := 0
            while m < methodCount {
                methodModifierFlags := outMethodStaticFlags[m]
                methodInput: ColumnarFunctionInput = null
                if !TryParseColumnarFunctionAt(
                    ck,
                    cs,
                    cv,
                    n,
                    outMethodFuncIndices[m],
                    source,
                    out methodInput,
                    ColumnarStructMethodFlagIsStatic(methodModifierFlags),
                    ColumnarStructMethodFlagIsAsync(methodModifierFlags),
                    false,
                    methodModifierFlags,
                    ColumnarFunctionModifierFlags.HasNativeImportModifier(methodModifierFlags),
                    ColumnarStructMethodFlagIsAbstract(methodModifierFlags) && !ColumnarStructMethodFlagIsStatic(methodModifierFlags)
                ) {
                    return DeclineAtToken(
                        ColumnarParseDeclines.StructMethod,
                        cs,
                        cv,
                        outMethodFuncIndices[m],
                        structName
                    )
                }
                methodInput.SourceDeclarationStart = cs[outMethodFuncIndices[m]]
                methods.Add(methodInput)
                m = m + 1
            }

            ctorCount := outResult[3]
            constructors := new List<ColumnarConstructorInput>(ctorCount)
            c := 0
            while c < ctorCount {
                ctorInput: ColumnarConstructorInput = null
                if !TryParseColumnarConstructorAt(ck, cs, cv, n, outCtorIndices[c], source, structName, out ctorInput) {
                    return DeclineAtToken(
                        ColumnarParseDeclines.StructConstructor,
                        cs,
                        cv,
                        outCtorIndices[c],
                        structName
                    )
                }
                constructors.Add(ctorInput)
                c = c + 1
            }

            propCount := outResult[4]
            properties := new List<ColumnarPropertyInput>(propCount)
            pr := 0
            while pr < propCount {
                propInput: ColumnarPropertyInput = null
                if !TryParseColumnarPropertyAt(
                    ck,
                    cs,
                    cv,
                    n,
                    outPropIndices[pr],
                    source,
                    out propInput,
                    ColumnarStructPropertyFlagIsStatic(outPropStaticFlags[pr]),
                    ColumnarStructPropertyFlagHasMsBuildRequired(outPropStaticFlags[pr]),
                    ColumnarStructPropertyFlagHasMsBuildOutput(outPropStaticFlags[pr]),
                    ColumnarStructPropertyFlagIsRequired(outPropStaticFlags[pr]),
                    ColumnarStructPropertyFlagIsInitOnly(outPropStaticFlags[pr])
                ) {
                    return DeclineAtToken(
                        ColumnarParseDeclines.StructProperty,
                        cs,
                        cv,
                        outPropIndices[pr],
                        structName
                    )
                }
                propInput.SourceDeclarationStart = cs[outPropIndices[pr]]
                propertyFlags := outPropStaticFlags[pr]
                propInput.InheritanceKind = ColumnarAutoPropertyEmitter.InheritanceKindOf(
                    ColumnarStructPropertyFlagIsVirtual(propertyFlags),
                    ColumnarStructPropertyFlagIsAbstract(propertyFlags),
                    ColumnarStructPropertyFlagIsOverride(propertyFlags),
                    ColumnarStructPropertyFlagIsSealed(propertyFlags)
                )
                properties.Add(propInput)
                pr = pr + 1
            }

            structInput := new ColumnarStructInput(
                structName,
                fieldNames,
                fieldTypes,
                methods,
                constructors,
                properties,
                isReference,
                baseNames,
                fieldStatics,
                fieldInitKinds,
                fieldInitTexts,
                isRecord,
                typeParamNames,
                fieldReadonlyFlags,
                0,
                false,
                isRefStruct,
                declEnclosingTypeNames[declSlot] ?? "",
                declVisibilityFlags[declSlot],
                typeParamSpecials,
                typeParamTypeConstraints,
                fieldPrivateFlags,
                fieldThreadStaticFlags,
                fieldConstFlags,
                fieldVisibilityFlags,
                fieldColumns.FieldEventFlags,
                fieldColumns.FieldVirtualFlags,
                fieldColumns.FieldAbstractFlags,
                fieldColumns.FieldOverrideFlags,
                fieldColumns.FieldRequiredFlags,
                fieldColumns.FieldInitOnlyFlags,
                fieldColumns.FieldSealedFlags
            )
            structInput.SourceAttributes = ColumnarSourceAttributes.Read(source, ck, cs, cv, structIndex)
            // A FIELD'S ATTRIBUTES ARE READ FROM ITS OWN DECLARATION POSITION. The member scan records
            // each field's name-token index, so the same backward scan that finds a method's or a
            // property's `[...]` finds a field's. A field synthesized from a primary-constructor
            // parameter has no member position and carries none.
            fieldSourceAttributes := new ColumnarSourceAttributeInput[]?[](fieldNames.Length)
            fieldSlot := 0
            while fieldSlot < fieldNames.Length {
                declToken := outFieldDeclTokens[fieldSlot]
                if declToken >= 0 {
                    fieldSourceAttributes[fieldSlot] = ColumnarSourceAttributes.Read(source, ck, cs, cv, declToken)
                }

                fieldSlot = fieldSlot + 1
            }

            structInput.FieldSourceAttributes = fieldSourceAttributes
            // A type with static field initializers carries the synthesized `.cctor` body: one
            // `Name = <expression>` statement per non-const static initializer, in textual order.
            if outStaticInitResult[2] > 0 {
                structInput.StaticInitializer = new ColumnarFunctionInput(
                    ColumnarStructInput.StaticInitializerName(),
                    "void",
                    System.Array.Empty<string>(),
                    System.Array.Empty<string>(),
                    BuildTrimmedNodeTable(
                        outStaticInitNodeKinds,
                        outStaticInitValueStarts,
                        outStaticInitValueLengths,
                        outStaticInitChildStart,
                        outStaticInitChildCount,
                        outStaticInitChildIndices,
                        outStaticInitSpanStarts,
                        outStaticInitSpanLengths,
                        outStaticInitResult[5]
                    ),
                    outStaticInitResult[4],
                    true
                )
            }

            structs.Add(structInput)
            declSlot = declSlot + 1
        }
        return true
    }

    private static func TryGetColumnarUnionInputs(source: string, tokens: ColumnarTokenizedSource, unionIndices: int[], unionIndexCount: int, out unions: List<ColumnarUnionInput>): bool {
        unions = new List<ColumnarUnionInput>()
        ck := tokens.Kinds
        cs := tokens.Starts
        cv := tokens.ValueLengths
        n := tokens.Count

        unionSlot := 0
        while unionSlot < unionIndexCount {
            unionIndex := unionIndices[unionSlot]
            cap := ColumnarDeclarationScratchCapacity(ck, n, unionIndex)
            outCaseNameTexts := new string[](cap)
            outCaseFieldCounts := new int[](cap)
            outFieldNameTexts := new string[](cap)
            outFieldTypeTexts := new string[](cap)
            outTypeParamTexts := new string[](cap)
            outUnionNameTexts := new string[](1)
            outWhereOwnerTexts := new string[](cap)
            outWhereItemCodes := new int[](cap)
            outWhereTypeTexts := new string[](cap)
            outResult := new int[](6)
            caseCount := ParseColumnarUnionInfoInto(
                source,
                ck,
                cs,
                cv,
                n,
                unionIndex,
                outCaseNameTexts,
                outCaseFieldCounts,
                outFieldNameTexts,
                outFieldTypeTexts,
                outTypeParamTexts,
                outUnionNameTexts,
                outWhereOwnerTexts,
                outWhereItemCodes,
                outWhereTypeTexts,
                outResult
            )
            if caseCount <= 0 || outResult[1] <= 0 {
                return DeclineAtToken(ColumnarParseDeclines.UnionDeclaration, cs, cv, unionIndex, "")
            }

            unionName := outUnionNameTexts[0]
            typeParamCount := outResult[2]
            isValueStruct := ColumnarUnionIsValueStructEmittable(outCaseFieldCounts, caseCount, typeParamCount) == 1
            typeParamNames: string[]? = null
            if typeParamCount > 0 {
                typeParamNames = ColumnarConstraintColumns.TrimTexts(outTypeParamTexts, typeParamCount)
            }

            caseNames := new string[](caseCount)
            caseFieldNames := new string[][](caseCount)
            caseFieldTypes := new string[][](caseCount)
            fieldCursor := 0
            c := 0
            while c < caseCount {
                caseName := outCaseNameTexts[c]
                caseNames[c] = caseName
                fc := outCaseFieldCounts[c]
                names := new string[](fc)
                types := new string[](fc)
                f := 0
                while f < fc {
                    fieldName := outFieldNameTexts[fieldCursor]
                    names[f] = fieldName
                    fieldType := outFieldTypeTexts[fieldCursor]
                    types[f] = fieldType
                    fieldCursor = fieldCursor + 1
                    f = f + 1
                }
                caseFieldNames[c] = names
                caseFieldTypes[c] = types
                c = c + 1
            }

            unionTypeParams := typeParamNames ?? System.Array.Empty<string>()
            unionSpecials := ColumnarConstraintColumns.BuildSpecials(
                outWhereOwnerTexts,
                outWhereItemCodes,
                unionTypeParams,
                outResult[5]
            )
            unionConstraints := ColumnarConstraintColumns.BuildTypeConstraints(
                outWhereOwnerTexts,
                outWhereItemCodes,
                outWhereTypeTexts,
                unionTypeParams,
                outResult[5]
            )
            unions.Add(new ColumnarUnionInput(
                unionName,
                caseNames,
                caseFieldNames,
                caseFieldTypes,
                typeParamNames,
                isValueStruct,
                0,
                unionSpecials,
                unionConstraints
            ))
            unionSlot = unionSlot + 1
        }
        return true
    }

    // The declaration's parse scope (`ColumnarDeclineTrace.EnterParseDeclaration`), so a parse-stage
    // fault inside it names the declaration and its position.
    private static func TryParseColumnarFunctionAt(ck: int[], cs: int[], cv: int[], n: int, funcIndex: int, source: string, out input: ColumnarFunctionInput, isStatic: bool = false, isAsync: bool = false, isLocalFunction: bool = false, modifierFlags: int = 0, isBodylessNativeImport: bool = false, isBodylessAbstract: bool = false): bool {
        namePrefix := ""
        enclosing := ColumnarDeclineTrace.CurrentParseDeclaration()
        if isLocalFunction && enclosing != null && enclosing.Name.Length > 0 {
            namePrefix = enclosing.Name + "."
        }
        tokens := new ColumnarStructTokenTable(ck, cs, cv, n)
        name := ColumnarStructMethodMemberNameText(source, tokens, funcIndex)
        previous := EnterOwnedParseDeclaration(cs, cv, n, funcIndex, namePrefix + name)
        try {
            ThrowInjectedParseFault()
            return TryParseColumnarFunctionAtCore(ck, cs, cv, n, funcIndex, source, out input, isStatic, isAsync, isLocalFunction, modifierFlags, isBodylessNativeImport, isBodylessAbstract)
        } catch {
            ColumnarDeclineTrace.NoteParseFault()
            throw
        } finally {
            ColumnarDeclineTrace.LeaveParseDeclaration(previous)
        }
    }

    private static func TryParseColumnarFunctionAtCore(ck: int[], cs: int[], cv: int[], n: int, funcIndex: int, source: string, out input: ColumnarFunctionInput, isStatic: bool, isAsync: bool, isLocalFunction: bool, modifierFlags: int, isBodylessNativeImport: bool, isBodylessAbstract: bool): bool {
        input = null
        cap := ColumnarDeclarationScratchCapacity(ck, n, funcIndex)
        // The two bodyless member shapes read the SAME way: parse the signature, and never look for
        // a body. They differ only in what the emitter does afterwards — a P/Invoke stub or an
        // abstract slot — so the parse decision is one word.
        signatureOnly := isBodylessNativeImport || isBodylessAbstract

        functionNameTexts := new string[](1)
        returnTypeTexts := new string[](1)
        paramNameTexts := new string[](cap)
        paramTypeTexts := new string[](cap)
        paramModifierKinds := new int[](cap)
        paramDefaultKinds := new int[](cap)
        paramDefaultTexts := new string[](cap)
        Array.Fill(paramDefaultKinds, -1)
        paramTupleNameCounts := new int[](cap)
        paramTupleNameTexts := new string[](cap)
        returnTupleNameTexts := new string[](cap)
        returnLabeledTypeTexts := new string[](1)
        paramLabeledTypeTexts := new string[](cap)
        typeParamTexts := new string[](cap)
        typeParamSpecials := new int[](cap)
        typeParamConstraintCounts := new int[](cap)
        typeParamConstraintTypeTexts := new string[](cap)
        bk := new int[](cap)
        bvs := new int[](cap)
        bvl := new int[](cap)
        bcs := new int[](cap)
        bcc := new int[](cap)
        bci := new int[](cap)
        bss := new int[](cap)
        bsl := new int[](cap)
        localFunctionNodeIndices := new int[](cap)
        localFunctionTokenIndices := new int[](cap)
        result := new int[](9)

        paramCount := 0
        if signatureOnly {
            paramCount = ParseColumnarProductFunctionSignatureInfoInto(
                source,
                ck,
                cs,
                cv,
                n,
                funcIndex,
                functionNameTexts,
                returnTypeTexts,
                paramNameTexts,
                paramTypeTexts,
                paramModifierKinds,
                paramDefaultKinds,
                paramDefaultTexts,
                paramTupleNameCounts,
                paramTupleNameTexts,
                returnTupleNameTexts,
                returnLabeledTypeTexts,
                paramLabeledTypeTexts,
                typeParamTexts,
                typeParamSpecials,
                typeParamConstraintCounts,
                typeParamConstraintTypeTexts,
                result
            )
        } else {
            paramCount = ParseColumnarProductFunctionInfoInto(
                source,
                ck,
                cs,
                cv,
                n,
                funcIndex,
                isLocalFunction ? 1 : 0,
                functionNameTexts,
                returnTypeTexts,
                paramNameTexts,
                paramTypeTexts,
                paramModifierKinds,
                paramDefaultKinds,
                paramDefaultTexts,
                paramTupleNameCounts,
                paramTupleNameTexts,
                returnTupleNameTexts,
                returnLabeledTypeTexts,
                paramLabeledTypeTexts,
                typeParamTexts,
                typeParamSpecials,
                typeParamConstraintCounts,
                typeParamConstraintTypeTexts,
                bk,
                bvs,
                bvl,
                bcs,
                bcc,
                bci,
                bss,
                bsl,
                localFunctionNodeIndices,
                localFunctionTokenIndices,
                result
            )
        }
        if paramCount < 0 {
            return DeclineAtToken(ColumnarParseDeclines.FunctionBodyOrSignature, cs, cv, funcIndex, "")
        }

        functionName := functionNameTexts[0]
        returnCanonical := returnTypeTexts[0]
        paramNames := new string[](paramCount)
        paramCanonicals := new string[](paramCount)
        paramLabeledCanonicals := new string[](paramCount)
        parsedParamModifierKinds := new int[](paramCount)
        parsedParamDefaultKinds := new int[](paramCount)
        parsedParamDefaultTexts := new string[](paramCount)
        flatParamTupleNameIndex := 0
        p := 0
        while p < paramCount {
            paramName := paramNameTexts[p]
            paramType := paramTypeTexts[p]
            paramNames[p] = paramName
            paramCanonicals[p] = paramType
            paramLabeledCanonicals[p] = paramLabeledTypeTexts[p] ?? paramType
            parsedParamModifierKinds[p] = paramModifierKinds[p]
            parsedParamDefaultKinds[p] = paramDefaultKinds[p]
            parsedParamDefaultTexts[p] = paramDefaultKinds[p] >= 0 ? paramDefaultTexts[p] : ""
            tupleNameCount := paramTupleNameCounts[p]
            if tupleNameCount < 0 || flatParamTupleNameIndex + tupleNameCount > paramTupleNameTexts.Length {
                return DeclineAtToken(
                    ColumnarParseDeclines.FunctionParameterTupleNames,
                    cs,
                    cv,
                    funcIndex,
                    functionName
                )
            }
            // The kernel's per-parameter TOP-LEVEL name run is still validated -- a malformed run is a
            // parse decline -- but the emitter reads a parameter's element names off its LABELLED
            // canonical, which has the nested and generic-argument names this column never had.
            flatParamTupleNameIndex = flatParamTupleNameIndex + tupleNameCount
            p = p + 1
        }

        returnTupleNames: string[]? = null
        returnTupleNameCount := result[0]
        if returnTupleNameCount < 0 || returnTupleNameCount > returnTupleNameTexts.Length {
            return DeclineAtToken(
                ColumnarParseDeclines.FunctionReturnTupleNames,
                cs,
                cv,
                funcIndex,
                functionName
            )
        }
        if returnTupleNameCount > 0 {
            returnTupleNames = new string[](returnTupleNameCount)
            Array.Copy(returnTupleNameTexts, returnTupleNames, returnTupleNameCount)
        }

        bodyBrace := result[1]
        if !signatureOnly && (bodyBrace < 0 || bodyBrace >= n || !ColumnarTokenKindFacts.IsSupportedBodyStartKind(ck[bodyBrace])) {
            return DeclineAtToken(ColumnarParseDeclines.FunctionBody, cs, cv, funcIndex, functionName)
        }

        typeParamNames := System.Array.Empty<string>()
        typeParamCount := result[2]
        if typeParamCount > 0 {
            typeParamNames = new string[](typeParamCount)
            t := 0
            while t < typeParamCount {
                typeParamName := typeParamTexts[t]
                typeParamNames[t] = typeParamName
                t = t + 1
            }
        }

        whereItemCount := result[5]
        parsedTypeParamSpecials: int[]? = null
        typeParamTypeConstraints: string[][]? = null
        if whereItemCount > 0 {
            if typeParamNames.Length == 0 {
                return DeclineAtToken(
                    ColumnarParseDeclines.FunctionConstraintsWithoutTypeParameters,
                    cs,
                    cv,
                    funcIndex,
                    functionName
                )
            }
            parsedTypeParamSpecials = new int[](typeParamCount)
            typeParamTypeConstraints = new string[][](typeParamNames.Length)
            flatTypeConstraintIndex := 0
            t := 0
            while t < typeParamNames.Length {
                parsedTypeParamSpecials[t] = typeParamSpecials[t]
                constraintCount := typeParamConstraintCounts[t]
                if constraintCount < 0 || flatTypeConstraintIndex + constraintCount > typeParamConstraintTypeTexts.Length {
                    return DeclineAtToken(
                        ColumnarParseDeclines.FunctionConstraintMetadata,
                        cs,
                        cv,
                        funcIndex,
                        functionName
                    )
                }
                constraints := new string[](constraintCount)
                c := 0
                while c < constraintCount {
                    constraint := typeParamConstraintTypeTexts[flatTypeConstraintIndex + c]
                    constraints[c] = constraint
                    c = c + 1
                }
                typeParamTypeConstraints[t] = constraints
                flatTypeConstraintIndex = flatTypeConstraintIndex + constraintCount
                t = t + 1
            }
        }

        rootBlock := result[6]
        bodyNodeCount := result[7]
        if !signatureOnly && (bodyNodeCount <= 0 || rootBlock < 0 || rootBlock >= bodyNodeCount) {
            return DeclineAtToken(ColumnarParseDeclines.FunctionBodyNodes, cs, cv, funcIndex, functionName)
        }

        bodyNodes: ColumnarNodeTable = null
        if signatureOnly {
            bodyNodes = new ColumnarNodeTable(
                System.Array.Empty<int>(),
                System.Array.Empty<int>(),
                System.Array.Empty<int>(),
                System.Array.Empty<int>(),
                System.Array.Empty<int>(),
                System.Array.Empty<int>(),
                System.Array.Empty<int>(),
                System.Array.Empty<int>()
            )
        } else {
            bodyNodes = BuildTrimmedNodeTable(bk, bvs, bvl, bcs, bcc, bci, bss, bsl, bodyNodeCount)
        }

        nativeImportLibraryName := ""
        nativeImportEntryPoint := ""
        if isBodylessNativeImport {
            nativeImportTexts := new string[](2)
            if ParseColumnarNativeImportInfoInto(
                source,
                ck,
                cs,
                cv,
                n,
                funcIndex,
                functionName,
                nativeImportTexts
            ) != 1 {
                return DeclineAtToken(ColumnarParseDeclines.FunctionNativeImport, cs, cv, funcIndex, functionName)
            }
            nativeImportLibraryName = nativeImportTexts[0]
            nativeImportEntryPoint = nativeImportTexts[1]
            rootBlock = -1
            bodyNodeCount = 0
        }

        if isBodylessAbstract {
            rootBlock = -1
            bodyNodeCount = 0
        }

        parsedInput := new ColumnarFunctionInput(
            functionName,
            returnCanonical,
            paramNames,
            paramCanonicals,
            bodyNodes,
            rootBlock,
            isStatic,
            typeParamNames,
            parsedTypeParamSpecials,
            typeParamTypeConstraints,
            returnTupleNames,
            parsedParamModifierKinds,
            parsedParamDefaultKinds,
            parsedParamDefaultTexts,
            isAsync,
            modifierFlags,
            0,
            isBodylessNativeImport,
            nativeImportLibraryName,
            nativeImportEntryPoint,
            returnLabeledTypeTexts[0] ?? returnCanonical,
            paramLabeledCanonicals
        )
        parsedInput.SourceAttributes = ColumnarSourceAttributes.Read(source, ck, cs, cv, funcIndex)
        parsedInput.ParameterSourceAttributes = ColumnarSourceAttributes.ReadParameters(source, ck, cs, cv, funcIndex, paramNames.Length)
        parsedInput.IsExtensionMethod = HasExtensionReceiverParameter(source, ck, cs, cv, n, funcIndex)
        input = parsedInput

        localFunctionCount := result[8]
        if localFunctionCount < 0 || localFunctionCount > localFunctionNodeIndices.Length {
            return DeclineAtToken(
                ColumnarParseDeclines.FunctionLocalFunctionMetadata,
                cs,
                cv,
                funcIndex,
                functionName
            )
        }
        lf := 0
        while lf < localFunctionCount {
            localFn: ColumnarFunctionInput = null
            // `async func` before the local function's own `func` keyword (token kind 68). This
            // preserves the modifier for async-local state-machine realization and diagnostics.
            localFunctionIsAsync := localFunctionTokenIndices[lf] > 0 && ck[localFunctionTokenIndices[lf] - 1] == 68
            if !TryParseColumnarFunctionAt(
                ck,
                cs,
                cv,
                n,
                localFunctionTokenIndices[lf],
                source,
                out localFn,
                false,
                localFunctionIsAsync,
                true,
                0,
                false,
                false
            ) {
                return DeclineAtToken(
                    ColumnarParseDeclines.LocalFunction,
                    cs,
                    cv,
                    localFunctionTokenIndices[lf],
                    functionName
                )
            }
            if parsedInput.LocalFunctions == null {
                parsedInput.LocalFunctions = new List<ColumnarLocalFunctionInput>()
            }
            parsedInput.LocalFunctions.Add(new ColumnarLocalFunctionInput(localFunctionNodeIndices[lf], localFn))
            lf = lf + 1
        }
        return true
    }

    // Signature projection carries parameter types and modifiers; the CLR emitter also needs to
    // know whether parameter zero is the extension receiver. Read the marker from the same token
    // stream after the declaration's opening parenthesis.
    private static func HasExtensionReceiverParameter(source: string, kinds: int[], starts: int[], valueLengths: int[], count: int, funcIndex: int): bool {
        index := funcIndex
        while index < count && kinds[index] != ColumnarTokenKindFacts.LeftParenKind {
            index = index + 1
        }
        if index + 1 >= count || source == null {
            return false
        }

        receiverIndex := index + 1
        return ParserDeclarationTokenTextEquals(source, starts[receiverIndex], valueLengths[receiverIndex], "this")
    }

    // The declaration's parse scope (`ColumnarDeclineTrace.EnterParseDeclaration`), so a parse-stage
    // fault inside it names the declaration and its position.
    private static func TryParseColumnarConstructorAt(ck: int[], cs: int[], cv: int[], n: int, ctorIndex: int, source: string, ownerName: string, out input: ColumnarConstructorInput): bool {
        previous := EnterOwnedParseDeclaration(cs, cv, n, ctorIndex, ownerName)
        try {
            ThrowInjectedParseFault()
            return TryParseColumnarConstructorAtCore(ck, cs, cv, n, ctorIndex, source, out input)
        } catch {
            ColumnarDeclineTrace.NoteParseFault()
            throw
        } finally {
            ColumnarDeclineTrace.LeaveParseDeclaration(previous)
        }
    }

    private static func TryParseColumnarConstructorAtCore(ck: int[], cs: int[], cv: int[], n: int, ctorIndex: int, source: string, out input: ColumnarConstructorInput): bool {
        input = null
        cap := ColumnarDeclarationScratchCapacity(ck, n, ctorIndex) * 4
        paramNameTexts := new string[](cap)
        paramTypeTexts := new string[](cap)
        paramLabeledTypeTexts := new string[](cap)
        paramModifierKinds := new int[](cap)
        caKinds := new int[](cap)
        caStarts := new int[](cap)
        caLengths := new int[](cap)
        caTexts := new string[](cap)
        bk := new int[](cap)
        bvs := new int[](cap)
        bvl := new int[](cap)
        bcs := new int[](cap)
        bcc := new int[](cap)
        bci := new int[](cap)
        bss := new int[](cap)
        bsl := new int[](cap)
        ctorResult := new int[](6)
        paramCount := ParseColumnarConstructorInfoInto(
            source,
            ck,
            cs,
            cv,
            n,
            ctorIndex,
            paramNameTexts,
            paramTypeTexts,
            paramLabeledTypeTexts,
            paramModifierKinds,
            caKinds,
            caStarts,
            caLengths,
            caTexts,
            bk,
            bvs,
            bvl,
            bcs,
            bcc,
            bci,
            bss,
            bsl,
            ctorResult
        )
        if paramCount < 0 {
            return DeclineAtToken(ColumnarParseDeclines.Constructor, cs, cv, ctorIndex, "constructor")
        }

        paramNames := new string[](paramCount)
        paramCanonicals := new string[](paramCount)
        paramLabeledCanonicals := new string[](paramCount)
        parsedParamModifierKinds := new int[](paramCount)
        parsedParamDefaultKinds := new int[](paramCount)
        parsedParamDefaultTexts := new string[](paramCount)
        p := 0
        while p < paramCount {
            paramName := paramNameTexts[p]
            paramNames[p] = paramName
            paramCanonical := paramTypeTexts[p]
            paramCanonicals[p] = paramCanonical
            paramLabeledCanonicals[p] = paramLabeledTypeTexts[p] ?? paramCanonical
            parsedParamModifierKinds[p] = paramModifierKinds[p]
            parsedParamDefaultKinds[p] = caKinds[p]
            parsedParamDefaultTexts[p] = caKinds[p] >= 0 ? caTexts[p] : ""
            p = p + 1
        }

        bodyBrace := ctorResult[1]
        if bodyBrace < 0 || bodyBrace >= n || !ColumnarTokenKindFacts.IsSupportedBlockBodyStartKind(ck[bodyBrace]) {
            return DeclineAtToken(ColumnarParseDeclines.ConstructorBody, cs, cv, ctorIndex, "constructor")
        }
        chainArgCount := ctorResult[3]
        if chainArgCount < 0 {
            return DeclineAtToken(ColumnarParseDeclines.ConstructorChain, cs, cv, ctorIndex, "constructor")
        }

        bodyRoot := ctorResult[4]
        bodyNodeCount := ctorResult[5]
        if bodyNodeCount <= 0 || bodyRoot < 0 || bodyRoot >= bodyNodeCount {
            return DeclineAtToken(ColumnarParseDeclines.ConstructorBodyNodes, cs, cv, ctorIndex, "constructor")
        }

        chainArgKinds := new int[](chainArgCount)
        chainArgTexts := new string[](chainArgCount)
        chainArgNames := new string[](chainArgCount)
        chainArgNodes := new ColumnarNodeTable[](chainArgCount)
        chainArgRoots := new int[](chainArgCount)
        a := 0
        while a < chainArgCount {
            chainArgIndex := paramCount + a
            chainArgKinds[a] = caKinds[chainArgIndex]
            chainArgNames[a] = caTexts[chainArgIndex]
            chainArgText := source.Substring(caStarts[chainArgIndex], caLengths[chainArgIndex])
            chainNodes: ColumnarNodeTable = null
            chainRoot := -1
            if !TryBuildExpressionSpanNodeTable(
                source,
                ck,
                cs,
                cv,
                n,
                caStarts[chainArgIndex],
                caLengths[chainArgIndex],
                out chainNodes,
                out chainRoot
            ) {
                return DeclineAtToken(ColumnarParseDeclines.ConstructorChain, cs, cv, ctorIndex, "constructor")
            }
            if chainArgKinds[a] == 41 && chainNodes.Kind(chainRoot) == ColumnarExpressionNodeKind.NewExpression && chainNodes.ChildCount(chainRoot) == 1 {
                typeRoot := chainNodes.Child(chainRoot, 0)
                typeStart := chainNodes.SpanStart(typeRoot)
                typeLength := chainNodes.SpanLength(typeRoot)
                if typeStart >= 0 && typeLength > 0 && typeStart + typeLength <= source.Length {
                    chainArgText = source.Substring(typeStart, typeLength)
                }
            }
            chainArgTexts[a] = chainArgText
            chainArgNodes[a] = chainNodes
            chainArgRoots[a] = chainRoot
            a = a + 1
        }

        bodyNodes := BuildTrimmedNodeTable(bk, bvs, bvl, bcs, bcc, bci, bss, bsl, bodyNodeCount)
        body := new ColumnarFunctionInput(
            "constructor",
            "void",
            paramNames,
            paramCanonicals,
            bodyNodes,
            bodyRoot,
            false,
            null,
            null,
            null,
            null,
            parsedParamModifierKinds,
            null,
            null,
            false,
            0,
            0,
            false,
            "",
            "",
            "void",
            paramLabeledCanonicals
        )
        isSynthesizedInitializer := ctorIndex >= 0 && ctorIndex < n && ColumnarTokenKindFacts.IsSynthesizedPrimaryConstructorKind(ck[ctorIndex])
        parsedInput := new ColumnarConstructorInput(
            body,
            ctorResult[0],
            chainArgKinds,
            chainArgTexts,
            parsedParamDefaultKinds,
            parsedParamDefaultTexts,
            isSynthesizedInitializer,
            0
        )
        body.SourceAttributes = ColumnarSourceAttributes.Read(source, ck, cs, cv, ctorIndex)
        // A CONSTRUCTOR'S PARAMETERS CARRY ATTRIBUTES THE SAME WAY A FUNCTION'S DO. The reader walks
        // forward from the declaration token to its `(` and back from each parameter's name, so the
        // one scan answers both an explicit `constructor(...)` and the synthesized constructor a
        // primary parameter list declares — whose token is the type keyword itself.
        body.ParameterSourceAttributes = ColumnarSourceAttributes.ReadParameters(source, ck, cs, cv, ctorIndex, paramCount)
        parsedInput.ChainArgNodes = chainArgNodes
        parsedInput.ChainArgRoots = chainArgRoots
        parsedInput.ChainArgNames = chainArgNames
        input = parsedInput
        parsedInput.VisibilityModifierFlags = ColumnarConstructorDeclarationMetadataModifierFlagsAt(ck, ctorIndex)
        return true
    }

    // The declaration's parse scope (`ColumnarDeclineTrace.EnterParseDeclaration`), so a parse-stage
    // fault inside it names the declaration and its position.
    private static func TryParseColumnarPropertyAt(ck: int[], cs: int[], cv: int[], n: int, propIndex: int, source: string, out input: ColumnarPropertyInput, isStatic: bool = false, hasMsBuildRequiredAttribute: bool = false, hasMsBuildOutputAttribute: bool = false, isRequired: bool = false, isInitOnly: bool = false): bool {
        tokens := new ColumnarStructTokenTable(ck, cs, cv, n)
        propertyName := ColumnarStructPropertyMemberNameText(source, tokens, propIndex)
        previous := EnterOwnedParseDeclaration(cs, cv, n, propIndex, propertyName)
        try {
            ThrowInjectedParseFault()
            return TryParseColumnarPropertyAtCore(ck, cs, cv, n, propIndex, source, out input, isStatic, hasMsBuildRequiredAttribute, hasMsBuildOutputAttribute, isRequired, isInitOnly)
        } catch {
            ColumnarDeclineTrace.NoteParseFault()
            throw
        } finally {
            ColumnarDeclineTrace.LeaveParseDeclaration(previous)
        }
    }

    private static func TryParseColumnarPropertyAtCore(ck: int[], cs: int[], cv: int[], n: int, propIndex: int, source: string, out input: ColumnarPropertyInput, isStatic: bool, hasMsBuildRequiredAttribute: bool, hasMsBuildOutputAttribute: bool, isRequired: bool, isInitOnly: bool): bool {
        input = null
        cap := ColumnarDeclarationScratchCapacity(ck, n, propIndex)
        gk := new int[](cap)
        gvs := new int[](cap)
        gvl := new int[](cap)
        gcs := new int[](cap)
        gcc := new int[](cap)
        gci := new int[](cap)
        gss := new int[](cap)
        gsl := new int[](cap)
        stk := new int[](cap)
        stvs := new int[](cap)
        stvl := new int[](cap)
        stcs := new int[](cap)
        stcc := new int[](cap)
        stci := new int[](cap)
        stss := new int[](cap)
        stsl := new int[](cap)
        propInfo := new int[](10)
        propNameTexts := new string[](1)
        propTypeTexts := new string[](1)
        accessorKind := ParseColumnarPropertyInfoInto(
            source,
            ck,
            cs,
            cv,
            n,
            propIndex,
            propNameTexts,
            propTypeTexts,
            gk,
            gvs,
            gvl,
            gcs,
            gcc,
            gci,
            gss,
            gsl,
            stk,
            stvs,
            stvl,
            stcs,
            stcc,
            stci,
            stss,
            stsl,
            propInfo
        )
        if accessorKind < 0 {
            return DeclineAtToken(ColumnarParseDeclines.PropertyDeclaration, cs, cv, propIndex, "")
        }

        propName := propNameTexts[0]
        propType := propTypeTexts[0]
        getBodyBrace := propInfo[4]
        if getBodyBrace < 0 || getBodyBrace >= n || !ColumnarTokenKindFacts.IsSupportedBodyStartKind(ck[getBodyBrace]) {
            return DeclineAtToken(ColumnarParseDeclines.PropertyGetter, cs, cv, propIndex, propName)
        }
        getBodyRoot := propInfo[6]
        getBodyNodeCount := propInfo[7]
        if getBodyNodeCount <= 0 || getBodyRoot < 0 || getBodyRoot >= getBodyNodeCount {
            return DeclineAtToken(ColumnarParseDeclines.PropertyGetterNodes, cs, cv, propIndex, propName)
        }
        indexParamNames := System.Array.Empty<string>()
        indexParamTypes := System.Array.Empty<string>()
        declarationTokens := new ParserDeclarationTokenTable(ck, cs, cv)
        if IsColumnarIndexerDeclaration(declarationTokens, n, propIndex) {
            parameterType := new ParserDeclarationResultTable(new int[](2))
            if ParseColumnarIndexerParameterCore(declarationTokens, n, propIndex, parameterType) < 0 {
                return false
            }

            indexParamNames = [source.Substring(cs[propIndex + 3], cv[propIndex + 3])]
            indexParamTypes = [ParserDeclarationCanonicalTypeText(source, parameterType.Values[0], parameterType.Values[1])]
        }

        getterNodes := BuildTrimmedNodeTable(gk, gvs, gvl, gcs, gcc, gci, gss, gsl, getBodyNodeCount)
        getter := new ColumnarFunctionInput(
            "get_" + propName,
            propType,
            indexParamNames,
            indexParamTypes,
            getterNodes,
            getBodyRoot,
            false,
            null,
            null,
            null,
            null,
            null,
            null,
            null,
            false,
            0,
            0,
            false,
            "",
            ""
        )

        setter: ColumnarFunctionInput? = null
        if accessorKind == 1 {
            setBodyBrace := propInfo[5]
            if setBodyBrace < 0 || setBodyBrace >= n || !ColumnarTokenKindFacts.IsSupportedBlockBodyStartKind(ck[setBodyBrace]) {
                return DeclineAtToken(ColumnarParseDeclines.PropertySetter, cs, cv, propIndex, propName)
            }
            setBodyRoot := propInfo[8]
            setBodyNodeCount := propInfo[9]
            if setBodyNodeCount <= 0 || setBodyRoot < 0 || setBodyRoot >= setBodyNodeCount {
                return DeclineAtToken(ColumnarParseDeclines.PropertySetterNodes, cs, cv, propIndex, propName)
            }
            setterNodes := BuildTrimmedNodeTable(stk, stvs, stvl, stcs, stcc, stci, stss, stsl, setBodyNodeCount)
            setterNames := new string[](indexParamNames.Length + 1)
            setterTypes := new string[](indexParamTypes.Length + 1)
            if indexParamNames.Length != 0 {
                setterNames[0] = indexParamNames[0]
                setterTypes[0] = indexParamTypes[0]
            }

            setterNames[indexParamNames.Length] = "value"
            setterTypes[indexParamTypes.Length] = propType
            setter = new ColumnarFunctionInput(
                "set_" + propName,
                "void",
                setterNames,
                setterTypes,
                setterNodes,
                setBodyRoot,
                false,
                null,
                null,
                null,
                null,
                null,
                null,
                null,
                false,
                0,
                0,
                false,
                "",
                ""
            )
        } else if accessorKind != 0 {
            return DeclineAtToken(ColumnarParseDeclines.PropertyAccessorKind, cs, cv, propIndex, propName)
        }

        // N# WRITES ATTRIBUTES ON THE PROPERTY, NEVER ON AN ACCESSOR — there is no `[...]` position
        // inside the accessor braces to write one in — so a property's attributes are the attributes
        // of EVERY accessor it declares. `[MethodImpl(...)]` on a property therefore marks its getter
        // and its setter alike, which is the only reading that can express what C#'s per-accessor
        // `[MethodImpl]` expresses.
        propertyAttributes := ColumnarSourceAttributes.Read(source, ck, cs, cv, propIndex)
        getter.SourceAttributes = propertyAttributes
        getter.SourceMemberName = propName
        if setter != null {
            setter.SourceAttributes = propertyAttributes
            setter.SourceMemberName = propName
        }
        parsedInput := new ColumnarPropertyInput(propName, propType, getter, setter, isStatic, 0, hasMsBuildRequiredAttribute, hasMsBuildOutputAttribute, isRequired, isInitOnly)
        parsedInput.VisibilityModifierFlags = VisibilityModifierFlagsBeforeDeclaration(ck, propIndex)
        input = parsedInput
        return true
    }

    private static func TryGetColumnarInterfaceInputs(source: string, tokens: ColumnarTokenizedSource, interfaceIndices: int[], interfaceIndexCount: int, out interfaceInputs: List<ColumnarInterfaceInput>): bool {
        interfaceInputs = new List<ColumnarInterfaceInput>()
        ck := tokens.Kinds
        cs := tokens.Starts
        cv := tokens.ValueLengths
        n := tokens.Count

        interfaceSlot := 0
        while interfaceSlot < interfaceIndexCount {
            interfaceIndex := interfaceIndices[interfaceSlot]
            cap := ColumnarDeclarationScratchCapacity(ck, n, interfaceIndex)
            outMethodFuncIndices := new int[](cap)
            outBaseNameTexts := new string[](cap)
            outInterfaceNameTexts := new string[](1)
            outMethodNameTexts := new string[](cap)
            outMethodReturnTexts := new string[](cap)
            outMethodParamCounts := new int[](cap)
            outMethodBodyFlags := new int[](cap)
            outMethodParamNameTexts := new string[](cap)
            outMethodParamTypeTexts := new string[](cap)
            outMethodParamModifierKinds := new int[](cap)
            outTypeParamTexts := new string[](cap)
            outWhereOwnerTexts := new string[](cap)
            outWhereItemCodes := new int[](cap)
            outWhereTypeTexts := new string[](cap)
            outEventNameTexts := new string[](cap)
            outEventTypeTexts := new string[](cap)
            outPropertyNameTexts := new string[](cap)
            outPropertyTypeTexts := new string[](cap)
            outResult := new int[](9)
            methodCount := ParseColumnarInterfaceInfoInto(
                source,
                ck,
                cs,
                cv,
                n,
                interfaceIndex,
                outMethodFuncIndices,
                outBaseNameTexts,
                outInterfaceNameTexts,
                outMethodNameTexts,
                outMethodReturnTexts,
                outMethodParamCounts,
                outMethodBodyFlags,
                outMethodParamNameTexts,
                outMethodParamTypeTexts,
                outMethodParamModifierKinds,
                outTypeParamTexts,
                outWhereOwnerTexts,
                outWhereItemCodes,
                outWhereTypeTexts,
                outResult,
                outEventNameTexts,
                outEventTypeTexts,
                outPropertyNameTexts,
                outPropertyTypeTexts
            )
            if methodCount < 0 {
                return DeclineAtToken(ColumnarParseDeclines.InterfaceDeclaration, cs, cv, interfaceIndex, "")
            }

            interfaceName := outInterfaceNameTexts[0]
            baseInterfaceNames := ColumnarConstraintColumns.TrimTexts(outBaseNameTexts, outResult[2])
            typeParamCount := outResult[4]
            if typeParamCount < 0 || typeParamCount > outTypeParamTexts.Length {
                return DeclineAtToken(
                    ColumnarParseDeclines.InterfaceTypeParameterMetadata,
                    cs,
                    cv,
                    interfaceIndex,
                    interfaceName
                )
            }
            typeParamNames := new string[](typeParamCount)
            tp := 0
            while tp < typeParamCount {
                if string.IsNullOrWhiteSpace(outTypeParamTexts[tp]) {
                    return DeclineAtToken(
                        ColumnarParseDeclines.InterfaceTypeParameterName,
                        cs,
                        cv,
                        interfaceIndex,
                        interfaceName
                    )
                }
                typeParamNames[tp] = outTypeParamTexts[tp]
                tp = tp + 1
            }

            methodNames := new string[](methodCount)
            methodReturns := new string[](methodCount)
            methodParamNames := new string[][](methodCount)
            methodParamCanonicals := new string[][](methodCount)
            methodParamModifierKinds := new int[][](methodCount)
            methodBodies := new ColumnarFunctionInput?[](methodCount)
            flatParamCount := outResult[3]
            if flatParamCount < 0 {
                return DeclineAtToken(
                    ColumnarParseDeclines.InterfaceFlatParameterMetadata,
                    cs,
                    cv,
                    interfaceIndex,
                    interfaceName
                )
            }
            paramCursor := 0
            m := 0
            while m < methodCount {
                methodName := outMethodNameTexts[m]
                methodNames[m] = methodName
                methodReturns[m] = outMethodReturnTexts[m]
                paramCount := outMethodParamCounts[m]
                if paramCount < 0 || paramCursor + paramCount > flatParamCount {
                    return DeclineAtToken(
                        ColumnarParseDeclines.InterfaceMethodParameterMetadata,
                        cs,
                        cv,
                        interfaceIndex,
                        interfaceName + "." + methodName
                    )
                }
                methodParamNames[m] = new string[](paramCount)
                methodParamCanonicals[m] = new string[](paramCount)
                methodParamModifierKinds[m] = new int[](paramCount)
                p := 0
                while p < paramCount {
                    flatSlot := paramCursor + p
                    methodParamNames[m][p] = outMethodParamNameTexts[flatSlot]
                    methodParamCanonicals[m][p] = outMethodParamTypeTexts[flatSlot]
                    methodParamModifierKinds[m][p] = outMethodParamModifierKinds[flatSlot]
                    p = p + 1
                }
                paramCursor = paramCursor + paramCount
                if outMethodBodyFlags[m] == 1 {
                    bodyInput: ColumnarFunctionInput = null
                    if !TryParseColumnarFunctionAt(
                        ck,
                        cs,
                        cv,
                        n,
                        outMethodFuncIndices[m],
                        source,
                        out bodyInput,
                        false,
                        false,
                        false,
                        0,
                        false,
                        false
                    ) {
                        return DeclineAtToken(
                            ColumnarParseDeclines.InterfaceMethodBody,
                            cs,
                            cv,
                            outMethodFuncIndices[m],
                            interfaceName + "." + methodName
                        )
                    }
                    methodBodies[m] = bodyInput
                } else if outMethodBodyFlags[m] != 0 {
                    return DeclineAtToken(
                        ColumnarParseDeclines.InterfaceMethodBodyFlag,
                        cs,
                        cv,
                        interfaceIndex,
                        interfaceName + "." + methodName
                    )
                }
                m = m + 1
            }
            if paramCursor != flatParamCount {
                return DeclineAtToken(
                    ColumnarParseDeclines.InterfaceParameterCount,
                    cs,
                    cv,
                    interfaceIndex,
                    interfaceName
                )
            }

            interfaceSpecials := ColumnarConstraintColumns.BuildSpecials(
                outWhereOwnerTexts,
                outWhereItemCodes,
                typeParamNames,
                outResult[6]
            )
            interfaceConstraints := ColumnarConstraintColumns.BuildTypeConstraints(
                outWhereOwnerTexts,
                outWhereItemCodes,
                outWhereTypeTexts,
                typeParamNames,
                outResult[6]
            )
            interfaceEventCount := outResult[7]
            if interfaceEventCount < 0 || interfaceEventCount > outEventNameTexts.Length {
                return DeclineAtToken(
                    ColumnarParseDeclines.InterfaceDeclaration,
                    cs,
                    cv,
                    interfaceIndex,
                    interfaceName
                )
            }
            interfaceEventNames := new string[](interfaceEventCount)
            interfaceEventHandlers := new string[](interfaceEventCount)
            ev := 0
            while ev < interfaceEventCount {
                if string.IsNullOrWhiteSpace(outEventNameTexts[ev]) || string.IsNullOrWhiteSpace(outEventTypeTexts[ev]) {
                    return DeclineAtToken(
                        ColumnarParseDeclines.InterfaceDeclaration,
                        cs,
                        cv,
                        interfaceIndex,
                        interfaceName
                    )
                }
                interfaceEventNames[ev] = outEventNameTexts[ev]
                interfaceEventHandlers[ev] = outEventTypeTexts[ev]
                ev = ev + 1
            }
            interfacePropertyCount := outResult[8]
            if interfacePropertyCount < 0 || interfacePropertyCount > outPropertyNameTexts.Length {
                return DeclineAtToken(
                    ColumnarParseDeclines.InterfaceDeclaration,
                    cs,
                    cv,
                    interfaceIndex,
                    interfaceName
                )
            }
            interfacePropertyNames := new string[](interfacePropertyCount)
            interfacePropertyTypes := new string[](interfacePropertyCount)
            vm := 0
            while vm < interfacePropertyCount {
                if string.IsNullOrWhiteSpace(outPropertyNameTexts[vm]) || string.IsNullOrWhiteSpace(outPropertyTypeTexts[vm]) {
                    return DeclineAtToken(
                        ColumnarParseDeclines.InterfaceDeclaration,
                        cs,
                        cv,
                        interfaceIndex,
                        interfaceName
                    )
                }
                interfacePropertyNames[vm] = outPropertyNameTexts[vm]
                interfacePropertyTypes[vm] = outPropertyTypeTexts[vm]
                vm = vm + 1
            }
            interfaceInput := new ColumnarInterfaceInput(
                interfaceName,
                baseInterfaceNames,
                methodNames,
                methodReturns,
                methodParamNames,
                methodParamCanonicals,
                methodBodies,
                typeParamNames,
                0,
                methodParamModifierKinds,
                interfaceSpecials,
                interfaceConstraints,
                interfaceEventNames,
                interfaceEventHandlers,
                interfacePropertyNames,
                interfacePropertyTypes,
                interfaceIndex > 0 && ColumnarTokenKindFacts.IsDuckInterfaceModifierKind(ck[interfaceIndex - 1])
            )
            interfaceInput.VisibilityModifierFlags = VisibilityModifierFlagsBeforeDeclaration(ck, interfaceIndex)
            interfaceInputs.Add(interfaceInput)
            interfaceSlot = interfaceSlot + 1
        }
        return true
    }

    private static func VisibilityModifierFlagsBeforeDeclaration(ck: int[], declarationIndex: int): int {
        if declarationIndex <= 0 || declarationIndex >= ck.Length {
            return 0
        }

        flags := 0
        scan := declarationIndex - 1
        scanning := true
        while scan >= 0 && scanning {
            if ColumnarTokenKindFacts.IsDuckInterfaceModifierKind(ck[scan]) {
                scan = scan - 1
            } else if ParserDeclarationMemberModifierKind(ck[scan]) != 0 {
                modifierFlag := ParserDeclarationMemberModifierFlag(ck[scan])
                if modifierFlag == 1 || modifierFlag == 2 || modifierFlag == 4 || modifierFlag == 8 {
                    flags = flags | modifierFlag
                }
                scan = scan - 1
            } else if ck[scan] == 132 {
                bracketDepth := 1
                scan = scan - 1
                while scan >= 0 && bracketDepth > 0 {
                    if ck[scan] == 132 {
                        bracketDepth = bracketDepth + 1
                    } else if ck[scan] == 131 {
                        bracketDepth = bracketDepth - 1
                    }
                    scan = scan - 1
                }
                if bracketDepth != 0 {
                    scanning = false
                }
            } else {
                scanning = false
            }
        }
        return flags
    }
}
