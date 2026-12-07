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
