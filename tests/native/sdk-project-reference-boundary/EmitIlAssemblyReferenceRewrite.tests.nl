namespace NSharpLang.SdkProjectReferenceBoundary.Tests

import System
import System.IO

test "assembly identity lookup reuses the first exact row and copies culture and token only for a new row" {
    module := EmitTaskNewCecilModule("identity-fixture")
    try {
        references := EmitTaskAssemblyReferences(module)
        firstToken := EmitTaskByteArray([1, 1, 1, 1, 1, 1, 1, 1])
        secondToken := EmitTaskByteArray([2, 2, 2, 2, 2, 2, 2, 2])
        ownerToken := EmitTaskByteArray([9, 8, 7, 6, 5, 4, 3, 2])
        first := EmitTaskNewAssemblyNameReference("Shared.Identity", new Version(4, 5, 6, 7), "en-US", firstToken)
        second := EmitTaskNewAssemblyNameReference("Shared.Identity", new Version(4, 5, 6, 7), "de-DE", secondToken)
        EmitTaskCollectionAdd(references, first)
        EmitTaskCollectionAdd(references, second)

        exactOwner := EmitTaskNewAssemblyNameDefinition("Shared.Identity", new Version(4, 5, 6, 7), "fr-FR", ownerToken)
        exactArguments := new object?[](2)
        EmitTaskPut(exactArguments, 0, module)
        EmitTaskPut(exactArguments, 1, exactOwner)
        exact := EmitTaskInvokeWriter("GetOrAddAssemblyReference", 2, exactArguments)
        assert Object.ReferenceEquals(exact, first)
        assert EmitTaskCollectionCount(references) == 2
        assert Convert.ToString(EmitTaskObjectProperty(exact, "Culture")) == "en-US"
        assert EmitTaskObjectBytesEqual(EmitTaskObjectProperty(exact, "PublicKeyToken"), firstToken)

        newOwner := EmitTaskNewAssemblyNameDefinition("New.Identity", new Version(8, 1, 0, 0), "fr-FR", ownerToken)
        newArguments := new object?[](2)
        EmitTaskPut(newArguments, 0, module)
        EmitTaskPut(newArguments, 1, newOwner)
        added := EmitTaskInvokeWriter("GetOrAddAssemblyReference", 2, newArguments)
        if added == null {
            throw new InvalidOperationException("GetOrAddAssemblyReference returned null for a new identity.")
        }
        assert EmitTaskCollectionCount(references) == 3
        assert Object.ReferenceEquals(EmitTaskCollectionItem(references, 2), added)
        assert Convert.ToString(EmitTaskObjectProperty(added, "Name")) == "New.Identity"
        assert Convert.ToString(EmitTaskObjectProperty(added, "Version")) == "8.1.0.0"
        assert Convert.ToString(EmitTaskObjectProperty(added, "Culture")) == "fr-FR"
        assert EmitTaskObjectBytesEqual(EmitTaskObjectProperty(added, "PublicKeyToken"), ownerToken)
    } finally {
        EmitTaskDispose(module)
    }
}

test "implementation rescoping moves framework TypeRefs off System.Private.CoreLib and drops the unused corelib row" {
    assembly := EmitTaskReadAssembly(typeof(SdkBoundaryRun).get_Assembly().get_Location())
    try {
        module := EmitTaskObjectProperty(assembly, "MainModule")
        stringReference := EmitTaskFindTypeReference(assembly, "System.String")
        if stringReference == null {
            throw new InvalidOperationException("The emitted fixture contained no System.String TypeRef.")
        }
        assert EmitTaskTypeReferenceScopeName(stringReference) == "System.Runtime"
        assert EmitTaskFindAssemblyReference(module, "System.Private.CoreLib") == null
    } finally {
        EmitTaskDispose(assembly)
    }
}

test "RescopeImplementation returns the input bytes unchanged when given no framework references" {
    sourceBytes := File.ReadAllBytes(typeof(SdkBoundaryRun).get_Assembly().get_Location())
    arguments := new object?[](2)
    EmitTaskPut(arguments, 0, sourceBytes)
    EmitTaskPut(arguments, 1, EmitTaskStringList(new string[](0)))
    resultBytes := EmitTaskInvokeWriter("RescopeImplementation", 2, arguments) as byte[]
    if resultBytes == null {
        throw new InvalidOperationException("RescopeImplementation returned null.")
    }
    assert EmitTaskBytesEqual(sourceBytes, resultBytes)
}

// THE TASK NO LONGER REWRITES ANYTHING; IT COPIES. The compiler writes its surface beside the
// implementation and the task places that file where MSBuild asked for it, falling back to the
// implementation only when the compiler wrote no surface at all.
test "the task copies the compiler's reference assembly and falls back to the implementation when none was written" {
    scratch := EmitTaskScratch("reference-copy")
    try {
        sourceAssembly := typeof(SdkBoundaryRun).get_Assembly().get_Location()
        implementation := Path.Combine(scratch, "Implementation.dll")
        referenceOutput := Path.Combine(Path.Combine(scratch, "refint"), "Implementation.dll")
        File.Copy(sourceAssembly, implementation)
        originalBytes := File.ReadAllBytes(implementation)

        fallbackTask := EmitTaskNewTask()
        EmitTaskSetObjectProperty(fallbackTask, "TargetAssemblyPath", implementation)
        EmitTaskSetObjectProperty(fallbackTask, "TargetReferenceAssemblyPath", referenceOutput)
        EmitTaskSetReferences(fallbackTask, new string[](0))
        arguments := new object?[](0)
        ignored := EmitTaskInvokePrivate(fallbackTask, "SynchronizeReferenceAssembly", 0, arguments)
        _ = ignored
        assert File.Exists(referenceOutput)
        assert EmitTaskBytesEqual(originalBytes, File.ReadAllBytes(referenceOutput))

        emittedSurface := Path.Combine(Path.Combine(scratch, "nsharpref"), "Implementation.dll")
        Directory.CreateDirectory(Path.GetDirectoryName(emittedSurface) ?? scratch)
        surfaceBytes := EmitTaskByteArray([1, 2, 3, 4, 5])
        File.WriteAllBytes(emittedSurface, surfaceBytes)
        ignored = EmitTaskInvokePrivate(fallbackTask, "SynchronizeReferenceAssembly", 0, arguments)
        _ = ignored
        assert EmitTaskBytesEqual(surfaceBytes, File.ReadAllBytes(referenceOutput))

        missingTask := EmitTaskNewTask()
        EmitTaskSetObjectProperty(missingTask, "TargetAssemblyPath", Path.Combine(scratch, "missing.dll"))
        EmitTaskSetObjectProperty(missingTask, "TargetReferenceAssemblyPath", "\u0000invalid")
        ignored = EmitTaskInvokePrivate(missingTask, "SynchronizeReferenceAssembly", 0, arguments)
        _ = ignored
    } finally {
        Directory.Delete(scratch, true)
    }
}

// The rescope is the writer's, and it still happens: `PersistedAssemblyBuilder` scopes its type
// references to the implementation core library, and a surface scoped there compiles against
// nothing.
test "the reference-assembly writer rewrites a real corelib TypeRef to the defining reference identity" {
    scratch := EmitTaskScratch("scope-rewrite")
    try {
        referencePack := EmitTaskReferencePackDirectory()
        ownerPath := Path.Combine(scratch, "ReferenceOwner.dll")
        ownerToken := EmitTaskByteArray([4, 3, 2, 1, 4, 3, 2, 1])
        EmitTaskCloneAssembly(
            Path.Combine(referencePack, "System.Runtime.dll"),
            ownerPath,
            "ReferenceOwner",
            new Version(6, 5, 4, 3),
            "fr-FR",
            ownerToken
        )
        actualOwnerToken := EmitTaskAssemblyIdentityProperty(ownerPath, "PublicKeyToken")
        implementation := Path.Combine(scratch, "Implementation.dll")
        referenceOutput := Path.Combine(Path.Combine(scratch, "refint"), "Implementation.dll")
        File.Copy(typeof(SdkBoundaryRun).get_Assembly().get_Location(), implementation)

        ownerPaths := new string[](1)
        ownerPaths[0] = ownerPath
        arguments := new object?[](4)
        EmitTaskPut(arguments, 0, implementation)
        EmitTaskPut(arguments, 1, referenceOutput)
        EmitTaskPut(arguments, 2, EmitTaskStringList(ownerPaths))
        EmitTaskPut(arguments, 3, false)
        written := EmitTaskInvokeWriter("TryWrite", 4, arguments)
        assert Convert.ToBoolean(written)
        assert File.Exists(referenceOutput)
        assert !EmitTaskBytesEqual(File.ReadAllBytes(implementation), File.ReadAllBytes(referenceOutput))
        assert File.ReadAllBytes(referenceOutput).Length < File.ReadAllBytes(implementation).Length

        EmitTaskAssertRewriteOutput(referenceOutput, actualOwnerToken)

        // The same input written twice is the same file: the module version id and the timestamp
        // are derived from the content, not from the clock.
        secondOutput := Path.Combine(Path.Combine(scratch, "refint2"), "Implementation.dll")
        repeatArguments := new object?[](4)
        EmitTaskPut(repeatArguments, 0, implementation)
        EmitTaskPut(repeatArguments, 1, secondOutput)
        EmitTaskPut(repeatArguments, 2, EmitTaskStringList(ownerPaths))
        EmitTaskPut(repeatArguments, 3, false)
        repeated := EmitTaskInvokeWriter("TryWrite", 4, repeatArguments)
        assert Convert.ToBoolean(repeated)
        assert EmitTaskBytesEqual(File.ReadAllBytes(referenceOutput), File.ReadAllBytes(secondOutput))
    } finally {
        Directory.Delete(scratch, true)
    }
}
