namespace NSharpLang.GenericTypeResolution.OtherArity

import System.Collections.Generic


test "a non-generic source Stack leaves Stack<int> to the imported BCL generic" {
    s := BclStack()
    assert s.Count == 2
    assert s.Peek() == 20
    assert (s.GetType().get_Namespace() ?? "") == "System.Collections.Generic"
    local := new Stack<string>()
    local.Push("x")
    assert local.Pop() == "x"
}

test "the non-generic source Stack is still the bare spelling" {
    t := new Stack()
    assert t.N == 3
}
