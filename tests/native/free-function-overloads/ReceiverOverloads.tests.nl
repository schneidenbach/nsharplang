namespace NSharpLang.FreeFunctionOverloads

import System.Collections.Generic

test "the written argument selects among receiver-style overloads in either declaration order" {
    assert ArgumentSelected() == "str,int,str,int,zero,one:4"
}

test "the receiver's own type selects among receiver-style overloads" {
    assert ReceiverSelected() == "str,int,str,str,obj,obj,str,int,long"
}

test "a derived receiver selects the derived overload and an upcast one the base" {
    assert HierarchySelected() == "derived,base,base,derived,base,base"
}

test "an instance method and receiver-style overloads share one call name" {
    assert InstanceAndReceiverSelected() == "inst,ext3,ext-x,ext4"
}

test "a written receiver type beats a generic receiver-style overload" {
    assert GenericSelected() == "genx,stry,gen7,str,gen"
}

test "two generic receiver-style overloads closing to one type are separated by what each wrote" {
    assert GenericPairSelected() == "arr,any,arr,any,list,any,list,enum,any,list-arg,enum-arg"
    assert ArrayOrAnyResult() == "arr"
    assert DepthSelected() == "two,one,two,one"
    assert ReturnTypesAgree() == 5 + 4 + 12 + 3
}

test "a bare generic, object and a constrained generic select as C# does" {
    assert ObjectAndConstraintSelected() == "gen,obj,cmp,obj,cmp,disp,cmp"
}

test "receiver-style overloads bind from a member body, an iterator and a lambda" {
    assert new ReceiverCaller().Run() == "strint"

    collected := new List<string>()
    for item in ReceiverCollect() {
        collected.Add(item)
    }
    assert collected.Count == 2
    assert collected[0] == "str"
    assert collected[1] == "int"

    assert LambdaSelected() == "str,one:9"
}

test "a lambda or method-group argument selects among receiver-style overloads in either declaration order" {
    assert LambdaArgumentSelected() == "7,3,7,3"
    assert LambdaReceiverSelected() == "6,ab,6,ab,ac,ac,ab"
    assert LambdaMethodGroupSelected() == "a!,6,a!,6"
    assert LambdaSpecificitySelected() == "str2,obj3,str:a!,gen:6"
}

test "a type-parameter receiver calls the object overload for every instantiation" {
    assert TypeParameterReceiverSelected() == "obj,obj,once,obj,gen,gen,5?,obj"
}

test "a null literal prefers the more specific receiver-style overload in either declaration order" {
    assert NullArgumentSelected() == "20,object,array"
    assert NullWithLambdaSelected() == 21
}
