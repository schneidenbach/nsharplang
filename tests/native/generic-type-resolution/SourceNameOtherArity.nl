namespace NSharpLang.GenericTypeResolution.OtherArity

import System.Collections.Generic


// A NON-GENERIC SOURCE TYPE DOES NOT HIDE AN IMPORTED GENERIC OF THE SAME NAME. Lookup is by name
// AND arity: `Stack` names the class below, `Stack<int>` names `System.Collections.Generic.Stack`1`.
class Stack {
    N: int = 3
}

func BclStack(): Stack<int> {
    s := new Stack<int>()
    s.Push(10)
    s.Push(20)
    return s
}
