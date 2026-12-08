namespace NSharpLang.Compiler

import System
import System.Collections.Generic
import NSharpLang.Compiler.Ast


// The analyzer's LEXICAL SCOPE STACK: the open scopes of the file being analyzed, innermost last, and
// every question the semantic phase answers by walking them.
//
// `Scope` itself was already N#. What lived in the shell was the STACK — a `Stack<Scope>` field and
// the 51 sites that pushed, popped, peeked and walked it — so this owner is the container plus its
// WALK SEMANTICS, not the element type.
//
// THE LIFO DISCIPLINE IS SEMANTIC, NOT BOOKKEEPING. Three rules are load-bearing and are the reason
// the whole stack has to move as one piece:
//
//   1. EVERY name walk runs INNERMOST FIRST and the first scope that has the name answers. A scope
//      that has the name under a different meaning still ends the walk — `IsCurrentTypeMemberReference`
//      and `IsErrorTupleResultAvailable` both answer from the scope they STOPPED at, so "keep looking"
//      versus "stop here" is a decision, not an optimisation.
//   2. TWO walks deliberately SKIP the innermost scope (`FindEnclosingNullableSymbol`,
//      `ShadowsEnclosingValueBinding`), because their question is about an ENCLOSING binding. In the
//      shell that read as `Skip(1)` and as a `ReferenceEquals`-against-`Peek()` guard respectively;
//      both are the same thing, because `Peek()` is by definition the first element a top-to-bottom
//      walk visits.
//   3. THE SCOPE STACK AND THE SEMANTIC-SCOPE-ID STACK MOVE IN LOCKSTEP. Pushing a scope opens a
//      semantic scope whose parent is the id currently on top; popping closes it. The id stack is
//      popped only when it is non-empty while the scope stack is popped unconditionally, so the two
//      can legally be at different depths — that asymmetry is reproduced exactly.
//
// The stack is SILENT. It reports no diagnostic and records nothing into the semantic model, and 23
// of the 35 shell members that touched it were silent too. The four that were not are here anyway,
// because what they record is reachable WITHOUT a callback: `BindingMap` and `SemanticModel` are
// themselves N#, so a walk that records a binding, or a push that opens a semantic scope, is handed
// the map or the model as an ARGUMENT and stays whole. Both are replaced per `Analyze` call, which is
// why they are arguments rather than fields.
//
// Declaration POLICY — `DeclareSymbol`, `DeclareType`, `CheckShadowedDeclaration`'s diagnostic, the
// file-import walk — stays in the shell for now: it reports. What moved out of it is the DECISION
// (`ShadowsEnclosingValueBinding`) and the scope ACCESS (`Peek`, `GlobalScope`).
//
// `Peek` and `Pop` on an empty stack, and `GlobalScope` on an empty stack, throw exactly what
// `Stack<Scope>.Peek()`, `Stack<Scope>.Pop()` and `Enumerable.Last()` threw. No production path
// reaches them, but a silent change from one exception to another is still a behaviour change.
class AnalyzerScopeStack {
    scopes: List<Scope>
    semanticScopeIds: List<int>

    // THE TYPE-PARAMETER NAMES EACH OPEN SCOPE DECLARED. A type parameter goes into the scope's
    // ordinary type table as a `SimpleTypeInfo` of its own name, which is indistinguishable from a
    // built-in spelling once it is in there — so the shadowing question ("is `T` already a type
    // PARAMETER of something I am inside?") is asked of this list instead of guessing from the
    // TypeInfo shape.
    typeParameterNames: List<HashSet<string>>

    // THE ANALYSIS CURSOR: the line of the last declaration or statement the walk reached. It exists
    // for exactly one reason — a closing scope's recorded END position is that line — so it belongs
    // with the stack that closes scopes rather than with the shell that walks. It is written from two
    // places, the declaration loop and the statement dispatch, and read from one, `Pop`.
    currentLine: int

    // The number of open scopes, exactly as `Stack<Scope>.Count`.
    Count: int => scopes.Count

    constructor() {
        scopes = new List<Scope>()
        semanticScopeIds = new List<int>()
        typeParameterNames = new List<HashSet<string>>()
        currentLine = 0
    }

    // ---- the stack itself ---------------------------------------------------------------------

    // Resets BOTH stacks AND the cursor: an analysis run starts with no lexical scope, no semantic
    // scope and no line reached.
    func Clear() {
        scopes.Clear()
        semanticScopeIds.Clear()
        typeParameterNames.Clear()
        currentLine = 0
    }

    // The walk reached this line. Every declaration and every statement announces itself, so a scope
    // that closes here ends where the last thing inside it was written.
    func NoteLine(line: int) {
        currentLine = line
    }

    // The innermost open scope.
    func Peek(): Scope {
        if scopes.Count == 0 {
            throw new InvalidOperationException("AnalyzerScopeStack.Peek requires at least one open scope, and the stack is empty.")
        }

        return scopes[scopes.Count - 1]
    }

    // The outermost open scope — the global scope, at the bottom of the stack.
    func GlobalScope(): Scope {
        if scopes.Count == 0 {
            throw new InvalidOperationException("AnalyzerScopeStack.GlobalScope requires the global scope to be open, and the stack is empty.")
        }

        return scopes[0]
    }

    // Opens a lexical scope AND its semantic scope, parented to whatever semantic scope is currently
    // innermost (-1 when there is none).
    func Push(model: SemanticModel, scope: Scope, startLine: int, startColumn: int) {
        scopes.Add(scope)
        typeParameterNames.Add(new HashSet<string>(StringComparer.Ordinal))

        parentId := -1
        if semanticScopeIds.Count > 0 {
            parentId = semanticScopeIds[semanticScopeIds.Count - 1]
        }

        semanticScopeIds.Add(model.OpenScope(parentId, startLine, startColumn))
    }

    // Closes the innermost lexical scope, and the innermost semantic scope if there is one. The
    // semantic scope ends at the CURSOR — the last line the walk reached — and its end column is the
    // maximum int: a closing scope runs to the end of its line.
    func Pop(model: SemanticModel) {
        if scopes.Count == 0 {
            throw new InvalidOperationException("AnalyzerScopeStack.Pop requires an open scope to close, and the stack is empty.")
        }

        scopes.RemoveAt(scopes.Count - 1)
        if typeParameterNames.Count > 0 {
            typeParameterNames.RemoveAt(typeParameterNames.Count - 1)
        }

        if semanticScopeIds.Count > 0 {
            scopeId := semanticScopeIds[semanticScopeIds.Count - 1]
            semanticScopeIds.RemoveAt(semanticScopeIds.Count - 1)
            model.CloseScope(scopeId, currentLine, 2147483647)
        }
    }

    // A VARIABLE'S POSITION-AWARE RECORD. It goes against the innermost SEMANTIC scope when there is
    // one and against the model's flat table when there is not, and the choice is this stack's to
    // make: the id stack is what knows whether a semantic scope is open, and it is legally at a
    // different depth from the lexical stack. Every declaration in the language that binds a name to
    // a value — a parameter, a local, a loop variable, a pattern binding, a `value` in an accessor —
    // reaches the semantic model through this one door, so the two shapes cannot drift apart.
    func RecordVariable(model: SemanticModel, name: string, typeInfo: TypeInfo) {
        if HasSemanticScope() {
            model.RecordScopedVariable(CurrentSemanticScopeId(), name, typeInfo)
            return
        }

        model.RecordVariable(name, typeInfo)
    }

    // A FUNCTION'S POSITION-AWARE RECORD, and the same decision over the other table. It is here
    // rather than left behind because the two are one rule about one id stack: a shell that kept
    // half of it could drift into recording a local function against a scope its locals do not
    // share.
    func RecordFunction(model: SemanticModel, name: string, typeInfo: TypeInfo) {
        if HasSemanticScope() {
            model.RecordScopedFunction(CurrentSemanticScopeId(), name, typeInfo)
            return
        }

        model.RecordFunction(name, typeInfo)
    }

    func HasSemanticScope(): bool {
        return semanticScopeIds.Count > 0
    }

    func CurrentSemanticScopeId(): int {
        if semanticScopeIds.Count == 0 {
            return -1
        }

        return semanticScopeIds[semanticScopeIds.Count - 1]
    }

    // ---- name walks --------------------------------------------------------------------------

    // The innermost scope that binds `name` as a NON-GENERIC type answers, falling back to a
    // same-name generic declaration when no arity-0 one exists anywhere. See `LookupTypeWithArity`.
    func LookupType(name: string): TypeInfo? {
        return LookupTypeWithArity(name, 0)
    }

    // The innermost scope that binds EXACTLY this identity key answers, with no same-name fallback.
    // The arity-qualified probe uses it, because "is there a type of this name with THIS many type
    // parameters?" is a different question from "what does this name mean here?".
    func LookupTypeExact(key: string): TypeInfo? {
        index := scopes.Count - 1
        while index >= 0 {
            candidate := new TypeInfo()
            if scopes[index].Types.TryGetValue(key, out candidate) {
                return candidate
            }

            index = index - 1
        }

        return null
    }

    // THE ARITY-AWARE TYPE LOOKUP — the entry point every type-reference resolution goes through.
    //
    // `Subscription` asks for arity 0 and `Subscription<int>` for arity 1, and the innermost scope
    // binding THAT identity answers. Two same-name declarations of different arity are two answers,
    // which is the whole point.
    //
    // WHEN NO DECLARATION HAS THE ASKED-FOR ARITY the walk falls back to any arity of the same bare
    // name, innermost first. That is Roslyn's rule too (CS0305 names the generic type it found rather
    // than claiming the name does not exist): binding to the best candidate is what lets the caller
    // report "takes 1 type argument, but 2 were provided" instead of "type not found".
    func LookupTypeWithArity(name: string, arity: int): TypeInfo? {
        key := TypeArityNames.Key(name, arity)
        index := scopes.Count - 1
        while index >= 0 {
            scope := scopes[index]
            candidate := new TypeInfo()
            if scope.Types.TryGetValue(key, out candidate) {
                return candidate
            }

            index = index - 1
        }

        displayName := TypeArityNames.Display(name)
        fallbackIndex := scopes.Count - 1
        while fallbackIndex >= 0 {
            scope := scopes[fallbackIndex]
            arities := scope.AritiesFor(displayName)
            if arities.Count > 0 {
                fallback := new TypeInfo()
                if scope.Types.TryGetValue(TypeArityNames.Key(displayName, arities[0]), out fallback) {
                    return fallback
                }
            }

            fallbackIndex = fallbackIndex - 1
        }

        return null
    }

    // Every arity the innermost scope that declares this bare name declares it at, in declaration
    // order. Empty when no scope binds the name as a type. The arity-mismatch diagnostic reads it so
    // the message can name the spellings that DO exist.
    func TypeAritiesInScope(name: string): List<int> {
        displayName := TypeArityNames.Display(name)
        index := scopes.Count - 1
        while index >= 0 {
            arities := scopes[index].AritiesFor(displayName)
            if arities.Count > 0 {
                return arities
            }

            index = index - 1
        }

        return new List<int>()
    }

    // The innermost scope that binds `name` as a SYMBOL answers.
    func LookupSymbol(name: string): TypeInfo? {
        index := scopes.Count - 1
        while index >= 0 {
            scope := scopes[index]
            candidate := new TypeInfo()
            if scope.Symbols.TryGetValue(name, out candidate) {
                return candidate
            }

            index = index - 1
        }

        return null
    }

    // A `using` RESOURCE IS READ-ONLY FOR AS LONG AS IT IS VISIBLE. The mark goes into the innermost
    // open scope, which is the statement's own scope for the block form and the enclosing block for a
    // using DECLARATION — the two regions the two forms actually guard.
    func MarkSymbolReadOnly(name: string) {
        Peek().MarkReadOnly(name)
    }

    // Innermost first, and the first scope that BINDS the name answers — a name rebound in an inner
    // scope is a different binding and is not read-only because an outer one was.
    func IsReadOnlySymbol(name: string): bool {
        index := scopes.Count - 1
        while index >= 0 {
            scope := scopes[index]
            candidate := new TypeInfo()
            if scope.Symbols.TryGetValue(name, out candidate) {
                return scope.IsReadOnly(name)
            }

            index = index - 1
        }

        return false
    }

    // The innermost scope ONLY — no walk. Used where a declaration asks "is this name already mine?"
    // rather than "is it visible?".
    func CurrentScopeSymbol(name: string): TypeInfo? {
        current := Peek()
        candidate := new TypeInfo()
        if current.Symbols.TryGetValue(name, out candidate) {
            return candidate
        }

        return null
    }

    // Records a binding from a type-reference position to the declaration of the innermost scope that
    // binds the name. The first scope holding the name ends the walk whether or not it knows where the
    // declaration is, so an unlocated binding is silence rather than a fall-through to an outer scope.
    func RecordTypeBinding(bindings: BindingMap, filePath: string?, name: string, line: int, column: int) {
        RecordTypeBindingWithArity(bindings, filePath, name, 0, line, column)
    }

    // The arity-aware form: go-to-definition on `Subscription<int>` reaches the generic declaration
    // and on `Subscription` the non-generic one. The written name decides the underlined span, so the
    // key is used to FIND the declaration and the display name to size the binding.
    func RecordTypeBindingWithArity(bindings: BindingMap, filePath: string?, name: string, arity: int, line: int, column: int) {
        key := TypeArityNames.Key(name, arity)
        displayName := TypeArityNames.Display(name)
        index := scopes.Count - 1
        while index >= 0 {
            scope := scopes[index]
            if scope.Types.ContainsKey(key) {
                RecordDeclarationBinding(bindings, filePath, scope, key, displayName, line, column)
                return
            }

            arities := scope.AritiesFor(displayName)
            if arities.Count > 0 {
                RecordDeclarationBinding(bindings, filePath, scope, TypeArityNames.Key(displayName, arities[0]), displayName, line, column)
                return
            }

            index = index - 1
        }
    }

    // Symbols first, then types: an identifier in scope means the VALUE, and only then the type of
    // that name. Both walks record the declaration binding they land on.
    func ResolveBindingTarget(bindings: BindingMap, filePath: string?, name: string, line: int, column: int): TypeInfo? {
        return ResolveBindingTarget(bindings, filePath, name, line, column, 0)
    }

    // `symbolFloor` IS THE LOWEST SCOPE WHOSE SYMBOLS MAY ANSWER. The identifier rule raises it to the
    // type scope when the enclosing type has a member of this name, after it reports NL209 if a
    // visible free-function group has that name too. The member remains the provisional binding so
    // follow-on analysis can continue without treating the free function as the winner. The type walk
    // is not floored: which declarations a type NAME means is a separate rule.
    func ResolveBindingTarget(bindings: BindingMap, filePath: string?, name: string, line: int, column: int, symbolFloor: int): TypeInfo? {
        symbolScopeIndex := -1
        namesType := false
        return ResolveBindingTarget(bindings, filePath, name, line, column, symbolFloor, out symbolScopeIndex, out namesType)
    }

    func ResolveBindingTarget(bindings: BindingMap, filePath: string?, name: string, line: int, column: int, out namesType: bool): TypeInfo? {
        symbolScopeIndex := -1
        return ResolveBindingTarget(bindings, filePath, name, line, column, 0, out symbolScopeIndex, out namesType)
    }

    // `symbolScopeIndex` SAYS WHICH SCOPE A SYMBOL ANSWERED FROM, or -1 when a TYPE answered or
    // nothing did. The identifier rule reads it against `TypeScopeIndex()`: a symbol of the type
    // scope itself is one of the type's own members, and a symbol above it is a local or a parameter.
    func ResolveBindingTarget(bindings: BindingMap, filePath: string?, name: string, line: int, column: int, symbolFloor: int, out symbolScopeIndex: int): TypeInfo? {
        namesType := false
        return ResolveBindingTarget(bindings, filePath, name, line, column, symbolFloor, out symbolScopeIndex, out namesType)
    }

    func ResolveBindingTarget(bindings: BindingMap, filePath: string?, name: string, line: int, column: int, symbolFloor: int, out symbolScopeIndex: int, out namesType: bool): TypeInfo? {
        namesType = false
        symbolIndex := scopes.Count - 1
        while symbolIndex >= symbolFloor {
            symbolScope := scopes[symbolIndex]
            symbolCandidate := new TypeInfo()
            if symbolScope.Symbols.TryGetValue(name, out symbolCandidate) {
                RecordDeclarationBinding(bindings, filePath, symbolScope, name, name, line, column)
                symbolScopeIndex = symbolIndex
                return symbolCandidate
            }

            symbolIndex = symbolIndex - 1
        }

        symbolScopeIndex = -1

        // A BARE identifier names no type arguments, so the arity-0 identity is what it asks for, and
        // the same-name fallback applies when the only declaration of that name is generic.
        typeIndex := scopes.Count - 1
        while typeIndex >= 0 {
            typeScope := scopes[typeIndex]
            typeCandidate := new TypeInfo()
            if typeScope.Types.TryGetValue(name, out typeCandidate) {
                RecordDeclarationBinding(bindings, filePath, typeScope, name, name, line, column)
                namesType = true
                return typeCandidate
            }

            arities := typeScope.AritiesFor(name)
            if arities.Count > 0 {
                fallbackKey := TypeArityNames.Key(name, arities[0])
                fallbackCandidate := new TypeInfo()
                if typeScope.Types.TryGetValue(fallbackKey, out fallbackCandidate) {
                    RecordDeclarationBinding(bindings, filePath, typeScope, fallbackKey, name, line, column)
                    namesType = true
                    return fallbackCandidate
                }
            }

            typeIndex = typeIndex - 1
        }

        return null
    }

    // `key` finds the declaration; `writtenName` sizes the underlined span, because what the reader
    // typed is what the editor highlights.
    func RecordDeclarationBinding(bindings: BindingMap, filePath: string?, scope: Scope, key: string, writtenName: string, line: int, column: int) {
        declaration := scope.GetDeclarationLocation(key)
        if declaration != null {
            bindings.RecordBinding(filePath, line, column, writtenName.Length, declaration)
        }
    }

    // THE INNERMOST TYPE SCOPE'S POSITION ON THE STACK, or -1 outside every type. Every scope above it
    // is a member body's own; every scope below it is outside the type.
    func TypeScopeIndex(): int {
        index := scopes.Count - 1
        while index >= 0 {
            if scopes[index].Symbols.ContainsKey("this") {
                return index
            }

            index = index - 1
        }

        return -1
    }

    // Whether a scope BELOW `index` — outside the type scope at that position — declares `name` as a
    // symbol.
    func DeclaresSymbolBelow(name: string, index: int): bool {
        candidate := index - 1
        while candidate >= 0 {
            if scopes[candidate].Symbols.ContainsKey(name) {
                return true
            }

            candidate = candidate - 1
        }

        return false
    }

    // The innermost scope that binds `this` carries the type whose members are in scope.
    func CurrentTypeScope(): TypeInfo? {
        index := scopes.Count - 1
        while index >= 0 {
            scope := scopes[index]
            candidate := new TypeInfo()
            if scope.Symbols.TryGetValue("this", out candidate) {
                return candidate
            }

            index = index - 1
        }

        return null
    }

    // What a bare `this` IS WORTH. The type scope answers when there is one; outside every type scope
    // — a `this` written in a free function, or in a file that declares no type at all — there is no
    // type for it to be, and the answer is the estate's universal no-information type rather than a
    // null. This is the walk's own decision and not the caller's: the expression dispatch asks the
    // question and takes the answer, so the two forms of "no type scope" cannot be worded apart there.
    func CurrentTypeScopeOrUnknown(): TypeInfo {
        current := CurrentTypeScope()
        if current != null {
            return current
        }

        return BuiltInTypes.Unknown
    }

    // Whether a bare name reads as a member of the current type rather than as a local. The walk stops
    // at the first scope that binds the name — answering from THAT scope's kind — and also at the first
    // type-level scope, because a name not found among the locals of an instance context is a member
    // reference by elimination.
    func IsCurrentTypeMemberReference(name: string): bool {
        index := scopes.Count - 1
        while index >= 0 {
            scope := scopes[index]
            if scope.Symbols.ContainsKey(name) {
                return !IsLocalScopeKind(scope.Kind)
            }

            if !IsLocalScopeKind(scope.Kind) {
                return CurrentTypeScope() != null
            }

            index = index - 1
        }

        return CurrentTypeScope() != null
    }

    // ---- declaration writes into the innermost scope ------------------------------------------

    // A generic type parameter is visible BOTH as a type and as an identifier, and it must be the SAME
    // instance in both namespaces.
    func DeclareTypeParameter(name: string) {
        current := Peek()
        typeParameter := new SimpleTypeInfo(name)
        current.DeclareType(name, typeParameter)
        current.Symbols[name] = typeParameter
        if typeParameterNames.Count > 0 {
            typeParameterNames[typeParameterNames.Count - 1].Add(name)
        }
    }

    // THE CONSTRAINT TYPES A `where` CLAUSE GAVE A TYPE PARAMETER, recorded on the scope that
    // declared it. They are written after the parameter itself, because a constraint may name another
    // of the same declaration's parameters.
    func DeclareTypeParameterConstraints(name: string, constraintTypes: List<TypeInfo>) {
        Peek().TypeParameterConstraints[name] = constraintTypes
    }

    // THE `struct` CONSTRAINT, WHICH NAMES NO TYPE AND SO HAS ITS OWN RECORD. It is the fact that
    // makes this parameter's `T?` a real `Nullable<T>`, so every reader that has to tell the two
    // readings of `T?` apart inside the declaration asks it here.
    func DeclareStructConstrainedTypeParameter(name: string) {
        Peek().StructConstrainedTypeParameters.Add(name)
    }

    // THE `new()` (OR `struct`) CONSTRAINT, the guarantee `new T()` needs. Every `where` clause that
    // gives a type parameter a parameterless constructor records it here, on the scope that declared
    // the parameter, for the generic type's members and a generic function's body alike.
    func RecordConstructibleTypeParameters(constraints: List<GenericConstraint>?) {
        if constraints == null {
            return
        }

        constructibleFlags := Convert.ToInt32(SpecialConstraintKind.New) | Convert.ToInt32(SpecialConstraintKind.Struct)
        for constraint in constraints {
            if (Convert.ToInt32(constraint.SpecialConstraints) & constructibleFlags) != 0 {
                Peek().ConstructibleTypeParameters.Add(constraint.TypeParameter)
            }
        }
    }

    // Whether a type parameter visible here may be constructed with `new T()`. The INNERMOST
    // declaration of the name decides, since an inner declaration of the same name hides the outer one.
    func IsConstructibleTypeParameter(name: string): bool {
        index := scopes.Count - 1
        while index >= 0 {
            if scopes[index].ConstructibleTypeParameters.Contains(name) {
                return true
            }

            index = index - 1
        }

        return false
    }

    // Whether a bare name visible here is a type parameter its declaration constrained to `struct`.
    // Any other name — an unconstrained parameter, or an ordinary type that merely shares a spelling
    // with one — answers false.
    func IsStructConstrainedTypeParameter(name: string): bool {
        index := scopes.Count - 1
        while index >= 0 {
            if scopes[index].StructConstrainedTypeParameters.Contains(name) {
                return true
            }

            index = index - 1
        }

        return false
    }

    // The constraints of a type parameter visible here, innermost scope first. A name with no
    // recorded constraints — an unconstrained parameter, or an ordinary type that merely shares a
    // spelling with one — answers false.
    func TryGetTypeParameterConstraints(name: string, out constraintTypes: List<TypeInfo>?): bool {
        constraintTypes = null
        index := scopes.Count - 1
        while index >= 0 {
            recorded: List<TypeInfo>? = null
            if scopes[index].TypeParameterConstraints.TryGetValue(name, out recorded) && recorded != null {
                constraintTypes = recorded
                return true
            }

            index = index - 1
        }

        return false
    }

    // A TYPE PARAMETER'S MEMBER SURFACE IS THE ONE ITS CONSTRAINT DECLARES, and this is the one place
    // that substitution is made. `T` itself has no members and no reflectable interface list, so
    // `func Widest<T>(items: T): int where T: IEnumerable<string>` writing `items.Max(i => i.Length)`
    // could not type the lambda's parameter: the callee was never resolved to a signature, and NL203
    // was reported about a lambda whose delegate type nothing named. Its `where` clause is exactly
    // what C# matches the member against.
    //
    // ONE constraint answers. Two is a member-lookup question this owner does not resolve — C# merges
    // the surfaces of every constraint and reports an ambiguity when two declare the name — and
    // answering with one of them would silently pick. The emitter's own constrained-receiver walk
    // draws the line in the same place, so the two halves of such a call agree about which calls
    // exist. Anything that is not a bare name, and any name with no recorded clause, is returned
    // unchanged.
    func ConstrainedReceiverType(receiverType: TypeInfo): TypeInfo {
        simple := receiverType as SimpleTypeInfo
        if simple == null {
            return receiverType
        }

        constraintTypes: List<TypeInfo>? = null
        if !TryGetTypeParameterConstraints(simple.Name, out constraintTypes) || constraintTypes == null || constraintTypes.Count != 1 {
            return receiverType
        }

        return constraintTypes[0]
    }

    // WHETHER A NAME VISIBLE HERE IS A TYPE PARAMETER AT ALL, innermost scope included.
    //
    // `DeclareTypeParameter` records every one of them — a function's, and the enclosing declaration's
    // whatever kind that declaration is — so this one question answers for a generic `class`, `struct`,
    // `record`, `interface` and `union` alike. Asking the ambient `CurrentClass` slot instead would
    // answer only for a class: its slot is typed `ClassDeclaration` and the other four could never be
    // put in it.
    func IsTypeParameterInScope(name: string): bool {
        index := typeParameterNames.Count - 1
        while index >= 0 {
            if typeParameterNames[index].Contains(name) {
                return true
            }

            index = index - 1
        }

        return false
    }

    // Whether a scope OUTSIDE the innermost one already declared a type parameter of this name — the
    // question a nested declaration's own type-parameter list has to ask before it shadows one.
    func HasEnclosingTypeParameter(name: string): bool {
        index := typeParameterNames.Count - 2
        while index >= 0 {
            if typeParameterNames[index].Contains(name) {
                return true
            }

            index = index - 1
        }

        return false
    }

    // A nested type of the enclosing declaration. First declaration wins: an explicit declaration of
    // the same simple name in this scope is not overwritten.
    func DeclareNestedTypeIfAbsent(name: string, nestedType: TypeInfo) {
        current := Peek()
        key := TypeArityNames.Key(name, AnalyzerTypeReferenceFacts.GenericHeadArity(nestedType))
        if !current.Types.ContainsKey(key) {
            current.DeclareType(key, nestedType)
        }
    }

    // ---- flow-sensitive null facts ------------------------------------------------------------

    // #468: fixed on the tip (re-tested at cfa0e36a0, triage C-nullable-enum-return); this spelling waits
    // only on the pinned seed and can be collapsed to `func Find(): NullState?` at the next reseed.
    //
    // Whether ANY open scope has recorded a null fact for a path. This is asked separately from the
    // fact itself because a path with no fact is NOT the same as a path recorded as
    // `NullState.Unknown`: the caller falls back to the DECLARED nullability in the first case and
    // must not in the second. A nullable enum return would say both in one call, but `NullState?` is
    // off the columnar surface, so presence and value are two walks.
    func HasNullState(path: string): bool {
        index := scopes.Count - 1
        while index >= 0 {
            scope := scopes[index]
            if scope.NullStates.ContainsKey(path) {
                return true
            }

            index = index - 1
        }

        return false
    }

    // The innermost recorded null fact for a path. `NullState.Unknown` when no scope has one — ask
    // `HasNullState` to tell that apart from a recorded unknown.
    func NullStateOrUnknown(path: string): NullState {
        index := scopes.Count - 1
        while index >= 0 {
            scope := scopes[index]
            found := NullState.Unknown
            if scope.NullStates.TryGetValue(path, out found) {
                return found
            }

            index = index - 1
        }

        return NullState.Unknown
    }

    // THE EFFECTIVE FLOW AT THIS INSTANT, with the innermost fact winning. A short-circuit right
    // operand runs on only one path, so its scope must remember this pre-operator state before an
    // assignment invalidates facts from every open scope. The driver meets it with the right side's
    // exit state when that temporary scope closes.
    func CaptureNullStates(): Dictionary<string, NullState> {
        snapshot := new Dictionary<string, NullState>(StringComparer.Ordinal)
        index := scopes.Count - 1
        while index >= 0 {
            for entry in scopes[index].NullStates {
                if !snapshot.ContainsKey(entry.Key) {
                    snapshot[entry.Key] = entry.Value
                }
            }

            index = index - 1
        }

        return snapshot
    }

    // WHETHER A NAME IS BOUND BY A SCOPE OTHER THAN THE INNERMOST ONE. The conditional join asks it
    // of a branch scope's own symbol table: a name that scope binds and nothing outside it binds is a
    // BRANCH-LOCAL and dies at the closing brace, while a name it binds that an enclosing scope also
    // binds is an outer binding the branch merely NARROWED, and a fact about that one outlives the
    // branch.
    func IsNameBoundOutsideTop(name: string): bool {
        index := scopes.Count - 2
        while index >= 0 {
            if scopes[index].Symbols.ContainsKey(name) {
                return true
            }

            index = index - 1
        }

        return false
    }

    func SetNullStateInCurrentScope(path: string, state: NullState) {
        if scopes.Count == 0 || string.IsNullOrWhiteSpace(path) {
            return
        }

        current := Peek()
        current.NullStates[path] = state
    }

    // An assignment invalidates the null facts for the assigned path AND for every member path under
    // it, in EVERY open scope — an outer scope's stale fact about `x.y` would otherwise outlive the
    // write to `x`.
    func InvalidateNullFactsForAssignment(path: string) {
        memberPrefix := path + "."
        index := scopes.Count - 1
        while index >= 0 {
            scope := scopes[index]
            scope.NullStateWrites.Add(path)
            removals := new List<string>()
            for entry in scope.NullStates {
                key := entry.Key
                if key == path || key.StartsWith(memberPrefix, StringComparison.Ordinal) {
                    removals.Add(key)
                }
            }

            for removal in removals {
                scope.NullStateWrites.Add(removal)
                scope.NullStates.Remove(removal)
            }

            index = index - 1
        }
    }

    // THE NULLABLE TYPE AN IDENTIFIER WAS DECLARED WITH, when the flow is reading it as something
    // narrower. A scope that binds the name to something NOT nullable does not stop the walk — that is
    // the narrowed binding, and what is wanted is what was narrowed.
    //
    // THE WALK STARTS AT THE INNERMOST SCOPE, and it used to start one out. That skip assumed the
    // narrowing always lives in a scope of its own, which is true of `if x != null { … }` and NOT true
    // of the guard clause `if x == null { return }`: a guard's facts are installed into the ENCLOSING
    // scope, the one that also declares the local, and there is no inner scope to skip. Starting at
    // the top costs nothing in the scoped case — that scope binds the name to the narrowed, non-nullable
    // type, which this walk steps over — and it is the whole answer in the guard case.
    func FindEnclosingNullableSymbol(name: string): NullableTypeInfo? {
        index := scopes.Count - 1
        while index >= 0 {
            scope := scopes[index]
            candidate := new TypeInfo()
            if scope.Symbols.TryGetValue(name, out candidate) {
                nullable := candidate as NullableTypeInfo
                if nullable != null {
                    return nullable
                }
            }

            index = index - 1
        }

        return null
    }

    // ---- error-tuple result guards ------------------------------------------------------------

    func RegisterErrorTupleResult(resultName: string, errorName: string, line: int, column: int) {
        if scopes.Count == 0 || string.IsNullOrWhiteSpace(resultName) || resultName == "_" {
            return
        }

        current := Peek()
        current.ErrorTupleResults[resultName] = new ErrorTupleResultGuard(resultName, errorName, line, column)
    }

    // Proving an error name null makes every result guarded by that error available. The walk collects
    // from the enclosing scopes but always marks availability in the INNERMOST scope, so the fact dies
    // with the branch that established it; it stops at the first scope that binds the error name,
    // because past that point the name means something else.
    func MarkErrorTupleResultsAvailableForError(errorName: string) {
        if scopes.Count == 0 || string.IsNullOrWhiteSpace(errorName) || errorName.Contains(".") {
            return
        }

        current := Peek()
        index := scopes.Count - 1
        while index >= 0 {
            scope := scopes[index]
            for entry in scope.ErrorTupleResults {
                guard := entry.Value
                if guard.ErrorName == errorName {
                    current.AvailableErrorTupleResults.Add(guard.ResultName)
                }
            }

            if scope.Symbols.ContainsKey(errorName) {
                break
            }

            index = index - 1
        }
    }

    // Assigning a guarded result over the top makes it available: the new value is not the guarded one.
    func MarkErrorTupleResultAvailableAfterAssignment(target: Expression) {
        if scopes.Count == 0 {
            return
        }

        identifier := target as IdentifierExpression
        if identifier == null {
            return
        }

        if FindErrorTupleResultGuard(identifier.Name) != null {
            current := Peek()
            current.AvailableErrorTupleResults.Add(identifier.Name)
        }
    }

    func FindErrorTupleResultGuard(resultName: string): ErrorTupleResultGuard? {
        index := scopes.Count - 1
        while index >= 0 {
            scope := scopes[index]
            candidate := new ErrorTupleResultGuard("", "", 0, 0)
            if scope.ErrorTupleResults.TryGetValue(resultName, out candidate) {
                return candidate
            }

            if scope.Symbols.ContainsKey(resultName) {
                break
            }

            index = index - 1
        }

        return null
    }

    // Availability is decided by whichever fact the walk meets FIRST: an availability mark says yes, a
    // guard with no mark says no, and a plain symbol binding of the same name says yes because the name
    // is no longer the guarded result. A name no scope knows about is available — it is not a guarded
    // result at all.
    func IsErrorTupleResultAvailable(resultName: string): bool {
        index := scopes.Count - 1
        while index >= 0 {
            scope := scopes[index]
            if scope.AvailableErrorTupleResults.Contains(resultName) {
                return true
            }

            if scope.ErrorTupleResults.ContainsKey(resultName) {
                return false
            }

            if scope.Symbols.ContainsKey(resultName) {
                return true
            }

            index = index - 1
        }

        return true
    }

    // ---- shadowing -----------------------------------------------------------------------------

    // Whether a local or parameter declaration in the innermost scope shadows a local or parameter of
    // an ENCLOSING function/block scope. The walk stops dead at the first type-level or global scope:
    // a member or a global of the same name is not shadowing. Underscore-prefixed names opt out.
    func ShadowsEnclosingValueBinding(name: string, declaredType: TypeInfo): bool {
        if scopes.Count == 0 {
            return false
        }

        if name == "_" || name.StartsWith("_", StringComparison.Ordinal) {
            return false
        }

        current := Peek()
        if !IsLocalScopeKind(current.Kind) {
            return false
        }

        if !AnalyzerBindingFacts.IsValueBinding(name, declaredType, current.BindsTypeName(name)) {
            return false
        }

        index := scopes.Count - 2
        while index >= 0 {
            scope := scopes[index]
            if !IsLocalScopeKind(scope.Kind) {
                return false
            }

            outerType := new TypeInfo()
            if scope.Symbols.TryGetValue(name, out outerType) {
                if AnalyzerBindingFacts.IsValueBinding(name, outerType, scope.BindsTypeName(name)) {
                    return true
                }
            }

            index = index - 1
        }

        return false
    }

    // Whether a BARE name is bound by a LOCAL or a PARAMETER rather than by a member of the enclosing
    // type. The walk runs innermost-outward and stops DEAD at the first scope that is not a function
    // or a block: a field, a property or a global of the same name is not a shadow, it is the very
    // thing a bare name means when no local claims it. A TYPE binding, a local function and a method
    // group of the same name are not value bindings and so are not shadows either.
    //
    // `value` IS DELIBERATELY NOT EXCLUDED HERE, and that is the one place this predicate parts
    // company with `AnalyzerBindingFacts.IsValueBinding`, which excludes it by NAME. A property
    // setter's implicit `value` IS a parameter, and a write to it inside the setter is a write to
    // the parameter — the very shadow this answers. `this` needs no exclusion: it is declared in the
    // TYPE scope, which ends the walk before it is ever read.
    //
    // THE READONLY-WRITE RULE IS WHAT ASKS. Its bare-name channel looks the name up in the enclosing
    // type's MEMBER LIST, which knows nothing about locals — so `size = 4` written after a local
    // `size` was declared accused the FIELD of a write the local received.
    func BindsToLocalOrParameter(name: string): bool {
        index := scopes.Count - 1
        while index >= 0 {
            scope := scopes[index]
            if !IsLocalScopeKind(scope.Kind) {
                return false
            }

            boundType := new TypeInfo()
            if scope.Symbols.TryGetValue(name, out boundType) && !scope.BindsTypeName(name) {
                if boundType as FunctionTypeInfo == null && boundType as NSharpMethodGroupInfo == null {
                    return true
                }
            }

            index = index - 1
        }

        return false
    }

    // ---- suggestion inputs ---------------------------------------------------------------------

    // Every type name in scope, innermost first. The order is the suggestion policy's tie-breaker, so
    // it is behaviour.
    func AllTypeNamesInScope(): List<string> {
        names := new List<string>()
        index := scopes.Count - 1
        while index >= 0 {
            scope := scopes[index]
            for entry in scope.Types {
                names.Add(TypeArityNames.Display(entry.Key))
            }

            index = index - 1
        }

        return names
    }

    func SuggestSimilarVariableNames(typo: string): List<string> {
        candidates := new List<string>()
        index := scopes.Count - 1
        while index >= 0 {
            scope := scopes[index]
            for entry in scope.Symbols {
                candidates.Add(entry.Key)
            }

            index = index - 1
        }

        suggester := new SmartSuggester(candidates)
        return suggester.SuggestSimilarNames(typo, 3)
    }

    // Callable names only, plus the compilation's extension methods, deduplicated keeping the FIRST
    // spelling. Extension methods are not scope state, so they arrive as an argument.
    func SuggestSimilarCallableNames(typo: string, extensionMethodNames: List<string>): List<string> {
        candidates := new List<string>()
        index := scopes.Count - 1
        while index >= 0 {
            scope := scopes[index]
            for entry in scope.Symbols {
                if AnalyzerCallableReferenceFacts.IsCallableReferenceType(entry.Value) {
                    candidates.Add(entry.Key)
                }
            }

            index = index - 1
        }

        for extensionMethodName in extensionMethodNames {
            candidates.Add(extensionMethodName)
        }

        distinct := new List<string>()
        seen := new HashSet<string>(StringComparer.Ordinal)
        for candidate in candidates {
            if seen.Add(candidate) {
                distinct.Add(candidate)
            }
        }

        suggester := new SmartSuggester(distinct)
        return suggester.SuggestSimilarNames(typo, 3)
    }

    static func IsLocalScopeKind(kind: ScopeKind): bool {
        return kind == ScopeKind.Function || kind == ScopeKind.Block
    }
}
