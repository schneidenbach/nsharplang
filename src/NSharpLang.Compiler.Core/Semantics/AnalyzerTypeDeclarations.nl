namespace NSharpLang.Compiler

import System
import System.Collections.Generic
import System.Reflection
import NSharpLang.Compiler.Ast


// THE STEPS A TYPE DECLARATION CANNOT TAKE FOR ITSELF, AND EVERYTHING EACH STEP NEEDS.
//
// EIGHT FORMS, ONE WALK, because they are one family and not eight slices: every one of them is
// reached through the SAME arm of the declaration dispatch, every one of them decides the same first
// question (what this declaration's NAME says about its visibility), and six of them share the scope
// band, the declare/record pair and the member walk outright. Splitting them would have cost three
// request types, three state types and three driver loops to express one vocabulary three times.
//
// The kinds:
//   1  analyse an EXPRESSION. ANSWERS a type. Three sites ask: an enum member's initializer, a field
//      declaration's initializer when the field has NO written type (the inference arm), and the same
//      initializer when it DOES (the checked arm). The third differs from the second only in that the
//      TARGET-TYPING SLOT is open around it — and this walk opens that slot ITSELF, because it holds
//      the ambient context, so the driver's step is the same plain expression walk in all three cases.
//   2  open a SCOPE of the carried KIND at `Line` / `Column`. The kind is an operand rather than five
//      kinds because the operation is one operation: a class opens a CLASS scope, a struct a STRUCT
//      scope, a record a RECORD scope, an interface an INTERFACE scope and a union a BLOCK scope, and
//      nothing else about the step changes with it.
//   3  declare a NAME into the analyzer's scope stack under `CarriedType` at `Line` / `Column`, with
//      `RecordsBinding` deciding whether a binding declaration is recorded. Four sites ask: the
//      implicit `this` (with `RecordsBinding` FALSE, because `this` has no position to go to), each
//      primary-constructor parameter, each member FUNCTION in the class's forward-reference pass, and
//      a field's own name.
//   4  record a name in the semantic model the IDE reads, as a VARIABLE. Only the primary-constructor
//      parameters ask.
//   5  close the scope kind 2 opened.
//   6  run the PARAMETER-LIST rules over `Parameters`. This is the RELAY the function and accessor
//      walks already record as theirs: the `params` half is N#-owned, but the default-value half
//      re-enters the analyzer's target-typed expression walk whenever an SoA record types a defaulted
//      parameter. The three primary constructors are three of that composite's callers.
//   7  analyse one MEMBER DECLARATION, which RE-ENTERS the declaration dispatch this walk is itself
//      reached through. It is the arc's first re-entrant step and it is safe for a measured reason:
//      the operation ANSWERS NOTHING (the dispatch returns void, so no phase here folds anything in),
//      and every datum the walk holds lives on the STATE, which is created per `Begin`. A class
//      nested in a class is therefore two states and two driver frames, never one walk observing
//      another's phase.
//   8  record a TYPE MEMBER in the semantic model under `ContainingType`, which is what member
//      completion inside the type reads. Only a field asks, and only when there IS a containing type.
//   9  record a FIELD in the semantic model's top-level table, which is what a bare identifier naming
//      the field resolves through. Only a field asks, and it asks unconditionally.
//
// The numbering is this walk's own protocol with its own driver and starts at 1 with no gaps. The
// other walks' numbers mean different operations; none of them is a shared vocabulary.
class TypeDeclarationRequest {
    Kind: int
    Node: Expression?
    Member: Declaration?
    Parameters: List<Parameter>?
    Name: string?
    ContainingType: string?
    CarriedType: TypeInfo
    CarriedScopeKind: ScopeKind
    RecordsBinding: bool
    Line: int
    Column: int

    constructor(kind: int, carriedType: TypeInfo) {
        Kind = kind
        Node = null
        Member = null
        Parameters = null
        Name = null
        ContainingType = null
        CarriedType = carriedType
        CarriedScopeKind = ScopeKind.Block
        RecordsBinding = true
        Line = 0
        Column = 0
    }
}

// THE WHOLE STATE, SUSPENDED BETWEEN TWO STEPS.
//
// `Form` names which declaration is being walked: 0 CLASS, 1 STRUCT, 2 RECORD, 3 INTERFACE, 4 UNION,
// 5 ENUM, 6 SOA RECORD, 7 FIELD. The first four share one phase band because they are the same walk
// with pieces removed; the last four have bands of their own because they share no scope and no
// members.
//
// `Phase` is the walk's program counter, in five bands:
//   0..8   THE TYPE BAND (forms 0..3). 0 enters the ambient context, checks the convention, looks the
//          declared type up and opens the scope; 1 declares the type parameters, applies the
//          generic-static rule, resolves the bases and the nested types and declares `this`; 2
//          validates the primary-constructor list; 3 and 4 are the per-parameter declare/record pair;
//          5 is the CLASS's forward-reference pass over its member functions; 6 walks the members; 7
//          closes the scope; 8 leaves the ambient context.
//   10..11 THE UNION BAND. 10 checks the convention and opens a BLOCK scope; 11 declares the type
//          parameters, applies the case rules and closes the scope.
//   20..22 THE ENUM BAND. 20 checks the convention; 21 selects the next member, applies the
//          duplicate rule and asks for an initializer's type when there is one; 22 applies the
//          backing-type rule to the answer.
//   30     THE SOA BAND, which asks for NOTHING: every rule a `soa record` has is a pure function of
//          its columns and the ambient type name, so the whole walk is one phase and no step.
//   40..45 THE FIELD BAND. 40 checks the convention and takes one of the three initializer shapes;
//          41 applies the inference arm's rules; 42 closes the target type and applies the checked
//          arm's rules; 43 declares the name; 44 records the type member; 45 records the field.
//   99     done.
//
// `SavedClass`, `SavedConstructorDeclaringClass`, `SavedTypeMembers` and `SavedTypeName` are the
// ambient context's hand-backs, held HERE because the boundary opens in phase 0 and closes in phase 8
// with the whole member walk in between. They are separate slots because the four type forms do not
// move them together: only a CLASS moves `CurrentClass`; all four set the constructor owner to the
// class currently declaring constructors (or null for a non-class form); all four move the name and
// the member list.
//
// `SavedExpectedType` is the target-typing slot's hand-back for the field band's checked arm, held
// for exactly one step.
//
// THE ASSIGNABILITY ORACLE IS PASSED AT `Begin` RATHER THAN HELD, for the reason this estate records
// at every walk: `Analyzer.cs` REBUILDS it when the metadata load context opens and again when it is
// disposed, so an owner constructed once may not keep a reference to it.
class TypeDeclarationState {
    formValue: int
    declarationValue: Declaration
    assignabilityValue: AnalyzerAssignability

    Form: int => formValue
    Declaration: Declaration => declarationValue
    Assignability: AnalyzerAssignability => assignabilityValue

    Phase: int
    Pending: int
    MemberIndex: int
    ParameterIndex: int
    AnswerType: TypeInfo
    DeclaredType: TypeInfo?
    OwnerType: TypeInfo
    ParameterType: TypeInfo
    FieldType: TypeInfo
    SavedClass: ClassDeclaration?
    SavedConstructorDeclaringClass: ClassDeclaration?
    SavedTypeMembers: List<Declaration>?
    SavedTypeIsGeneric: bool
    SavedTypeName: string?
    SavedExpectedType: TypeInfo?
    SeenNames: HashSet<string>

    constructor(form: int, declaration: Declaration, assignability: AnalyzerAssignability) {
        formValue = form
        declarationValue = declaration
        assignabilityValue = assignability
        Phase = 0
        Pending = 0
        MemberIndex = 0
        ParameterIndex = 0
        AnswerType = BuiltInTypes.Unknown
        DeclaredType = null
        OwnerType = BuiltInTypes.Unknown
        ParameterType = BuiltInTypes.Unknown
        FieldType = BuiltInTypes.Unknown
        SavedClass = null
        SavedConstructorDeclaringClass = null
        SavedTypeMembers = null
        SavedTypeIsGeneric = false
        SavedTypeName = null
        SavedExpectedType = null
        SeenNames = new HashSet<string>(StringComparer.Ordinal)
    }
}

// WHAT A TYPE DECLARATION MEANS.
//
// The walk owns the whole of what a `class`, `struct`, `record`, `interface`, `union`, `enum`,
// `soa record` and field declaration DECIDE:
//
// * that the ambient type context is entered BEFORE anything is reported, and that a CLASS enters
//   both slots while a struct, record and interface enter only the name — so a struct nested in a
//   class is still analysed with that class current;
// * that the naming convention is checked FIRST, before the declared type is looked up, so an
//   unresolvable name cannot reorder the convention report;
// * which SCOPE KIND each form opens, and that a union opens a BLOCK while an enum and a `soa record`
//   open nothing at all;
// * that type parameters are declared into that scope before any base type is resolved;
// * that a generic type may not carry a static field, property or method, and that the report names
//   the type with its parameters;
// * that a class resolves its base class and then its interfaces, a struct and a record their
//   interfaces, and an interface its base interfaces;
// * that the nested types of the declared type — or of a freshly built nominal type when the
//   declaration is not in the scope stack — are declared before `this` is;
// * that `this` is declared WITHOUT a binding declaration, and that an interface never declares it;
// * that a primary constructor's list is validated ONCE and then declared and recorded parameter by
//   parameter, each at its own position or at the declaration's when it has none;
// * that a CLASS — and ONLY a class — pre-declares every member FUNCTION before walking any member,
//   which is what makes a forward reference between two methods resolve;
// * that every member is then walked through the declaration dispatch, in source order;
// * that a union's cases must be uniquely named and that every case property's type is resolved;
// * that an enum's members must be uniquely named and that an `int` enum takes numeric initializers
//   while a `string` enum takes string ones;
// * that a `soa record` is refused outside the experimental gate, refused when nested, and held to
//   its supported column types and its reserved member names;
// * and what a FIELD is: a type that is either written or inferred, an initializer that is checked
//   against it and refused both SoA escapes, a name declared into the enclosing scope, and two
//   semantic-model records — one under the containing type when there is one, and one in the
//   top-level field table always.
//
// What it cannot do is run the analyzer's own EXPRESSION walk, open or close a scope, declare a name
// into the scope stack, write the semantic model, re-enter the declaration dispatch, or run the
// parameter-list rules whose default-value half re-enters the expression walk — so it ASKS: one
// request at a time, each naming a kind and carrying every value the step needs.
//
// IT HOLDS THE SCOPE STACK, unlike the accessor walk and like the function walk, because three of its
// operations READ that stack rather than write it: the declared type is looked UP in it, type
// parameters are declared into it directly, and nested types are declared into it directly. None of
// those needs the semantic model, which is the one thing that makes an operation a step.
class AnalyzerTypeDeclarations {
    diagnosticsValue: AnalyzerDiagnosticSink
    spansValue: AnalyzerDiagnosticSpans
    scopesValue: AnalyzerScopeStack
    declarationContextValue: AnalyzerDeclarationContext
    typeResolverValue: AnalyzerTypeResolver
    functionTypeFactoryValue: AnalyzerFunctionTypeFactory
    ambientValue: AnalyzerAmbientContext
    soaEscapeValue: AnalyzerSoaEscape

    constructor(diagnostics: AnalyzerDiagnosticSink, spans: AnalyzerDiagnosticSpans, scopes: AnalyzerScopeStack, declarationContext: AnalyzerDeclarationContext, typeResolver: AnalyzerTypeResolver, functionTypeFactory: AnalyzerFunctionTypeFactory, ambient: AnalyzerAmbientContext, soaEscape: AnalyzerSoaEscape) {
        diagnosticsValue = diagnostics
        spansValue = spans
        scopesValue = scopes
        declarationContextValue = declarationContext
        typeResolverValue = typeResolver
        functionTypeFactoryValue = functionTypeFactory
        ambientValue = ambient
        soaEscapeValue = soaEscape
    }

    // THE EIGHT ENTRIES. Each one records only which form is running; every value the walk needs is
    // read off the declaration as the phase that needs it runs, which is what lets one state shape
    // serve eight declarations.
    func BeginClass(declaration: ClassDeclaration, assignability: AnalyzerAssignability): TypeDeclarationState {
        return new TypeDeclarationState(0, declaration, assignability)
    }

    func BeginStruct(declaration: StructDeclaration, assignability: AnalyzerAssignability): TypeDeclarationState {
        return new TypeDeclarationState(1, declaration, assignability)
    }

    func BeginRecord(declaration: RecordDeclaration, assignability: AnalyzerAssignability): TypeDeclarationState {
        return new TypeDeclarationState(2, declaration, assignability)
    }

    func BeginInterface(declaration: InterfaceDeclaration, assignability: AnalyzerAssignability): TypeDeclarationState {
        return new TypeDeclarationState(3, declaration, assignability)
    }

    func BeginUnion(declaration: UnionDeclaration, assignability: AnalyzerAssignability): TypeDeclarationState {
        state := new TypeDeclarationState(4, declaration, assignability)
        state.Phase = 10
        return state
    }

    func BeginEnum(declaration: EnumDeclaration, assignability: AnalyzerAssignability): TypeDeclarationState {
        state := new TypeDeclarationState(5, declaration, assignability)
        state.Phase = 20
        return state
    }

    func BeginSoaRecord(declaration: SoaRecordDeclaration, assignability: AnalyzerAssignability): TypeDeclarationState {
        state := new TypeDeclarationState(6, declaration, assignability)
        state.Phase = 30
        return state
    }

    func BeginField(declaration: FieldDeclaration, assignability: AnalyzerAssignability): TypeDeclarationState {
        state := new TypeDeclarationState(7, declaration, assignability)
        state.Phase = 40
        return state
    }

    // THE NEXT STEP THE DRIVER MUST PERFORM, or null when this walk is finished.
    func NextStep(state: TypeDeclarationState): TypeDeclarationRequest? {
        while state.Phase != 99 {
            request := Advance(state)
            if request != null {
                return request
            }
        }

        return null
    }

    // THE ANSWER TO THE OUTSTANDING STEP. Only kind 1 answers anything, and only three phases ask for
    // it; every other step performs an operation whose result the walk does not read.
    func Supply(state: TypeDeclarationState, answer: TypeInfo?) {
        pending := state.Pending
        state.Pending = 0

        if pending != 1 {
            return
        }

        if answer != null {
            state.AnswerType = answer
        } else {
            state.AnswerType = BuiltInTypes.Unknown
        }
    }

    func Advance(state: TypeDeclarationState): TypeDeclarationRequest? {
        phase := state.Phase
        if phase == 0 {
            return AdvanceTypeEntry(state)
        }

        if phase == 1 {
            return AdvanceTypeHeader(state)
        }

        if phase == 2 {
            return AdvancePrimaryConstructorList(state)
        }

        if phase == 3 {
            return AdvanceDeclareParameter(state)
        }

        if phase == 4 {
            return AdvanceRecordParameter(state)
        }

        if phase == 5 {
            return AdvanceForwardReferencePass(state)
        }

        if phase == 6 {
            return AdvanceMemberPass(state)
        }

        if phase == 7 {
            return AdvanceCloseTypeScope(state)
        }

        if phase == 8 {
            return AdvanceLeaveTypeContext(state)
        }

        if phase == 10 {
            return AdvanceUnionEntry(state)
        }

        if phase == 11 {
            return AdvanceUnionCases(state)
        }

        if phase == 20 {
            return AdvanceEnumEntry(state)
        }

        if phase == 21 {
            return AdvanceEnumMember(state)
        }

        if phase == 22 {
            return AdvanceEnumMemberValue(state)
        }

        if phase == 30 {
            return AdvanceSoaRecord(state)
        }

        if phase == 40 {
            return AdvanceFieldEntry(state)
        }

        if phase == 41 {
            return AdvanceInferredFieldRules(state)
        }

        if phase == 42 {
            return AdvanceCheckedFieldRules(state)
        }

        if phase == 43 {
            return AdvanceDeclareField(state)
        }

        if phase == 44 {
            return AdvanceRecordFieldMember(state)
        }

        if phase == 45 {
            return AdvanceRecordField(state)
        }

        state.Phase = 99
        return null
    }

    // PHASE 0 — THE AMBIENT CONTEXT, THE CONVENTION, THE DECLARED TYPE AND THE SCOPE, IN THAT ORDER.
    // The ambient context moves FIRST, before a single report, because every report made from here
    // down is made from inside this type. A CLASS moves the `CurrentClass` declaration slot and
    // everything else leaves it alone — the difference a struct nested in a class depends on. The
    // separate constructor-owner slot is set to this class for a class walk and cleared for every
    // non-class form, so a nested type's constructor cannot inherit another type's field duty. All
    // four forms move the NAME and the MEMBER LIST together, so those two always describe this type.
    // The declared type is looked up BEFORE the scope opens, so the lookup sees the ENCLOSING scope,
    // which is where a type declaration's own name lives.
    //
    // THE MEMBER LIST IS WHAT THE READONLY-WRITE RULE READS, and it is a separate slot precisely
    // because the declaration slot cannot carry a struct or a record: `CurrentClass` is typed
    // `ClassDeclaration`, so NL309's bare-name channel saw NOTHING inside a struct or a record and
    // silently allowed writes Roslyn refuses with `CS0191`.
    func AdvanceTypeEntry(state: TypeDeclarationState): TypeDeclarationRequest? {
        state.Phase = 1
        name := TypeName(state)
        if state.Form == 0 {
            classDeclaration := state.Declaration as ClassDeclaration
            state.SavedClass = ambientValue.EnterClassDeclaration(classDeclaration)
        }

        state.SavedConstructorDeclaringClass = ambientValue.EnterConstructorDeclaringClass(state.Declaration as ClassDeclaration)

        state.SavedTypeIsGeneric = ambientValue.EnterTypeGenericity(DeclarationFacts.GetDeclarationArity(state.Declaration) > 0)
        state.SavedTypeMembers = ambientValue.EnterTypeMembers(TypeMembers(state))
        state.SavedTypeName = ambientValue.EnterTypeName(name)
        AnalyzerDeclarationConventions.CheckVisibilityConvention(diagnosticsValue, name, TypeModifiers(state), state.Declaration.Line, state.Declaration.Column)
        // ITS OWN IDENTITY, NOT ITS OWN NAME. `class Subscription<T>: Subscription` declares one type
        // and derives from another, and looking the declared type up by the bare name would hand the
        // walk the NON-generic sibling — which then reads as a class inheriting from itself.
        state.DeclaredType = scopesValue.LookupTypeWithArity(name, DeclarationFacts.GetDeclarationArity(state.Declaration))
        request := new TypeDeclarationRequest(2, BuiltInTypes.Unknown)
        request.CarriedScopeKind = TypeScopeKind(state)
        request.Line = state.Declaration.Line
        request.Column = state.Declaration.Column
        return request
    }

    // PHASE 1 — EVERYTHING THAT HAPPENS INSIDE THE OPEN SCOPE BEFORE THE MEMBERS DO. The type
    // parameters go in first, so a base type written in terms of one resolves; the generic-static rule
    // runs next, because it is about the declaration rather than about anything resolved; the bases
    // are resolved in the order each form writes them; the nested types are declared from the DECLARED
    // type when the scope stack knows it and from a freshly built nominal type when it does not; and
    // `this` is declared last, which an INTERFACE never does — it has no instance to name.
    func AdvanceTypeHeader(state: TypeDeclarationState): TypeDeclarationRequest? {
        DeclareTypeParameters(state)
        ValidateReadonlyStructInstanceFields(state)
        ResolveDeclaredBases(state)
        ValidateNoInheritanceCycle(state)
        ValidateSingleBaseClass(state)
        ValidateBaseClassEligibility(state)
        ValidateOverrideTargets(state)
        ValidateAbstractMemberImplementations(state)
        // BEFORE the completeness walk, because an explicit implementation whose qualifier is wrong
        // must say so about ITSELF rather than making the type look incomplete: the two reports are
        // about different mistakes, and the specific one is the useful one.
        ValidateExplicitInterfaceImplementations(state)
        ValidateInterfaceImplementations(state)
        state.OwnerType = OwnerTypeFor(state)
        DeclareNestedTypesInCurrentScope(state.OwnerType)
        // AFTER the nested types are declared: the hide check resolves parameter types, and a
        // parameter naming a nested type must find it — not a metadata type of the same spelling.
        WarnHiddenInheritedMembers(state)
        if state.Form == 3 {
            state.Phase = 6
            return null
        }

        state.Phase = 2
        request := new TypeDeclarationRequest(3, state.OwnerType)
        request.Name = "this"
        request.RecordsBinding = false
        request.Line = state.Declaration.Line
        request.Column = state.Declaration.Column
        return request
    }

    // PHASE 2 — THE PRIMARY-CONSTRUCTOR LIST, VALIDATED ONCE AND BEFORE ANY NAME IN IT EXISTS. A
    // declaration without a primary constructor skips straight to the members.
    func AdvancePrimaryConstructorList(state: TypeDeclarationState): TypeDeclarationRequest? {
        parameters := PrimaryConstructorParameters(state)
        if parameters == null {
            state.Phase = 5
            return null
        }

        state.Phase = 3
        state.ParameterIndex = 0
        request := new TypeDeclarationRequest(6, BuiltInTypes.Unknown)
        request.Parameters = parameters
        request.Line = state.Declaration.Line
        request.Column = state.Declaration.Column
        return request
    }

    // PHASE 3 — ONE PRIMARY-CONSTRUCTOR PARAMETER'S DECLARATION. A parameter with a position of its
    // own is declared there; one without falls back to the DECLARATION's position, which is what keeps
    // a synthesised parameter's squiggle on the type rather than at line zero.
    func AdvanceDeclareParameter(state: TypeDeclarationState): TypeDeclarationRequest? {
        parameters := PrimaryConstructorParameters(state)
        if parameters == null || state.ParameterIndex >= parameters.Count {
            state.Phase = 5
            return null
        }

        parameter := parameters[state.ParameterIndex]
        parameterType := AnalyzerBindingFacts.ParameterBindingType(typeResolverValue.ResolveDeclaredType(parameter.Type))
        state.ParameterType = parameterType
        position := AnalyzerBindingFacts.GetParameterDeclarationPosition(parameter.Line, parameter.Column, state.Declaration.Line, state.Declaration.Column)
        state.Phase = 4
        request := new TypeDeclarationRequest(3, parameterType)
        request.Name = parameter.Name
        request.Line = position.Item1
        request.Column = position.Item2
        return request
    }

    // PHASE 4 — THE SAME PARAMETER'S IDE RECORD, which is a different table through a different
    // member from the declaration and is therefore its own step. The pair then repeats.
    func AdvanceRecordParameter(state: TypeDeclarationState): TypeDeclarationRequest? {
        parameters := PrimaryConstructorParameters(state)
        if parameters == null || state.ParameterIndex >= parameters.Count {
            state.Phase = 5
            return null
        }

        parameter := parameters[state.ParameterIndex]
        state.ParameterIndex = state.ParameterIndex + 1
        state.Phase = 3
        request := new TypeDeclarationRequest(4, state.ParameterType)
        request.Name = parameter.Name
        return request
    }

    // PHASE 5 — THE FORWARD-REFERENCE PASS, AND IT IS A CLASS'S ALONE. Only `AnalyzeClassDeclaration`
    // pre-declared its member functions; the struct, record and interface walks went straight to their
    // members, so a method written above another in a STRUCT resolves through a different route
    // entirely. That asymmetry is shipped behaviour and is preserved rather than levelled.
    func AdvanceForwardReferencePass(state: TypeDeclarationState): TypeDeclarationRequest? {
        if state.Form != 0 {
            state.Phase = 6
            state.MemberIndex = 0
            return null
        }

        members := TypeMembers(state)
        if members == null {
            state.Phase = 6
            state.MemberIndex = 0
            return null
        }

        while state.MemberIndex < members.Count {
            member := members[state.MemberIndex]
            state.MemberIndex = state.MemberIndex + 1
            functionDeclaration := member as FunctionDeclaration
            if functionDeclaration != null {
                functionType := functionTypeFactoryValue.CreateFromDeclaration(functionDeclaration, TypeName(state))
                request := new TypeDeclarationRequest(3, functionType)
                request.Name = functionDeclaration.Name
                request.Line = functionDeclaration.Line
                request.Column = functionDeclaration.Column
                return request
            }
        }

        state.Phase = 6
        state.MemberIndex = 0
        return null
    }

    // PHASE 6 — THE MEMBERS, IN SOURCE ORDER, THROUGH THE DECLARATION DISPATCH. This is the re-entrant
    // step: a nested type declaration reaches this same walk again with a state of its own, and
    // nothing here reads an answer, because the dispatch produces none.
    func AdvanceMemberPass(state: TypeDeclarationState): TypeDeclarationRequest? {
        members := TypeMembers(state)
        if members == null || state.MemberIndex >= members.Count {
            state.Phase = 7
            return null
        }

        member := members[state.MemberIndex]
        state.MemberIndex = state.MemberIndex + 1
        request := new TypeDeclarationRequest(7, BuiltInTypes.Unknown)
        request.Member = member
        request.Line = member.Line
        request.Column = member.Column
        return request
    }

    // PHASE 7 — THE SCOPE CLOSES, and it closes BEFORE the ambient context is left, which is the order
    // every one of the four C# walks wrote.
    func AdvanceCloseTypeScope(state: TypeDeclarationState): TypeDeclarationRequest? {
        state.Phase = 8
        request := new TypeDeclarationRequest(5, BuiltInTypes.Unknown)
        request.Line = state.Declaration.Line
        request.Column = state.Declaration.Column
        return request
    }

    // PHASE 8 — THE AMBIENT CONTEXT IS LEFT, class slot first and name last, which is the order the
    // class walk restored its locals in, with the member list restored alongside the name it is
    // paired with. A throw anywhere inside the walk never reaches here, and that is the C# behaviour
    // preserved exactly: not one of these restores sat in a `finally`.
    func AdvanceLeaveTypeContext(state: TypeDeclarationState): TypeDeclarationRequest? {
        state.Phase = 99
        if state.Form == 0 {
            ambientValue.ExitClassDeclaration(state.SavedClass)
        }

        ambientValue.ExitConstructorDeclaringClass(state.SavedConstructorDeclaringClass)

        ambientValue.ExitTypeGenericity(state.SavedTypeIsGeneric)
        ambientValue.ExitTypeMembers(state.SavedTypeMembers)
        ambientValue.ExitTypeName(state.SavedTypeName)
        return null
    }

    // PHASE 10 — A UNION'S ENTRY. It checks the same convention and opens a BLOCK scope rather than a
    // scope named for the declaration, and it does NOT enter the ambient type context at all: a
    // union's cases are not members of a containing type in the sense the rest of the analyzer means.
    func AdvanceUnionEntry(state: TypeDeclarationState): TypeDeclarationRequest? {
        state.Phase = 11
        AnalyzerDeclarationConventions.CheckVisibilityConvention(diagnosticsValue, TypeName(state), TypeModifiers(state), state.Declaration.Line, state.Declaration.Column)
        request := new TypeDeclarationRequest(2, BuiltInTypes.Unknown)
        request.CarriedScopeKind = ScopeKind.Block
        request.Line = state.Declaration.Line
        request.Column = state.Declaration.Column
        return request
    }

    // PHASE 11 — THE TYPE PARAMETERS, THE CASE RULES AND THE CLOSE. Every case must be uniquely named
    // and every case property's type is resolved whether the case is a duplicate or not, so a
    // misspelled type inside a duplicated case is still reported.
    func AdvanceUnionCases(state: TypeDeclarationState): TypeDeclarationRequest? {
        state.Phase = 99
        DeclareTypeParameters(state)
        unionDeclaration := state.Declaration as UnionDeclaration
        if unionDeclaration != null {
            for unionCase in unionDeclaration.Cases {
                ReportDuplicateUnionCaseIfNeeded(state, unionDeclaration, unionCase)
                properties := unionCase.Properties
                if properties != null {
                    for caseProperty in properties {
                        typeResolverValue.ResolveDeclaredType(caseProperty.Type)
                    }
                }
            }
        }

        request := new TypeDeclarationRequest(5, BuiltInTypes.Unknown)
        request.Line = state.Declaration.Line
        request.Column = state.Declaration.Column
        return request
    }

    // A DUPLICATED UNION CASE, IN BOTH ITS SHAPES. The rich builder needs a readable source line and a
    // file; without either, the detail-only shape carries the same code and a wording of its own. A
    // case with no position of its own is reported at the UNION's.
    func ReportDuplicateUnionCaseIfNeeded(state: TypeDeclarationState, unionDeclaration: UnionDeclaration, unionCase: UnionCase) {
        if state.SeenNames.Add(unionCase.Name) {
            return
        }

        caseLine := unionDeclaration.Line
        if unionCase.Line > 0 {
            caseLine = unionCase.Line
        }

        caseColumn := unionDeclaration.Column
        if unionCase.Column > 0 {
            caseColumn = unionCase.Column
        }

        sourceSnippet := diagnosticsValue.SourceSnippet(caseLine)
        currentFilePath := diagnosticsValue.CurrentFilePath
        if sourceSnippet != null && currentFilePath != null {
            diagnosticsValue.ReportBuilt(ErrorMessageBuilder.DuplicateDeclaration(currentFilePath, caseLine, caseColumn, sourceSnippet, unionCase.Name.Length, unionCase.Name, "union case"))
            return
        }

        diagnosticsValue.Report(ErrorCode.DuplicateDeclaration, "Union case '" + unionCase.Name + "' is already defined — each case in a union must have a unique name", caseLine, caseColumn, null, Math.Max(1, unionCase.Name.Length))
    }

    // PHASE 20 — AN ENUM'S ENTRY, WHICH IS THE CONVENTION AND NOTHING ELSE. An enum opens no scope: its
    // members are not names in the enclosing scope, and its initializers are analysed where the
    // declaration sits.
    func AdvanceEnumEntry(state: TypeDeclarationState): TypeDeclarationRequest? {
        state.Phase = 21
        AnalyzerDeclarationConventions.CheckVisibilityConvention(diagnosticsValue, TypeName(state), TypeModifiers(state), state.Declaration.Line, state.Declaration.Column)
        return null
    }

    // PHASE 21 — THE NEXT ENUM MEMBER: ITS DUPLICATE RULE FIRST, THEN ITS INITIALIZER IF IT HAS ONE.
    // The duplicate rule runs for EVERY member including one whose value is then analysed, and a member
    // with no initializer produces no step at all.
    func AdvanceEnumMember(state: TypeDeclarationState): TypeDeclarationRequest? {
        enumDeclaration := state.Declaration as EnumDeclaration
        if enumDeclaration == null {
            state.Phase = 99
            return null
        }

        while state.MemberIndex < enumDeclaration.Members.Count {
            member := enumDeclaration.Members[state.MemberIndex]
            ReportDuplicateEnumMemberIfNeeded(state, enumDeclaration, member)
            value := member.Value
            if value != null {
                state.Phase = 22
                state.Pending = 1
                request := new TypeDeclarationRequest(1, BuiltInTypes.Unknown)
                request.Node = value
                request.Line = member.Line
                request.Column = member.Column
                return request
            }

            state.MemberIndex = state.MemberIndex + 1
        }

        state.Phase = 99
        return null
    }

    // PHASE 22 — THE BACKING-TYPE RULE OVER THE ANSWER. An `int` enum takes any numeric value and a
    // `string` enum takes a string one; both reports point at the EXPRESSION rather than at the member,
    // and both name the other backing type as the alternative fix.
    func AdvanceEnumMemberValue(state: TypeDeclarationState): TypeDeclarationRequest? {
        state.Phase = 21
        enumDeclaration := state.Declaration as EnumDeclaration
        if enumDeclaration == null {
            state.Phase = 99
            return null
        }

        member := enumDeclaration.Members[state.MemberIndex]
        state.MemberIndex = state.MemberIndex + 1
        value := member.Value
        if value == null {
            return null
        }

        valueType := state.AnswerType
        if enumDeclaration.Type == EnumType.Int && !IsNumericValueType(valueType) {
            span := spansValue.GetExpressionDiagnosticSpan(value)
            diagnosticsValue.Report(ErrorCode.TypeMismatch, "Enum member '" + member.Name + "' must have a numeric value — this enum uses int values", span.Line, span.Column, "Use a numeric value for '" + member.Name + "', or change the enum backing type to 'string'", span.Length)
            return null
        }

        if enumDeclaration.Type == EnumType.String && !BuiltInTypes.Is(valueType, BuiltInTypes.String) {
            span := spansValue.GetExpressionDiagnosticSpan(value)
            diagnosticsValue.Report(ErrorCode.TypeMismatch, "Enum member '" + member.Name + "' must have a string value — this enum uses string values", span.Line, span.Column, "Use a string value for '" + member.Name + "', or change the enum backing type to 'int'", span.Length)
        }

        return null
    }

    // A DUPLICATED ENUM MEMBER, IN BOTH ITS SHAPES — the same pair of shapes the union case uses, with
    // its own noun and its own wording.
    func ReportDuplicateEnumMemberIfNeeded(state: TypeDeclarationState, enumDeclaration: EnumDeclaration, member: EnumMember) {
        if state.SeenNames.Add(member.Name) {
            return
        }

        memberLine := enumDeclaration.Line
        if member.Line > 0 {
            memberLine = member.Line
        }

        memberColumn := enumDeclaration.Column
        if member.Column > 0 {
            memberColumn = member.Column
        }

        sourceSnippet := diagnosticsValue.SourceSnippet(memberLine)
        currentFilePath := diagnosticsValue.CurrentFilePath
        if sourceSnippet != null && currentFilePath != null {
            diagnosticsValue.ReportBuilt(ErrorMessageBuilder.DuplicateDeclaration(currentFilePath, memberLine, memberColumn, sourceSnippet, member.Name.Length, member.Name, "enum member"))
            return
        }

        diagnosticsValue.Report(ErrorCode.DuplicateDeclaration, "Enum member '" + member.Name + "' is already defined — each member in an enum must have a unique name", memberLine, memberColumn, null, Math.Max(1, member.Name.Length))
    }

    // PHASE 30 — A `soa record`, WHOLE, IN ONE PHASE AND NO STEPS. Two gates come first and both
    // RETURN: the experimental feature gate, and the nesting gate, which reads the ambient type name
    // this walk's own type forms set. Only past both are the columns resolved, and every column's type
    // is resolved BEFORE any of them is judged, so a later column's unresolvable type is reported in
    // resolution order rather than interleaved with the support rule.
    func AdvanceSoaRecord(state: TypeDeclarationState): TypeDeclarationRequest? {
        state.Phase = 99
        soaRecord := state.Declaration as SoaRecordDeclaration
        if soaRecord == null {
            return null
        }

        if !declarationContextValue.SoaEnabled {
            diagnosticsValue.Report(ErrorCode.FeatureNotImplemented, "soa record '" + soaRecord.Name + "' is parsed but not available in production builds yet", soaRecord.Line, soaRecord.Column, "Set NSHARP_EXPERIMENTAL_SOA=1 only for the compiler table migration gate; otherwise keep using regular records", 3)
            return null
        }

        if ambientValue.CurrentTypeName != null {
            diagnosticsValue.Report(ErrorCode.FeatureNotImplemented, "nested soa record '" + soaRecord.Name + "' is not part of the experimental lowering slice yet", soaRecord.Line, soaRecord.Column, "Move the soa record to top level while the wrapper ABI is being proven", 3)
            return null
        }

        columnTypes := new List<TypeInfo>()
        for column in soaRecord.Columns {
            columnTypes.Add(typeResolverValue.ResolveDeclaredType(column.Type))
        }

        ValidateSoaColumnNames(state, soaRecord)

        index := 0
        while index < soaRecord.Columns.Count {
            column := soaRecord.Columns[index]
            resolvedColumnType := declarationContextValue.ResolveDeclaredAlias(columnTypes[index])
            index = index + 1
            if IsSupportedSoaColumnType(resolvedColumnType) {
                continue
            }

            span := AnalyzerDiagnosticSpanFacts.GetSoaColumnTypeDiagnosticSpan(column)
            diagnosticsValue.Report(ErrorCode.FeatureNotImplemented, "SoA column type '" + TypeText(resolvedColumnType) + "' is not supported in this lowering", span.Line, span.Column, "Use int, uint, long, bool, char, string, string?, or int-backed enum columns until this table migration verifies another element shape", span.Length)
        }

        return null
    }

    // EVERY COLUMN NAME IS TWO RULES, IN THIS ORDER: it must be unique among the columns, and it must
    // not collide with a member the generated table already has. A name that breaks both is reported
    // TWICE, which is what the C# did.
    func ValidateSoaColumnNames(state: TypeDeclarationState, soaRecord: SoaRecordDeclaration) {
        for column in soaRecord.Columns {
            span := AnalyzerDiagnosticSpanFacts.GetSoaColumnNameDiagnosticSpan(column, soaRecord)
            if !state.SeenNames.Add(column.Name) {
                diagnosticsValue.Report(ErrorCode.DuplicateDeclaration, "SoA column '" + column.Name + "' is already defined — each column in a soa record must have a unique name", span.Line, span.Column, "Rename one of the columns so every table member has one storage slot.", span.Length)
            }

            if IsReservedSoaTableMemberName(column.Name) {
                diagnosticsValue.Report(ErrorCode.DuplicateDeclaration, "SoA column '" + column.Name + "' conflicts with a generated table member", span.Line, span.Column, "Rename the column; SoA tables reserve length, capacity, add, clear, ensureCapacity, copyRow, and wrap.", span.Length)
            }
        }
    }

    static func IsReservedSoaTableMemberName(name: string): bool {
        return name == "length" || name == "capacity" || name == "add" || name == "clear" || name == "ensureCapacity" || name == "copyRow" || name == "wrap"
    }

    // WHICH COLUMN TYPES THE TABLE LOWERING CAN ACTUALLY BUILD. An UNKNOWN type is accepted, because
    // whatever made it unknown has already been reported and a second report about the same column
    // would be noise; a nullable is accepted only for `string`; an enum is accepted only when it is
    // int-backed, whether it is declared here or reflected from metadata.
    func IsSupportedSoaColumnType(candidate: TypeInfo): bool {
        resolved := declarationContextValue.ResolveDeclaredAlias(candidate)
        if BuiltInTypes.IsUnknown(resolved) {
            return true
        }

        nullable := resolved as NullableTypeInfo
        if nullable != null {
            return BuiltInTypes.Is(declarationContextValue.ResolveDeclaredAlias(nullable.InnerType), BuiltInTypes.String)
        }

        enumType := resolved as EnumTypeInfo
        if enumType != null {
            return enumType.Declaration.Type == EnumType.Int
        }

        reflectionType := resolved as ReflectionTypeInfo
        if reflectionType != null && TypeInfoIdentityFacts.IsInt32BackedRuntimeEnum(reflectionType.Type) {
            return true
        }

        return BuiltInTypes.Is(resolved, BuiltInTypes.Int) || BuiltInTypes.Is(resolved, BuiltInTypes.UInt) || BuiltInTypes.Is(resolved, BuiltInTypes.Long) || BuiltInTypes.Is(resolved, BuiltInTypes.Bool) || BuiltInTypes.Is(resolved, BuiltInTypes.Char) || BuiltInTypes.Is(resolved, BuiltInTypes.String)
    }

    // PHASE 40 — A FIELD'S ENTRY, AND THE THREE SHAPES ITS TYPE CAN TAKE. A field with NEITHER a type
    // nor an initializer cannot be typed at all and is told so; one with only an initializer is walked
    // UNTARGETED, because there is nothing to target it with; one with a written type resolves it
    // first and walks the initializer with the target-typing slot HELD OPEN, which is what makes a
    // collection literal, a `default` or an untyped `new()` take the field's type.
    func AdvanceFieldEntry(state: TypeDeclarationState): TypeDeclarationRequest? {
        field := state.Declaration as FieldDeclaration
        if field == null {
            state.Phase = 99
            return null
        }

        AnalyzerDeclarationConventions.CheckVisibilityConvention(diagnosticsValue, field.Name, field.Modifiers, field.Line, field.Column)
        initializer := field.Initializer
        if initializer != null {
            AnalyzerFieldInitializerRules.ReportIfNeeded(field, initializer, scopesValue, diagnosticsValue)
            AnalyzerFieldInitializerRules.ReportStructInitializerIfNeeded(field, initializer, scopesValue, spansValue, diagnosticsValue)
        }

        if field.Type == null {
            if initializer == null {
                state.Phase = 43
                state.FieldType = BuiltInTypes.Unknown
                diagnosticsValue.Report(ErrorCode.InvalidSyntax, "I can't determine the type of '" + field.Name + "' — give it a type annotation or an initial value so I know what it is", field.Line, field.Column, null, 0)
                return null
            }

            state.Phase = 41
            state.Pending = 1
            request := new TypeDeclarationRequest(1, BuiltInTypes.Unknown)
            request.Node = initializer
            request.Line = field.Line
            request.Column = field.Column
            return request
        }

        state.FieldType = typeResolverValue.ResolveDeclaredType(field.Type)
        if initializer == null {
            state.Phase = 43
            return null
        }

        state.SavedExpectedType = ambientValue.EnterExpectedType(state.FieldType)
        state.Phase = 42
        state.Pending = 1
        request := new TypeDeclarationRequest(1, BuiltInTypes.Unknown)
        request.Node = initializer
        request.Line = field.Line
        request.Column = field.Column
        return request
    }

    // PHASE 41 — THE INFERENCE ARM'S RULES, AND THEY ARE A CHAIN RATHER THAN A LIST. A row view is
    // refused first; only if it was NOT one is a direct column read refused; and only if it was neither
    // is an unknown inferred type reported. Each refusal replaces the inferred type with UNKNOWN, so
    // the field still gets declared and one report is made rather than two.
    func AdvanceInferredFieldRules(state: TypeDeclarationState): TypeDeclarationRequest? {
        state.Phase = 43
        field := state.Declaration as FieldDeclaration
        if field == null {
            return null
        }

        initializer := field.Initializer
        if initializer == null {
            return null
        }

        fieldType := state.AnswerType
        state.FieldType = fieldType
        if soaEscapeValue.ReportSoaRowEscapeIfNeeded(initializer, fieldType, "stored in a field") {
            state.FieldType = BuiltInTypes.Unknown
            return null
        }

        if soaEscapeValue.ReportUnsupportedSoaDirectColumnValueEscapeIfNeeded(initializer, "stored in a field") {
            state.FieldType = BuiltInTypes.Unknown
            return null
        }

        if BuiltInTypes.IsUnknown(fieldType) {
            diagnosticsValue.Report(ErrorCode.InvalidSyntax, "I can't figure out the type of '" + field.Name + "' from its initializer — try adding an explicit type annotation", field.Line, field.Column, null, 0)
        }

        return null
    }

    // PHASE 42 — THE CHECKED ARM. The target type closes FIRST and unconditionally, before a single
    // rule runs, because the C# restored it the instant the expression walk returned. Then BOTH escape
    // reports run — both of them, unlike the inference arm's chain — and only a value that is neither
    // escape is measured against the field's declared type. The field keeps its DECLARED type either
    // way: a mismatched initializer does not retype the field.
    func AdvanceCheckedFieldRules(state: TypeDeclarationState): TypeDeclarationRequest? {
        state.Phase = 43
        ambientValue.ExitExpectedType(state.SavedExpectedType)
        state.SavedExpectedType = null
        field := state.Declaration as FieldDeclaration
        if field == null {
            return null
        }

        initializer := field.Initializer
        if initializer == null {
            return null
        }

        initializerType := state.AnswerType
        isSoaRowInitializer := soaEscapeValue.ReportSoaRowEscapeIfNeeded(initializer, initializerType, "stored in a field")
        isSoaDirectColumnInitializer := soaEscapeValue.ReportUnsupportedSoaDirectColumnValueEscapeIfNeeded(initializer, "stored in a field")
        if isSoaRowInitializer || isSoaDirectColumnInitializer {
            return null
        }

        if state.Assignability.IsAssignable(state.FieldType, initializerType) {
            return null
        }

        ReportFieldTypeMismatch(state, field, initializer, initializerType)
        return null
    }

    // THE FIELD'S INITIALIZER MISMATCH, IN BOTH ITS SHAPES, AND THE CODES ARE NOT THE SAME ONE. The
    // rich builder points at the INITIALIZER and reports a type mismatch; the detail-only fallback
    // points at the DECLARATION and carries INVALID SYNTAX, because the three-argument `Error` overload
    // it replaces defaulted to that code. The asymmetry is the shipped behaviour — the detail-only
    // shape is exactly what an unsaved editor buffer produces — and is preserved rather than tidied.
    // THE MESSAGE IS NOT PART OF THAT ASYMMETRY: both shapes name the field, its type and what the
    // initializer gave, because a reader with a snippet needs the sentence just as much as one without.
    func ReportFieldTypeMismatch(state: TypeDeclarationState, field: FieldDeclaration, initializer: Expression, initializerType: TypeInfo) {
        span := spansValue.GetExpressionDiagnosticSpan(initializer)
        sourceSnippet := diagnosticsValue.SourceSnippet(span.Line)
        currentFilePath := diagnosticsValue.CurrentFilePath
        // Rendered as a PAIR, so a field and its initializer that name two different types with one
        // simple name are both spelled in full. See `TypeMismatchDisplay`.
        initializerText := ""
        fieldText := ""
        TypeMismatchDisplay.Pair(declarationContextValue, initializerType, state.FieldType, out initializerText, out fieldText)
        message := "Field '" + field.Name + "' is typed as '" + fieldText + "', but the initializer gives '" + initializerText + "'"
        metadataContext: string? = null
        metadataHint: string? = null
        metadataContext = NullabilityMetadataCore.ReferencedNullabilityContext(initializerType)
        if metadataContext != null {
            metadataHint = AnalyzerDiagnosticSpanFacts.ReferencedNullabilityHint(initializer)
            message = message + ". " + metadataContext
        }
        if sourceSnippet != null && currentFilePath != null {
            diagnosticsValue.ReportBuilt(ErrorMessageBuilder.TypeMismatch(currentFilePath, span.Line, span.Column, sourceSnippet, span.Length, initializerText, fieldText, message, metadataContext, metadataHint))
            return
        }

        diagnosticsValue.Report(ErrorCode.InvalidSyntax, message, field.Line, field.Column, metadataHint, 0)
    }

    // PHASE 43 — THE FIELD'S NAME, DECLARED INTO WHATEVER SCOPE ENCLOSES IT: the type's own scope for
    // a member, the file's for a top-level field. It is declared AFTER every rule above, so a field
    // whose initializer was refused is still a name the rest of the file can resolve.
    func AdvanceDeclareField(state: TypeDeclarationState): TypeDeclarationRequest? {
        state.Phase = 44
        field := state.Declaration as FieldDeclaration
        if field == null {
            return null
        }

        request := new TypeDeclarationRequest(3, state.FieldType)
        request.Name = field.Name
        request.Line = field.Line
        request.Column = field.Column
        return request
    }

    // PHASE 44 — THE COMPLETION RECORD FOR THE CONTAINING TYPE, WHEN THERE IS ONE. A field declared
    // outside every type has no member table to join, and asking for the step anyway would have made
    // the driver decide something.
    func AdvanceRecordFieldMember(state: TypeDeclarationState): TypeDeclarationRequest? {
        state.Phase = 45
        field := state.Declaration as FieldDeclaration
        if field == null {
            return null
        }

        containingType := ambientValue.CurrentTypeName
        if containingType == null {
            return null
        }

        request := new TypeDeclarationRequest(8, state.FieldType)
        request.Name = field.Name
        request.ContainingType = containingType
        return request
    }

    // PHASE 45 — THE TOP-LEVEL FIELD RECORD, which is unconditional and is what makes a bare identifier
    // naming the field resolve through the semantic model.
    func AdvanceRecordField(state: TypeDeclarationState): TypeDeclarationRequest? {
        state.Phase = 99
        field := state.Declaration as FieldDeclaration
        if field == null {
            return null
        }

        request := new TypeDeclarationRequest(9, state.FieldType)
        request.Name = field.Name
        return request
    }

    // `readonly struct S` PROMISES THAT NO INSTANCE STATE CHANGES AFTER CONSTRUCTION, and the promise is
    // only worth anything if it is CHECKED. `IsReadOnlyAttribute` goes on the emitted type, and every
    // consumer that reads it — C#, F#, the CLR's own `in`-parameter rules — stops making the defensive
    // copies that would otherwise absorb a mutation. An instance field left writable inside such a type
    // therefore does not merely break a promise; it makes writes through an `in` parameter visible to the
    // caller. C# answers `CS8340` here, and so does N#.
    //
    // STATIC, CONST AND `init` FIELDS ARE NOT INSTANCE STATE THIS RULE OWNS: a static or const field
    // belongs to the type rather than to any value of it, and `init` storage is written once during
    // construction — C# accepts an init-only auto-property inside a readonly struct for exactly that
    // reason. A PLAIN struct with readonly fields is untouched: it stays a MUTABLE struct, and saying
    // otherwise would flag the shape half the corpus is already written in.
    func ValidateReadonlyStructInstanceFields(state: TypeDeclarationState) {
        if !IsReadonlyStructDeclaration(state) {
            return
        }

        members := TypeMembers(state)
        if members == null {
            return
        }

        for member in members {
            field := member as FieldDeclaration
            if field == null {
                continue
            }

            if IsReadonlyStructInstanceStateExempt(field) {
                continue
            }

            ReportMutableFieldInReadonlyStruct(state, field)
        }
    }

    // The three struct spellings that carry the word: `readonly struct S`, `readonly ref struct S` (both
    // `StructDeclaration`) and `readonly record struct S` (a `RecordDeclaration` whose `IsStruct` is set).
    // A `readonly` that reached a class or a reference record was already reported by the parser and never
    // sets the bit, so this cannot fire on one.
    static func IsReadonlyStructDeclaration(state: TypeDeclarationState): bool {
        structDeclaration := state.Declaration as StructDeclaration
        if structDeclaration != null {
            return HasReadonlyModifier(structDeclaration.Modifiers)
        }

        recordDeclaration := state.Declaration as RecordDeclaration
        if recordDeclaration != null && recordDeclaration.IsStruct {
            return HasReadonlyModifier(recordDeclaration.Modifiers)
        }

        return false
    }

    static func HasReadonlyModifier(modifiers: Modifiers): bool {
        return (Convert.ToInt32(modifiers) & Convert.ToInt32(Modifiers.Readonly)) != 0
    }

    // `readonly X: int` sets BOTH `Modifiers.Readonly` and `PropertyModifier.Readonly` (the field parser
    // writes both words), so both are read; `static`, `const` and `init` are the three shapes that are not
    // the mutable instance state this rule is about.
    static func IsReadonlyStructInstanceStateExempt(field: FieldDeclaration): bool {
        modifierBits := Convert.ToInt32(field.Modifiers)
        if (modifierBits & Convert.ToInt32(Modifiers.Readonly)) != 0 {
            return true
        }

        if (modifierBits & Convert.ToInt32(Modifiers.Static)) != 0 {
            return true
        }

        if (modifierBits & Convert.ToInt32(Modifiers.Const)) != 0 {
            return true
        }

        if (modifierBits & Convert.ToInt32(Modifiers.Init)) != 0 {
            return true
        }

        propertyBits := Convert.ToInt32(field.PropertyModifier)
        if (propertyBits & Convert.ToInt32(PropertyModifier.Readonly)) != 0 {
            return true
        }

        return (propertyBits & Convert.ToInt32(PropertyModifier.Init)) != 0
    }

    // THE SQUIGGLE GOES ON THE FIELD NAME, not on the `readonly struct` header: the field is the one
    // thing the developer has to change, and either way out — add the word or drop it from the type — is
    // named, because both are real designs and the compiler cannot know which one was meant.
    func ReportMutableFieldInReadonlyStruct(state: TypeDeclarationState, field: FieldDeclaration) {
        span := spansValue.GetFieldNameDiagnosticSpan(field)
        typeDisplay := TypeName(state)
        header := ReadonlyStructDeclarationKeyword(state) + " " + typeDisplay
        diagnosticsValue.Report(ErrorCode.MutableFieldInReadonlyStruct, "'" + field.Name + "' is a mutable instance field, but '" + typeDisplay + "' is a readonly struct", span.Line, span.Column, "Declare the field 'readonly " + field.Name + ": <type>' so it can only be assigned in a constructor, or drop 'readonly' from 'readonly " + header + "' if the value is meant to change after construction.", span.Length)
    }

    // The declaration keyword the header actually spells, so the suggestion quotes the developer's own
    // line back rather than a normalized one.
    static func ReadonlyStructDeclarationKeyword(state: TypeDeclarationState): string {
        structDeclaration := state.Declaration as StructDeclaration
        if structDeclaration != null && structDeclaration.IsRefStruct {
            return "ref struct"
        }

        recordDeclaration := state.Declaration as RecordDeclaration
        if recordDeclaration != null {
            return "record struct"
        }

        return "struct"
    }

    // AN `override` MUST HAVE A SLOT TO TAKE, AND THE SLOT MUST BE OPEN.
    //
    // `override` is a promise about a BASE member: that one exists with this name, and that it was
    // declared `virtual`, `abstract` or `override` so a derived type may replace it. Neither half was
    // checked before, so `override func Speak()` over a plain base method reported nothing at all and
    // the mistake surfaced — if at all — as an emission decline with no sentence naming the cause.
    //
    // THE WALK IS DELIBERATELY CONSERVATIVE, and silence is its default. It reports only when it can
    // NAME the base surface it searched: a source shape it can read, a CLR type it can reflect over,
    // or the implicit `object` at the end of a source chain. A base that resolves to nothing, to a
    // bare external NAME, or to a generic instantiation whose shape this owner cannot open answers
    // "cannot tell", and a check that cannot tell says nothing — a false `override` error would be
    // far worse than the missing one it replaces.
    //
    // The two faults get two sentences because they are two different mistakes: a member that is not
    // there at all is usually a typo or a signature drift, and a member that is there but sealed shut
    // is a missing `virtual` on the BASE. Both are `NL311` — the fault is in the modifier, not in the
    // name, which is why this is not an undefined-member report.
    func ValidateOverrideTargets(state: TypeDeclarationState) {
        members := TypeMembers(state)
        if members == null {
            return
        }

        declaredBase := DeclaredBaseTypeFor(state)
        for member in members {
            function := member as FunctionDeclaration
            if function != null {
                if ReportAbstractMemberFault(state, function.Name, FunctionHasBody(function), Convert.ToInt32(function.Modifiers), "func", spansValue.GetFunctionNameDiagnosticSpan(function)) {
                    continue
                }

                if HasOverrideModifier(function.Modifiers) {
                    verdict := ClassifyOverrideTarget(declaredBase, function.Name, 0)
                    if verdict == 2 {
                        ReportOverrideTargetFault(function, "is not marked 'virtual', 'abstract' or 'override'", "Mark the base member 'virtual', or drop 'override' from this declaration.")
                        continue
                    }

                    if verdict == 3 {
                        ReportOverrideTargetFault(function, "has no base member of that name", "Check the spelling against the base type, or drop 'override' to declare a new member.")
                        continue
                    }

                    ValidateOverrideAccessibility(declaredBase, function.Name, Convert.ToInt32(function.Modifiers), 0, spansValue.GetFunctionNameDiagnosticSpan(function))
                    ValidateOverrideReturnType(declaredBase, function)
                }

                ValidateAsyncSlotReturn(state, function)
                continue
            }

            property := member as PropertyDeclaration
            if property != null {
                if ValidateInitAndRequiredModifiers(property.Name, Convert.ToInt32(property.Modifiers), spansValue.GetPropertyNameDiagnosticSpan(property)) {
                    continue
                }

                if ReportAbstractMemberFault(state, property.Name, true, Convert.ToInt32(property.Modifiers), "property", spansValue.GetPropertyNameDiagnosticSpan(property)) {
                    continue
                }

                if HasOverrideModifier(property.Modifiers) {
                    propertyVerdict := ClassifyOverridePropertyTarget(declaredBase, property.Name, 0)
                    if propertyVerdict == 2 {
                        ReportOverridePropertyTargetFault(property, "is not marked 'virtual', 'abstract' or 'override'", "Mark the base property 'virtual', or drop 'override' from this declaration.")
                        continue
                    }

                    if propertyVerdict == 3 {
                        ReportOverridePropertyTargetFault(property, "has no base member of that name", "Check the spelling against the base type, or drop 'override' to declare a new property.")
                        continue
                    }

                    if ValidateOverridePropertyType(declaredBase, property.Name, property.Type, spansValue.GetPropertyNameDiagnosticSpan(property)) {
                        continue
                    }

                    ValidateOverrideAccessibility(declaredBase, property.Name, Convert.ToInt32(property.Modifiers), 1, spansValue.GetPropertyNameDiagnosticSpan(property))
                    ValidateGetOnlyOverrideOfAbstractSetter(state, declaredBase, property)
                }

                continue
            }

            field := member as FieldDeclaration
            if field != null {
                if ValidateInitAndRequiredModifiers(field.Name, Convert.ToInt32(field.Modifiers), spansValue.GetFieldNameDiagnosticSpan(field)) {
                    continue
                }

                ValidateFieldInheritanceModifiers(state, declaredBase, field)
                continue
            }

            eventMember := member as EventDeclaration
            if eventMember != null {
                ValidateEventInheritanceModifiers(state, declaredBase, eventMember)
            }
        }
    }

    // AN EVENT'S ACCESSORS ARE METHODS, SO THE THREE INHERITANCE WORDS MEAN ON AN EVENT WHAT THEY
    // MEAN ON A `func`.
    //
    // `virtual` opens a slot for each accessor, `abstract` opens one and supplies no body, `override`
    // reuses the base's. This is C#'s rule and it is now N#'s: an `override` field-like event keeps
    // its OWN handler list, which is exactly why a subscriber reaching it through a base reference
    // runs the override's accessors and therefore the override's storage.
    //
    // WHAT IS STILL REFUSED IS WHAT THE CLR CANNOT EXPRESS, and each refusal names the one thing the
    // reader can change:
    //
    //   * A STATIC event has no slot at all — static members are not dispatched — so none of the three
    //     words can mean anything on one.
    //   * A STRUCT or RECORD STRUCT is sealed by the CLR, so it can neither open a slot nor take one.
    //   * `abstract` needs an abstract class to live in, and a sealed class can open no slot; without
    //     these two the type builder throws ("Type must be declared abstract…") with no line, no
    //     column and no sentence.
    //   * `override` needs a base event of that name whose accessors are open, measured by the same
    //     walk the `func` and property families use.
    //
    // `NL311` throughout, for the same reason a field's three words are: the fault is the MODIFIER,
    // not the name.
    func ValidateEventInheritanceModifiers(state: TypeDeclarationState, declaredBase: TypeInfo?, eventMember: EventDeclaration) {
        modifierBits := Convert.ToInt32(eventMember.Modifiers)
        isOverride := (modifierBits & Convert.ToInt32(Modifiers.Override)) != 0
        isAbstract := (modifierBits & Convert.ToInt32(Modifiers.Abstract)) != 0
        isVirtual := (modifierBits & Convert.ToInt32(Modifiers.Virtual)) != 0
        if !isOverride && !isAbstract && !isVirtual {
            return
        }

        word := "virtual"
        if isAbstract {
            word = "abstract"
        } else if isOverride {
            word = "override"
        }

        if (modifierBits & Convert.ToInt32(Modifiers.Static)) != 0 {
            ReportEventInheritanceModifierFault(eventMember, "'" + eventMember.Name + "' is declared 'static " + word + "', but a static event has no slot to dispatch through", "Drop '" + word + "'. A static event belongs to the type itself, so there is no receiver whose runtime type could select another accessor.")
            return
        }

        if state.Form == 3 {
            ReportEventInheritanceModifierFault(eventMember, "'" + eventMember.Name + "' is declared '" + word + "', but an interface's event is already a slot", "Drop '" + word + "'. Every event an interface declares is a pair of abstract accessors that each implementing type fills.")
            return
        }

        if state.Form != 0 {
            ReportEventInheritanceModifierFault(eventMember, "'" + eventMember.Name + "' is declared '" + word + "', but " + FormWordForInheritance(state) + " cannot take part in inheritance", "Drop '" + word + "'. Move the event to a class if a derived type has to replace it, or expose a `virtual func` the raise goes through.")
            return
        }

        if isAbstract && !IsAbstractClassDeclaration(state) {
            ReportEventInheritanceModifierFault(eventMember, "'" + eventMember.Name + "' is declared 'abstract', but '" + TypeName(state) + "' is not an abstract class", "An abstract event is a pair of slots with no storage, so only an abstract class may declare one. Write 'abstract class " + TypeName(state) + "', or give the event a body-bearing shape by dropping 'abstract'.")
            return
        }

        if (isAbstract || isVirtual) && IsSealedClassDeclaration(state) {
            ReportEventInheritanceModifierFault(eventMember, "'" + eventMember.Name + "' is declared '" + word + "', but '" + TypeName(state) + "' is sealed", "A sealed class has no derived type to open a slot for. Drop 'sealed' from the class, or drop '" + word + "' from the event.")
            return
        }

        if !isOverride {
            return
        }

        verdict := ClassifyOverrideEventTarget(declaredBase, eventMember.Name, 0)
        if verdict == 2 {
            ReportEventInheritanceModifierFault(eventMember, "'" + eventMember.Name + "' is declared 'override', but the base event is not marked 'virtual', 'abstract' or 'override'", "Mark the base event 'virtual', or drop 'override' to declare a new event.")
            return
        }

        if verdict == 3 {
            ReportEventInheritanceModifierFault(eventMember, "'" + eventMember.Name + "' is declared 'override', but the base type has no event of that name", "Check the spelling against the base type, or drop 'override' to declare a new event.")
        }
    }

    // The word the report uses for a form that cannot inherit. Both value forms are sealed by the CLR;
    // an interface is answered before this is reached, because its members are slots already.
    static func FormWordForInheritance(state: TypeDeclarationState): string {
        if state.Form == 1 {
            return "a struct"
        }

        return "a record struct"
    }

    static func IsAbstractClassDeclaration(state: TypeDeclarationState): bool {
        classDeclaration := state.Declaration as ClassDeclaration
        return classDeclaration != null && (Convert.ToInt32(classDeclaration.Modifiers) & Convert.ToInt32(Modifiers.Abstract)) != 0
    }

    static func IsSealedClassDeclaration(state: TypeDeclarationState): bool {
        classDeclaration := state.Declaration as ClassDeclaration
        return classDeclaration != null && (Convert.ToInt32(classDeclaration.Modifiers) & Convert.ToInt32(Modifiers.Sealed)) != 0
    }

    // 0 cannot tell · 1 an overridable base event · 2 a base event whose accessors are shut · 3 no base
    // event of that name. The same shape the `func` and property walks answer in, so the three
    // families report the same way about the same base chain.
    func ClassifyOverrideEventTarget(candidate: TypeInfo?, name: string, depth: int): int {
        if depth > 24 {
            return 0
        }

        if candidate == null {
            // `object` declares no events, so a source chain that names no further base has nothing an
            // event can override. Asked through the reflection walk rather than answered here, so the
            // two stay in step.
            return ClassifyReflectionOverrideEventTarget(typeof(object), name)
        }

        if BuiltInTypes.IsUnknown(candidate) {
            return 0
        }

        reflectionType := candidate as ReflectionTypeInfo
        if reflectionType != null {
            return ClassifyReflectionOverrideEventTarget(reflectionType.Type, name)
        }

        shape := new AnalyzerSourceMemberShape()
        if !declarationContextValue.TryGetSourceMemberShape(candidate, null, out shape) {
            return 0
        }

        declaredVerdict := ClassifyDeclaredOverrideEventTarget(shape.DeclaredMembers, name)
        if declaredVerdict != 0 {
            return declaredVerdict
        }

        if shape.BaseType == null && WritesUnresolvedBase(candidate) {
            return 0
        }

        return ClassifyOverrideEventTarget(shape.BaseType, name, depth + 1)
    }

    // A SOURCE SHAPE'S OWN EVENT MEMBERS. Only events answer: a base FIELD or PROPERTY of the same
    // name is not an event slot, and telling the reader it is would send them to the wrong member.
    static func ClassifyDeclaredOverrideEventTarget(declaredMembers: DeclaredMemberInfo[], name: string): int {
        for declared in declaredMembers {
            if declared.Kind == DeclaredMemberKind.Event && declared.Name == name {
                if declared.IsOverridable {
                    return 1
                }

                return 2
            }
        }

        return 0
    }

    // METADATA'S ANSWER FOR AN EVENT. Virtual-ness lives on the ACCESSORS, exactly as it does for a
    // property: an event is overridable when one of its two accessors is virtual and not final.
    // `GetAddMethod(true)` / `GetRemoveMethod(true)` take the non-public ones, because `protected
    // virtual` is the shape most worth catching.
    static func ClassifyReflectionOverrideEventTarget(clrType: Type, name: string): int {
        flags := BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Instance
        events := clrType.GetEvents(flags)
        found := false
        for candidate in events {
            if candidate.Name == name {
                found = true
                if IsOverridablePropertyAccessor(candidate.GetAddMethod(true)) {
                    return 1
                }

                if IsOverridablePropertyAccessor(candidate.GetRemoveMethod(true)) {
                    return 1
                }
            }
        }

        if found {
            return 2
        }

        return 3
    }

    func ReportEventInheritanceModifierFault(eventMember: EventDeclaration, message: string, suggestion: string) {
        span := spansValue.GetTypeNameDiagnosticSpan(eventMember.Name, eventMember.Line, eventMember.Column)
        diagnosticsValue.Report(ErrorCode.InvalidModifier, message, span.Line, span.Column, suggestion, span.Length)
    }

    // A BARE MEMBER TAKES PART IN INHERITANCE EXACTLY WHEN IT IS AN AUTO-PROPERTY.
    //
    // The parser chooses the declaration form from what FOLLOWS the type and never from the modifiers,
    // so `virtual Label: string`, `abstract Label: string` and `override Label: string` all build a
    // `FieldDeclaration`. What the member BECOMES is `MemberStorageRules`' answer, and the two answers
    // differ completely here:
    //
    //   * an exported instance member of a class is a get/set AUTO-PROPERTY, and an auto-property's
    //     accessors are methods with slots — so the three words mean what C#'s
    //     `public virtual T Name { get; set; }`, `public abstract …` and `public override …` mean. This
    //     is the shape EF Core's lazy-loading proxies override, so it is real interop, not decoration.
    //     The emitter dispatches every in-assembly access through the accessors
    //     (`ColumnarAutoPropertyEmitter`), so an override is honoured everywhere.
    //   * everything else is a CLR FIELD — camelCase or `private` storage, a `static`, `readonly` or
    //     `const` member, any member of a struct, record struct or union — and a field has no slot. An `init`
    //     member is a property, but its declaring type writes its storage directly, which an override
    //     could not intercept. The words were once accepted on all of these in silence, which reads
    //     as a promise the runtime does not keep.
    //
    // `NL311` throughout, for the same reason the override family is: the fault is the MODIFIER, not
    // the name. Each refusal names the one thing that makes the member a slot, or the word to drop.
    func ValidateFieldInheritanceModifiers(state: TypeDeclarationState, declaredBase: TypeInfo?, field: FieldDeclaration) {
        modifierBits := Convert.ToInt32(field.Modifiers)
        isOverride := (modifierBits & Convert.ToInt32(Modifiers.Override)) != 0
        isAbstract := (modifierBits & Convert.ToInt32(Modifiers.Abstract)) != 0
        isVirtual := (modifierBits & Convert.ToInt32(Modifiers.Virtual)) != 0

        // `sealed` CLOSES A SLOT THE MEMBER TOOK, so it means something only beside `override` — C#'s
        // CS0238. Alone it would be dropped in silence, which reads as a promise the metadata does not
        // keep.
        if (modifierBits & Convert.ToInt32(Modifiers.Sealed)) != 0 && !isOverride {
            ReportFieldInheritanceModifierFault(field, "sealed", "but only an 'override' can be sealed", "Write 'sealed override " + field.Name + ": <type>' to close a slot a base class opened, or drop 'sealed'.")
            return
        }

        if !isOverride && !isAbstract && !isVirtual {
            return
        }

        word := "virtual"
        if isAbstract {
            word = "abstract"
        } else if isOverride {
            word = "override"
        }

        span := spansValue.GetFieldNameDiagnosticSpan(field)
        if ReportFieldWithNoSlot(state, field, word, modifierBits) {
            return
        }

        if (isAbstract || isVirtual) && IsSealedClassDeclaration(state) {
            ReportFieldInheritanceModifierFault(field, word, "but '" + TypeName(state) + "' is sealed", "A sealed class has no derived type to open a slot for. Drop 'sealed' from the class, or drop '" + word + "' from '" + field.Name + "'.")
            return
        }

        if isAbstract {
            // AN ABSTRACT PROPERTY HAS NO STORAGE, so there is nothing for an initializer to fill —
            // C#'s CS8050. The derived type's override owns the storage and may initialize it.
            if field.Initializer != null {
                ReportFieldInheritanceModifierFault(field, word, "but an abstract property has no storage for an initializer to fill", "Drop the initializer and give it to the override in the derived type — 'override " + field.Name + ": <type> = <value>' — or drop 'abstract'.")
                return
            }

            if state.Form == 2 {
                ReportFieldInheritanceModifierFault(field, word, "but '" + TypeName(state) + "' is a record, and only an abstract class can hold an abstract slot", "Move '" + field.Name + "' to an abstract class, or write 'virtual' instead — a virtual member keeps the slot open and gives it a default.")
                return
            }

            ReportAbstractMemberFault(state, field.Name, false, modifierBits, "property", span)
            return
        }

        if !isOverride {
            return
        }

        verdict := ClassifyOverridePropertyTarget(declaredBase, field.Name, 0)
        if verdict == 2 {
            ReportFieldInheritanceModifierFault(field, word, "but the base property is not marked 'virtual', 'abstract' or 'override'", "Mark the base property 'virtual', or drop 'override' to declare a new member.")
            return
        }

        if verdict == 3 {
            ReportFieldInheritanceModifierFault(field, word, "but the base type has no property of that name", "Check the spelling against the base type, or drop 'override' to declare a new member.")
            return
        }

        fieldType := field.Type
        if fieldType != null && ValidateOverridePropertyType(declaredBase, field.Name, fieldType, span) {
            return
        }

        // AN AUTO-PROPERTY OVERRIDES BOTH ACCESSORS, so the base must open both — C#'s CS0546. A
        // get-only base slot is overridden with a get-only property, which N# spells with an accessor.
        if verdict == 1 && ClassifyOverridePropertySetter(declaredBase, field.Name, 0) == 2 {
            ReportFieldInheritanceModifierFault(field, word, "but the base property has no setter to override", "A bare '" + field.Name + ": <type>' overrides both the getter and the setter. Override the getter alone with '" + field.Name + ": <type> => <expression>', or give the base property a virtual setter.")
            return
        }

        ValidateOverrideAccessibility(declaredBase, field.Name, modifierBits, 1, span)
    }

    // THE BARE MEMBERS THAT ARE NOT AUTO-PROPERTIES, and so have no slot whatever is written on them.
    // Each gets the sentence that names WHY it is storage, because the way out differs: a casing or
    // visibility change for private storage, dropping `static`/`readonly`/`const`/`init`, or moving the
    // member to a class. Returns whether it reported.
    func ReportFieldWithNoSlot(state: TypeDeclarationState, field: FieldDeclaration, word: string, modifierBits: int): bool {
        if (modifierBits & Convert.ToInt32(Modifiers.Init)) != 0 {
            ReportFieldInheritanceModifierFault(field, word, "but an 'init' member cannot be virtual, abstract or overridden", "Its declaring type writes the storage directly, which an override could not intercept. Drop 'init' so '" + field.Name + "' is a get/set auto-property that can be " + WordAsParticiple(word) + ", or drop '" + word + "'.")
            return true
        }

        if (modifierBits & Convert.ToInt32(Modifiers.Static)) != 0 {
            ReportFieldInheritanceModifierFault(field, word, "but a static member has no slot to dispatch through", "Drop '" + word + "'. A static member belongs to the type itself, so no receiver's runtime type could select another implementation.")
            return true
        }

        if state.Form == 3 {
            ReportFieldInheritanceModifierFault(field, word, "but an interface's value member is already a slot", "Drop '" + word + "'. Every value member an interface declares is a slot each implementing type fills.")
            return true
        }

        // A CLASS AND A RECORD CLASS ARE THE TWO FORMS WITH SLOTS. No N# type derives from a record, but
        // the CLR type is not sealed, so a runtime proxy — EF Core's lazy loading — can override a
        // `virtual` member of one exactly as it overrides a class's.
        if !MemberStorageRules.DeclaresReferenceMembers(state.Declaration) {
            ReportFieldInheritanceModifierFault(field, word, "but " + FormWordForBareMemberInheritance(state) + " cannot take part in inheritance", "Drop '" + word + "', or move '" + field.Name + "' to a class, whose exported members are auto-properties a derived class can override.")
            return true
        }

        if (modifierBits & Convert.ToInt32(Modifiers.Const)) != 0 || (modifierBits & Convert.ToInt32(Modifiers.Readonly)) != 0 {
            storageWord := (modifierBits & Convert.ToInt32(Modifiers.Const)) != 0 ? "const" : "readonly"
            ReportFieldInheritanceModifierFault(field, word, "but a '" + storageWord + "' member is a field, and a field has no slot", "Drop '" + storageWord + "' so '" + field.Name + "' is a get/set auto-property that can be " + WordAsParticiple(word) + ", or drop '" + word + "'.")
            return true
        }

        if !MemberStorageRules.IsAutoPropertyField(state.Declaration, field) {
            ReportFieldInheritanceModifierFault(field, word, "but a camelCase or 'private' member is the type's own storage — a field, which has no slot", "Name it in PascalCase (or write 'protected' or 'public') so it is an auto-property that can be " + WordAsParticiple(word) + ", or drop '" + word + "'.")
            return true
        }

        return false
    }

    static func WordAsParticiple(word: string): string {
        if word == "override" {
            return "overridden"
        }

        if word == "abstract" {
            return "abstract"
        }

        return "virtual"
    }

    // The words for the forms whose bare members are fields.
    static func FormWordForBareMemberInheritance(state: TypeDeclarationState): string {
        if state.Form == 1 {
            return "a struct"
        }

        if state.Form == 2 {
            return "a record struct"
        }

        if state.Form == 4 {
            return "a union"
        }

        if state.Form == 6 {
            return "a struct-of-arrays record"
        }

        return "this type"
    }

    func ReportFieldInheritanceModifierFault(field: FieldDeclaration, modifierName: string, reason: string, suggestion: string) {
        span := spansValue.GetFieldNameDiagnosticSpan(field)
        diagnosticsValue.Report(ErrorCode.InvalidModifier, "'" + field.Name + "' is declared '" + modifierName + "', " + reason, span.Line, span.Column, suggestion, span.Length)
    }

    // ---- `init` AND `required` WHERE THEY CANNOT MEAN ANYTHING ------------------------------------
    //
    // BOTH WORDS ARE PROMISES ABOUT AN OBJECT BEING CREATED, and neither has anything to promise about
    // a member that belongs to the TYPE rather than to a value of it. `static init X: int` has no
    // object initializer to be set from and the CLR has no place to put the marker (C# refuses it as
    // CS8856); `static required X: int` demands something of a creation that never touches it
    // (CS9034); and a `const` field is a compile-time literal that no creation writes at all.
    //
    // `NL311` for the same reason the field family beside it is: the fault is the MODIFIER, and the
    // way out is to drop the word or to make the member an instance member. Returns whether it
    // reported, so the walk does not add a second sentence about the same declaration.
    func ValidateInitAndRequiredModifiers(name: string, modifierBits: int, span: DiagnosticSpan): bool {
        initBit := Convert.ToInt32(Modifiers.Init)
        requiredBit := Convert.ToInt32(Modifiers.Required)
        if (modifierBits & initBit) == 0 && (modifierBits & requiredBit) == 0 {
            return false
        }

        word := "required"
        if (modifierBits & initBit) != 0 {
            word = "init"
        }

        if (modifierBits & Convert.ToInt32(Modifiers.Const)) != 0 {
            diagnosticsValue.Report(ErrorCode.InvalidModifier, "'" + name + "' is declared '" + word + " const', but a const is a compile-time literal that no object creation writes", span.Line, span.Column, "Drop '" + word + "', or drop 'const' and declare '" + name + "' as an ordinary member the creation can set.", span.Length)
            return true
        }

        if (modifierBits & Convert.ToInt32(Modifiers.Static)) != 0 {
            diagnosticsValue.Report(ErrorCode.InvalidModifier, "'" + name + "' is declared '" + word + " static', but '" + word + "' is a promise about an object being created and a static member belongs to the type", span.Line, span.Column, "Drop '" + word + "', or drop 'static' so '" + name + "' belongs to each value and an object initializer can set it.", span.Length)
            return true
        }

        return false
    }

    // ---- `abstract` on a member that has nowhere to be abstract ------------------------------------
    //
    // AN `abstract` MEMBER IS A SLOT WITH NO IMPLEMENTATION, AND A SLOT NEEDS SOMEWHERE TO LIVE.
    //
    // MEASURED, because two different failures hid behind the same word. `class Widget { abstract func
    // Touch() }` reached `TypeBuilder.CreateType` and died there — the whole check printed
    // `Type must be declared abstract if any of its methods are abstract.` with no file, no line and no
    // column, because the CLR refuses a concrete type carrying an abstract slot. And `abstract class
    // Widget { abstract func Touch() { print "hi" } }` was accepted in SILENCE: the emitter treats
    // `abstract` as "this member is its own declaration", so the body the author wrote was dropped and
    // the method emitted as a slot. A dropped body is worse than a refusal, because nothing says so.
    //
    // `NL311` for both, for the reason the field and event families are: the fault is the MODIFIER, and
    // the reader either moves the member or drops the word. Returns whether it reported, so the
    // override walk beside it does not add a second sentence about the same declaration.
    func ReportAbstractMemberFault(state: TypeDeclarationState, name: string, hasBody: bool, modifierBits: int, kindWord: string, span: DiagnosticSpan): bool {
        if (modifierBits & Convert.ToInt32(Modifiers.Abstract)) == 0 {
            return false
        }

        // AN INTERFACE MEMBER IS A SLOT ALREADY — the same sentence the event family answers with,
        // because the reason is the same and a reader who met one should recognise the other.
        if state.Form == 3 {
            ReportAbstractMemberModifierFault(name, "but an interface's " + kindWord + " is already a slot", "Drop 'abstract'. Every member an interface declares without a body is a slot each implementing type fills.", span)
            return true
        }

        if (modifierBits & Convert.ToInt32(Modifiers.Static)) != 0 {
            ReportAbstractMemberModifierFault(name, "but a static " + kindWord + " has no slot to dispatch through", "Drop 'static', or drop 'abstract'. A static member belongs to the type itself, so no receiver's runtime type could select another implementation.", span)
            return true
        }

        if hasBody {
            ReportAbstractMemberModifierFault(name, "but an abstract " + kindWord + " supplies no body", AbstractBodySuggestion(name, kindWord), span)
            return true
        }

        if IsSealedClassDeclaration(state) {
            ReportAbstractMemberModifierFault(name, "but '" + TypeName(state) + "' is sealed", "A sealed class has no derived type to fill the slot. Drop 'sealed' from the class and mark it 'abstract', or drop 'abstract' from '" + name + "'.", span)
            return true
        }

        if !IsAbstractClassDeclaration(state) {
            ReportAbstractMemberModifierFault(name, "but '" + TypeName(state) + "' is not an abstract class", AbstractOwnerSuggestion(state, name), span)
            return true
        }

        return false
    }

    // THE WAY OUT DEPENDS ON WHAT THE MEMBER IS WRITTEN IN. A plain class can simply become abstract; a
    // struct or a record struct is sealed by the CLR and can never carry a slot, so the only move is to
    // a class or an interface.
    func AbstractOwnerSuggestion(state: TypeDeclarationState, name: string): string {
        if state.Form == 0 {
            return "Write 'abstract class " + TypeName(state) + "' so the slot has somewhere to live, or give '" + name + "' a body and drop 'abstract'."
        }

        return "Move '" + name + "' to an abstract class or an interface, or give it a body and drop 'abstract'. The CLR seals " + FormWordForInheritance(state) + ", so it can hold no slot."
    }

    // A PROPERTY WITH ACCESSOR BODIES CANNOT DROP THEM AND STAY A PROPERTY — the body-less spelling of
    // a property is the bare member, `abstract Name: <type>`, which is a get/set slot. That is the
    // suggestion, beside the two other ways to an abstract value: a `func` slot, or an interface, whose
    // value member is a get-only slot every implementer fills.
    static func AbstractBodySuggestion(name: string, kindWord: string): string {
        if kindWord == "property" {
            return "An abstract property is written bare — 'abstract " + name + ": <type>' — and is a get/set slot each derived class fills. For a get-only slot, declare an 'abstract func " + name + "(): <type>' or move '" + name + "' onto an interface the type implements. Otherwise drop 'abstract'."
        }

        return "Remove the body so '" + name + "' is a slot a derived type fills, or drop 'abstract' and keep the implementation. An abstract member's body is never emitted."
    }

    func ReportAbstractMemberModifierFault(name: string, reason: string, suggestion: string, span: DiagnosticSpan) {
        diagnosticsValue.Report(ErrorCode.InvalidModifier, "'" + name + "' is declared 'abstract', " + reason, span.Line, span.Column, suggestion, span.Length)
    }

    // Whether the declaration carries an implementation at all. Either spelling counts: a block body
    // and an expression body are the same promise to a caller.
    static func FunctionHasBody(function: FunctionDeclaration): bool {
        return function.Body != null || function.ExpressionBody != null
    }

    // ---- an `override` that narrows the slot's accessibility ---------------------------------------
    //
    // THE CLR REFUSES TO LOAD A TYPE WHOSE OVERRIDE IS LESS ACCESSIBLE THAN ITS SLOT.
    //
    // MEASURED: `class Base { public virtual func Speak(): string { … } }` with
    // `class Derived: Base { protected override func Speak(): string { … } }` compiled, verified and
    // then threw at the first use — `System.TypeLoadException: Derived method 'Speak' in type 'Derived'
    // … cannot reduce access.` — with no diagnostic anywhere in the build. The word the reader has to
    // change is a MODIFIER, so this is `NL311` like the rest of the family, and the message NAMES the
    // slot's accessibility because that is the fact the source does not show.
    //
    // ONLY NARROWING IS REPORTED. Widening an override loads and runs, so reporting it would refuse a
    // program the runtime accepts; the arbiter here is the CLR, not C#'s stricter `CS0507`.
    func ValidateOverrideAccessibility(declaredBase: TypeInfo?, name: string, modifierBits: int, memberKind: int, span: DiagnosticSpan) {
        slotLevel := OverrideSlotAccessibility(declaredBase, name, memberKind, 0)
        if slotLevel < 0 {
            return
        }

        declaredLevel := DeclaredAccessibilityLevel(name, modifierBits)
        if declaredLevel >= slotLevel {
            return
        }

        slotWord := AccessibilityWord(slotLevel)
        declaredWord := AccessibilityWord(declaredLevel)
        diagnosticsValue.Report(ErrorCode.InvalidModifier, "'" + name + "' is declared '" + declaredWord + " override', but the slot it takes is '" + slotWord + "' — an override cannot narrow the accessibility it inherits", span.Line, span.Column, "Declare '" + name + "' '" + slotWord + "' to match the slot, or leave the base member '" + declaredWord + "'. The CLR refuses to load a type whose override reduces access.", span.Length)
    }

    // THE ACCESSIBILITY THE SLOT WAS OPENED WITH, or -1 for "cannot tell". The walk is the one
    // `ClassifyOverrideTarget` makes — a reflection link answers from metadata, a source link from its
    // own declared members, and an unresolved base stops the walk rather than guessing at `object`.
    func OverrideSlotAccessibility(candidate: TypeInfo?, name: string, memberKind: int, depth: int): int {
        if depth > 24 {
            return -1
        }

        if candidate == null {
            return ReflectionSlotAccessibility(typeof(object), name, memberKind, declarationContextValue.GetFriendGrants())
        }

        if BuiltInTypes.IsUnknown(candidate) {
            return -1
        }

        reflectionType := candidate as ReflectionTypeInfo
        if reflectionType != null {
            return ReflectionSlotAccessibility(reflectionType.Type, name, memberKind, declarationContextValue.GetFriendGrants())
        }

        shape := new AnalyzerSourceMemberShape()
        if !declarationContextValue.TryGetSourceMemberShape(candidate, null, out shape) {
            return -1
        }

        declaredLevel := DeclaredSlotAccessibility(shape.DeclaredMembers, name, memberKind)
        if declaredLevel != 0 {
            return declaredLevel
        }

        if shape.BaseType == null && WritesUnresolvedBase(candidate) {
            return -1
        }

        return OverrideSlotAccessibility(shape.BaseType, name, memberKind, depth + 1)
    }

    // 0 means "this link does not declare it", so the walk continues; anything else is the answer.
    static func DeclaredSlotAccessibility(declaredMembers: DeclaredMemberInfo[], name: string, memberKind: int): int {
        wanted := DeclaredMemberKind.Function
        if memberKind == 1 {
            wanted = DeclaredMemberKind.Property
        }

        for declared in declaredMembers {
            if declared.Kind == wanted && declared.Name == name {
                return DeclaredAccessibilityLevel(declared.Name, declared.DeclaredModifiers)
            }
        }

        return 0
    }

    // METADATA'S ANSWER. A property's accessibility is its ACCESSORS' — the getter decides, and a
    // set-only property is read from its setter — exactly as virtual-ness is read from them.
    static func ReflectionSlotAccessibility(clrType: Type, name: string, memberKind: int, grants: InternalsVisibleToGrants?): int {
        flags := BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Instance
        if memberKind == 1 {
            properties := clrType.GetProperties(flags)
            index := 0
            while index < properties.Length {
                property := properties[index]
                if property.Name == name {
                    getter := property.GetGetMethod(true)
                    if getter != null {
                        return InheritedMethodAccessibilityLevel(getter, IsFriendOfDeclaringAssembly(grants, getter))
                    }

                    setter := property.GetSetMethod(true)
                    if setter != null {
                        return InheritedMethodAccessibilityLevel(setter, IsFriendOfDeclaringAssembly(grants, setter))
                    }

                    return -1
                }

                index = index + 1
            }

            return -1
        }

        methods := clrType.GetMethods(flags)
        index := 0
        while index < methods.Length {
            method := methods[index]
            if method.Name == name && !method.IsSpecialName && method.IsVirtual && !method.IsFinal {
                return InheritedMethodAccessibilityLevel(method, IsFriendOfDeclaringAssembly(grants, method))
            }

            index = index + 1
        }

        return -1
    }

    // WHAT A SLOT DECLARED IN ANOTHER ASSEMBLY IS WORTH HERE, which is not always what its metadata
    // says. `protected internal` (`FamORAssem`) is a UNION: the family half reaches every derived
    // type, the assembly half reaches only the assembly that DECLARED it. Across an assembly
    // boundary the assembly half is unreachable, so what an override inherits is the family half
    // alone — plain `protected`.
    //
    // MEASURED, because the answer decides the rule and C# is not the arbiter here.
    // `System.Linq.Expressions.ExpressionVisitor.VisitExtension` is `protected internal virtual`, and
    // `class Marker: ExpressionVisitor { protected override func VisitExtension(...) }` — the shape
    // every converted OmniSharp handler has, 22 sites in one census — was reported as NARROWING a
    // slot it does not narrow. Emitting the same pair through `Reflection.Emit` and loading it proves
    // the point: `Family` LOADS, `FamORAssem` LOADS, and only `Assembly` and `FamANDAssem` raise
    // `TypeLoadException: … cannot reduce access.` So `protected` is the floor, and this walk stops
    // calling the floor a narrowing.
    //
    // A FRIEND GRANT PUTS THE ASSEMBLY HALF BACK. If the declaring assembly names this compilation in
    // an `InternalsVisibleTo`, its internals ARE reachable from here, the union is whole again, and
    // `protected internal` is what the slot is worth — so `protected override` narrows it, exactly as
    // it does within one assembly. `InternalsVisibleToGrants` is the one owner of that question.
    //
    // `private protected` (`FamANDAssem`) is an INTERSECTION, so the same boundary erases it
    // entirely: without a grant no type outside the declaring assembly can reach the member at all,
    // and there is no accessibility for an override to match. -1 — "cannot tell" — is the honest
    // answer, and it leaves the report to the arm that decides whether the member is an override
    // target in the first place.
    static func InheritedMethodAccessibilityLevel(method: MethodInfo, friendOfDeclaringAssembly: bool): int {
        return InheritedAccessibilityLevel(MethodAccessibilityLevel(method), friendOfDeclaringAssembly)
    }

    // The rule itself, over the ladder alone: `protected internal` loses its assembly half, `private
    // protected` loses everything, and the other four levels do not depend on which assembly asks.
    static func InheritedAccessibilityLevel(level: int, friendOfDeclaringAssembly: bool): int {
        if friendOfDeclaringAssembly {
            return level
        }

        if level == 5 {
            return 4
        }

        if level == 2 {
            return -1
        }

        return level
    }

    // THE FRIEND HALF, ASKED OF THE ONE OWNER OF THE QUESTION. A walk with no grants object behind
    // it — a planner unit test, a bare `new Analyzer()` — is the friend of nothing, which is the
    // same answer `InternalsVisibleToGrants` itself gives an unnamed compilation.
    static func IsFriendOfDeclaringAssembly(grants: InternalsVisibleToGrants?, method: MethodInfo): bool {
        if grants == null {
            return false
        }

        return grants.GrantsAccessToDeclaringAssemblyOf(method)
    }

    // ECMA-335's `MemberAccess` ordering, which is the order the loader itself compares in: 1 private,
    // 2 private protected, 3 internal, 4 protected, 5 protected internal, 6 public.
    static func MethodAccessibilityLevel(method: MethodInfo): int {
        if method.IsPublic {
            return 6
        }

        if method.IsFamilyOrAssembly {
            return 5
        }

        if method.IsFamily {
            return 4
        }

        if method.IsAssembly {
            return 3
        }

        if method.IsFamilyAndAssembly {
            return 2
        }

        return 1
    }

    // THE SAME ANSWER FROM SOURCE, AND IT INCLUDES THE CASING RULE. A member with no visibility word
    // is public when its name is PascalCase and assembly-private when it is camelCase, which is the
    // rule the emitter plans with — reading only the words would call every unannotated member
    // private and report correct programs.
    static func DeclaredAccessibilityLevel(name: string, modifierBits: int): int {
        if (modifierBits & Convert.ToInt32(Modifiers.Public)) != 0 {
            return 6
        }

        if (modifierBits & Convert.ToInt32(Modifiers.Protected)) != 0 && (modifierBits & Convert.ToInt32(Modifiers.Private)) != 0 {
            return 2
        }

        if (modifierBits & Convert.ToInt32(Modifiers.Protected)) != 0 && (modifierBits & Convert.ToInt32(Modifiers.Internal)) != 0 {
            return 5
        }

        if (modifierBits & Convert.ToInt32(Modifiers.Private)) != 0 {
            return 1
        }

        if (modifierBits & Convert.ToInt32(Modifiers.Protected)) != 0 {
            return 4
        }

        if (modifierBits & Convert.ToInt32(Modifiers.Internal)) != 0 {
            return 3
        }

        if name != null && name.Length > 0 && char.IsUpper(name[0]) {
            return 6
        }

        return 3
    }

    static func AccessibilityWord(level: int): string {
        if level == 6 {
            return "public"
        }

        if level == 5 {
            return "protected internal"
        }

        if level == 4 {
            return "protected"
        }

        if level == 3 {
            return "internal"
        }

        if level == 2 {
            return "private protected"
        }

        return "private"
    }

    // A .NET SLOT IS MATCHED BY ITS EXACT RETURN TYPE, AND `Task` IS NOT `ValueTask`.
    //
    // `override async func ExecuteAsync(token: CancellationToken): ValueTask` over
    // `BackgroundService.ExecuteAsync` names a slot that exists, is open and has this arity — and that
    // returns `Task`. The CLR binds the override by exact signature, so this declaration takes no slot
    // at all; it used to reach the emitter and come back as the columnar decline "no overridable base
    // member matches 'ExecuteAsync'", which names neither the base, nor the two task types, nor the
    // fix. An interface implementation fails the same way, and gets the same sentence in the
    // interface's words.
    //
    // ONLY THE WRAPPER IS JUDGED HERE. An UNANNOTATED async member never reaches the report: it takes
    // its family from this very slot (`AnalyzerAsyncReturnFamily`). What remains is a declaration that
    // WRITES the other family, and the fix is the slot's family over the declaration's own result.
    func ValidateAsyncSlotReturn(state: TypeDeclarationState, function: FunctionDeclaration) {
        slot := functionTypeFactoryValue.AsyncSlotFor(function)
        if slot == null || slot.Family < 0 {
            return
        }

        signature := functionTypeFactoryValue.CreateFromDeclaration(function, TypeName(state))
        signatureReturn := signature.ReturnType
        if signatureReturn == null {
            return
        }

        declaredReturn: TypeInfo = signatureReturn
        declaredFamily := AnalyzerAsyncReturnFamily.FamilyOfType(declaredReturn)
        if declaredFamily < 0 || declaredFamily == slot.Family {
            return
        }

        slotFamily := AnalyzerAsyncReturnFamily.FamilyFromOrdinal(slot.Family)
        slotFamilyName := AsyncTaskFamilyFacts.DisplayName(slotFamily)
        declaredText := TypeMismatchDisplay.Display(declaredReturn)
        slotReturn := slot.ReturnType
        slotText := slotFamilyName
        if slotReturn != null {
            slotText = TypeMismatchDisplay.Display(slotReturn)
        }

        suggestedReturn := slotFamilyName
        declaredResult: TypeInfo = BuiltInTypes.Unknown
        if AnalyzerFunctionTypeFactory.TryGetTaskLikeResultTypeInfo(declaredReturn, out declaredResult) {
            suggestedReturn = slotFamilyName + "<" + TypeMismatchDisplay.Display(declaredResult) + ">"
        }

        slotName := ExplicitInterfaceMemberFacts.SimpleNameOf(function.Name)
        relation := "the base member it overrides"
        if slot.IsInterface {
            relation = "the interface member it implements"
        }

        message := "'" + function.Name + "' returns '" + declaredText + "', but " + relation + ", '" + slot.OwnerName + "." + slotName + "', returns '" + slotText + "'"
        suggestion := "Declare the return as ': " + suggestedReturn + "' to match. .NET binds an override or an interface implementation by its exact return type, and '" + slotFamilyName + "' and '" + AsyncTaskFamilyFacts.DisplayName(AnalyzerAsyncReturnFamily.FamilyFromOrdinal(declaredFamily)) + "' are different types. On an 'async' member you can also leave the return unannotated: N# then takes '" + slotFamilyName + "' from '" + slot.OwnerName + "." + slotName + "'."
        span := spansValue.GetFunctionNameDiagnosticSpan(function)
        diagnosticsValue.Report(ErrorCode.TypeMismatch, message, span.Line, span.Column, suggestion, span.Length)
    }

    // THE SQUIGGLE GOES ON THE MEMBER NAME, not on the `override` keyword and not on `func`. The name
    // is the thing the developer either misspelled or must stop calling an override, and it is the
    // span every other declaration-name report in the analyzer already uses.
    func ReportOverrideTargetFault(function: FunctionDeclaration, reason: string, suggestion: string) {
        span := spansValue.GetFunctionNameDiagnosticSpan(function)
        diagnosticsValue.Report(ErrorCode.InvalidModifier, "'" + function.Name + "' is declared 'override', but it " + reason, span.Line, span.Column, suggestion, span.Length)
    }

    // The property sibling, on the same span rule and carrying the same two sentences — the fault a
    // developer made is the same one whether the member is spelled with `func` or with an accessor.
    func ReportOverridePropertyTargetFault(property: PropertyDeclaration, reason: string, suggestion: string) {
        span := spansValue.GetPropertyNameDiagnosticSpan(property)
        diagnosticsValue.Report(ErrorCode.InvalidModifier, "'" + property.Name + "' is declared 'override', but it " + reason, span.Line, span.Column, suggestion, span.Length)
    }

    // `class A : B` WITH `class B : A` BENEATH IT REACHED THE EMITTER AND DIED THERE as an `NL103`
    // columnar decline carrying no code and no line. A base chain that closes on itself is not a type
    // at all — there is no layout to compute, no constructor chain to run, and every walk in the
    // analyzer that follows a base chain has to carry a depth guard because of it. The guards were
    // there; the diagnostic was not.
    //
    // ONLY A CYCLE THROUGH THIS DECLARATION IS REPORTED HERE. A cycle further up the chain belongs to
    // the declaration that closes it, which reports it when its own header is walked — so a class
    // that merely inherits from a broken pair says nothing, and one diagnostic per participating
    // declaration is what `csc` produces for the same program (CS0146, once per class, anchored on
    // the class name).
    //
    // THE WALK STEPS THROUGH `TryGetSourceMemberShape`, not through `BaseClass` directly: a base
    // reference resolves against the file that WROTE it, and a cross-file cycle would otherwise be
    // resolved against the wrong import context.
    func ValidateNoInheritanceCycle(state: TypeDeclarationState) {
        if state.Form == 3 {
            ValidateNoInterfaceInheritanceCycle(state)
            return
        }

        if state.Form != 0 {
            return
        }

        classDeclaration := state.Declaration as ClassDeclaration
        if classDeclaration == null || classDeclaration.BaseClass == null {
            return
        }

        declaredType := state.DeclaredType
        if declaredType == null {
            return
        }

        rootObject := declaredType as object
        root := new HashSet<object>()
        root.Add(rootObject)
        seen := new HashSet<object>()
        seen.Add(rootObject)
        chain := classDeclaration.Name
        current := DeclaredBaseTypeFor(state)
        depth := 0
        while current != null && depth < 24 {
            step := OpenGenericInstantiation(current)
            if step == null || BuiltInTypes.IsUnknown(step) {
                return
            }

            chain = chain + " -> " + InheritanceChainName(step)
            stepObject := step as object
            if root.Contains(stepObject) {
                ReportInheritanceCycleAt(classDeclaration.Name, classDeclaration.Line, classDeclaration.Column, chain)
                return
            }

            // A REPEAT THAT IS NOT THIS DECLARATION is somebody else's cycle, and the walk stops
            // rather than following it forever or reporting a class whose own header is fine.
            if seen.Contains(stepObject) {
                return
            }

            seen.Add(stepObject)
            shape := new AnalyzerSourceMemberShape()
            if !declarationContextValue.TryGetSourceMemberShape(step, null, out shape) {
                return
            }

            current = shape.BaseType
            depth = depth + 1
        }
    }

    func ValidateNoInterfaceInheritanceCycle(state: TypeDeclarationState) {
        interfaceDeclaration := state.Declaration as InterfaceDeclaration
        if interfaceDeclaration == null || interfaceDeclaration.BaseInterfaces.Count == 0 {
            return
        }

        declaredType := state.DeclaredType
        if declaredType == null {
            return
        }

        rootObject := declaredType as object
        seen := new HashSet<object>()
        seen.Add(rootObject)
        shape := new AnalyzerSourceMemberShape()
        if !declarationContextValue.TryGetSourceMemberShape(declaredType, null, out shape) {
            return
        }

        for baseInterface in shape.BaseInterfaces {
            cycleChain := FindInterfaceCycleChain(baseInterface, rootObject, seen, interfaceDeclaration.Name, 0)
            if cycleChain != null {
                ReportInheritanceCycleAt(interfaceDeclaration.Name, interfaceDeclaration.Line, interfaceDeclaration.Column, cycleChain)
                return
            }
        }
    }

    func FindInterfaceCycleChain(candidate: TypeInfo, rootObject: object, seen: HashSet<object>, prefix: string, depth: int): string? {
        if depth >= 24 {
            return null
        }

        step := OpenGenericInstantiation(candidate)
        if step == null || BuiltInTypes.IsUnknown(step) {
            return null
        }

        nextChain := prefix + " -> " + InheritanceChainName(step)
        stepObject := step as object
        if Object.ReferenceEquals(stepObject, rootObject) {
            return nextChain
        }

        if !seen.Add(stepObject) {
            return null
        }

        shape := new AnalyzerSourceMemberShape()
        if !declarationContextValue.TryGetSourceMemberShape(step, null, out shape) {
            return null
        }

        for baseInterface in shape.BaseInterfaces {
            found := FindInterfaceCycleChain(baseInterface, rootObject, seen, nextChain, depth + 1)
            if found != null {
                return found
            }
        }

        return null
    }

    func ReportInheritanceCycle(classDeclaration: ClassDeclaration, chain: string) {
        ReportInheritanceCycleAt(classDeclaration.Name, classDeclaration.Line, classDeclaration.Column, chain)
    }

    func ReportInheritanceCycleAt(typeName: string, line: int, column: int, chain: string) {
        message := "'" + typeName + "' inherits from itself: " + chain
        suggestion := "A base chain must end. Break the cycle — drop one of the `:` clauses, or make one of the links an `interface`, which may be implemented by anything on the chain."
        span := spansValue.GetTypeNameDiagnosticSpan(typeName, line, column)
        diagnosticsValue.Report(ErrorCode.CircularDependency, message, span.Line, span.Column, suggestion, span.Length)
    }

    // The name a chain link is printed under. A source shape answers its own declared name; anything
    // else answers what it renders as, which for a reflection type is the CLR type name.
    static func InheritanceChainName(candidate: TypeInfo): string {
        boxed := candidate as object
        rendered := boxed.ToString()
        if rendered != null {
            return rendered
        }

        return "?"
    }

    // `class Both : Left, Right` OVER TWO CLASSES REACHED THE EMITTER AND DIED THERE as an NL103
    // columnar decline, which names the backend and not the mistake. NL801 has been in the catalog
    // since the codes were written and nothing reported it. N# is a CLR language: a class has exactly
    // one base and any number of interfaces, and that is a rule of the runtime, not a preference.
    //
    // THE PARSER CANNOT ANSWER THIS AND NEVER COULD. `: A, B, C` is split by POSITION — `[0]` to
    // `BaseClass`, the rest to `Interfaces` — so "how many of these are classes" is a question only
    // resolution can answer, and it is asked over BOTH slots as one written list. That is also why the
    // count is what decides rather than the slot: `class X : IFoo, Base` names ONE base class in the
    // wrong position and is not this rule's business.
    //
    // IT RUNS BEFORE THE SEALED RULE. A declaration with two bases has a shape problem, and being told
    // that the second one is also sealed would be a second sentence about the same broken line.
    func ValidateSingleBaseClass(state: TypeDeclarationState) {
        if state.Form != 0 {
            return
        }

        classDeclaration := state.Declaration as ClassDeclaration
        if classDeclaration == null {
            return
        }

        written := WrittenInterfaceReferences(state)
        if written == null || written.Count < 2 {
            return
        }

        firstName := ""
        for reference in written {
            resolved := typeResolverValue.ResolveType(reference)
            if IsBaseClassShape(resolved) {
                name := BaseReferenceName(reference)
                if firstName.Length > 0 {
                    span := BaseReferenceSpan(reference, name, classDeclaration)
                    message := "'" + classDeclaration.Name + "' declares more than one base class: '" + firstName + "' and '" + name + "'"
                    suggestion := "A class has exactly one base class, followed by any number of interfaces. Keep '" + firstName + "' as the base and make '" + name + "' an `interface` that '" + classDeclaration.Name + "' implements, or hold one — give '" + classDeclaration.Name + "' a field `inner: " + name + "`."
                    diagnosticsValue.Report(ErrorCode.MultipleInheritance, message, span.Line, span.Column, suggestion, span.Length)
                    return
                }

                firstName = name
            }
        }
    }

    // WHETHER A RESOLVED BASE-LIST ENTRY OCCUPIES THE ONE BASE-CLASS SLOT. Only a class does: an
    // interface is free, a struct or an enum in a base list is a different fault with a different
    // sentence, and an entry that did not resolve answers no — a count computed from a name nobody
    // could find would report a program whose real problem is `NL201`.
    static func IsBaseClassShape(candidate: TypeInfo?): bool {
        if candidate == null || BuiltInTypes.IsUnknown(candidate) {
            return false
        }

        opened := OpenGenericInstantiation(candidate)
        if opened == null {
            return false
        }

        if (opened as ClassTypeInfo) != null {
            return true
        }

        reflectionType := opened as ReflectionTypeInfo
        if reflectionType == null {
            return false
        }

        clrType := reflectionType.Type
        return clrType.IsClass && !clrType.IsInterface && !clrType.IsValueType
    }

    // `class Derived : Base` WHERE `Base` IS `sealed` WAS ACCEPTED IN SILENCE AND THE WHOLE PROJECT
    // CHECKED CLEAN. NL802 has been in the catalog since the codes were written and nothing reported
    // it: `sealed` is a promise the declaration makes to every reader — "nothing extends this" — and
    // the compiler was not keeping it. The CLR refuses the derivation outright, so what shipped was a
    // program that could not load.
    //
    // THE REPORT IS ANCHORED ON THE BASE NAME, not on the deriving class's header: the base name is
    // the word that has to change, and pointing at `Derived` would send the reader to the wrong line
    // in a file where several classes share one base.
    //
    // IT RUNS BEFORE `ValidateOverrideTargets`, deliberately. A sealed base explains every override
    // fault beneath it, so it must be the first thing said about the declaration.
    func ValidateBaseClassEligibility(state: TypeDeclarationState) {
        if state.Form != 0 {
            return
        }

        classDeclaration := state.Declaration as ClassDeclaration
        if classDeclaration == null {
            return
        }

        declaredBase := classDeclaration.BaseClass
        if declaredBase == null {
            return
        }

        resolved := DeclaredBaseTypeFor(state)
        if resolved == null || BuiltInTypes.IsUnknown(resolved) {
            return
        }

        // THE BASE-CLASS SLOT IS A SYNTACTIC ACCIDENT AND MAY HOLD AN INTERFACE. The parser splits
        // `: A, B, C` by position, so `class R : IDisposable` arrives with an interface here — and an
        // interface is exactly what a class is allowed to write. The interface rules own it.
        if IsInterfaceType(resolved) {
            return
        }

        kind := UnextendableBaseKind(resolved)
        if kind.Length == 0 {
            return
        }

        baseName := BaseReferenceName(declaredBase)
        span := BaseReferenceSpan(declaredBase, baseName, classDeclaration)
        message := "Cannot inherit from '" + baseName + "' because it is a " + kind
        diagnosticsValue.Report(ErrorCode.SealedInheritance, message, span.Line, span.Column, UnextendableBaseSuggestion(kind, baseName, classDeclaration.Name), span.Length)
    }

    // WHICH SHUT SHAPE THIS BASE IS, or "" for every type a class may extend. A closed generic is
    // opened first: `Box<int>` is extendable exactly when `Box<T>` is.
    static func UnextendableBaseKind(candidate: TypeInfo): string {
        opened := OpenGenericInstantiation(candidate)
        if opened == null {
            return ""
        }

        classType := opened as ClassTypeInfo
        if classType != null {
            if classType.IsSealed {
                return "sealed class"
            }

            return ""
        }

        reflectionType := opened as ReflectionTypeInfo
        if reflectionType == null {
            return ""
        }

        clrType := reflectionType.Type
        // A struct, an enum or a delegate in the base slot is a different fault with a different
        // sentence; every one of them is sealed in metadata, and calling them "a sealed class" would
        // name the wrong thing. Only reference types answer here.
        if clrType.IsInterface || clrType.IsValueType || !clrType.IsSealed {
            return ""
        }

        if clrType.IsAbstract {
            return "static class"
        }

        return "sealed class"
    }

    // THE WAY OUT, AND IT MUST COMPILE. A sealed base becomes a FIELD — composition is the answer the
    // reader wants and the one the CLR allows — and a static base is not a base at all.
    static func UnextendableBaseSuggestion(kind: string, baseName: string, derivedName: string): string {
        if kind == "static class" {
            return "A static class has no instances and cannot be a base. Call its members directly, as `" + baseName + ".Member(...)`."
        }

        return "Remove `sealed` from `" + baseName + "` if it is meant to be extended, or hold one instead of inheriting one — give `" + derivedName + "` a field `inner: " + baseName + "`."
    }

    // The written name of a base reference, in the two spellings a base clause can take.
    static func BaseReferenceName(declaredBase: TypeReference): string {
        simpleReference := declaredBase as SimpleTypeReference
        if simpleReference != null {
            return simpleReference.Name
        }

        genericReference := declaredBase as GenericTypeReference
        if genericReference != null {
            return genericReference.Name
        }

        return TypeReferenceFacts.GetDisplayName(declaredBase)
    }

    // Where the squiggle goes. A base reference the parser gave no position — every shape but the two
    // named ones — falls back to the declaring class's own header rather than to line 0, so the
    // diagnostic is always somewhere a reader can open.
    static func BaseReferenceSpan(declaredBase: TypeReference, baseName: string, classDeclaration: ClassDeclaration): DiagnosticSpan {
        simpleReference := declaredBase as SimpleTypeReference
        if simpleReference != null && simpleReference.Line > 0 {
            return new DiagnosticSpan(simpleReference.Line, simpleReference.Column, Math.Max(1, baseName.Length))
        }

        genericReference := declaredBase as GenericTypeReference
        if genericReference != null && genericReference.Line > 0 {
            return new DiagnosticSpan(genericReference.Line, genericReference.Column, Math.Max(1, baseName.Length))
        }

        return new DiagnosticSpan(classDeclaration.Line, classDeclaration.Column, Math.Max(1, classDeclaration.Name.Length))
    }

    // THE BASE THIS DECLARATION WRITES, or `null` for every form that writes none. A class with no
    // `:` clause, a struct and a record all still INHERIT — from `object` or `ValueType` — and `null`
    // here means exactly that: walk to the implicit root rather than give up.
    func DeclaredBaseTypeFor(state: TypeDeclarationState): TypeInfo? {
        if state.Form != 0 {
            return null
        }

        classDeclaration := state.Declaration as ClassDeclaration
        if classDeclaration == null {
            return null
        }

        declaredBase := classDeclaration.BaseClass
        if declaredBase == null {
            return null
        }

        return typeResolverValue.ResolveType(declaredBase)
    }

    // 0 cannot tell · 1 an overridable base member · 2 a base member that is sealed shut · 3 no base
    // member of that name. The depth guard is the cycle brake: a base chain that closes on itself is
    // a separate diagnostic's problem, and this walk must not hang on it.
    func ClassifyOverrideTarget(candidate: TypeInfo?, name: string, depth: int): int {
        if depth > 24 {
            return 0
        }

        if candidate == null {
            return ClassifyObjectOverrideTarget(name)
        }

        if BuiltInTypes.IsUnknown(candidate) {
            return 0
        }

        reflectionType := candidate as ReflectionTypeInfo
        if reflectionType != null {
            return ClassifyReflectionOverrideTarget(reflectionType.Type, name)
        }

        shape := new AnalyzerSourceMemberShape()
        if !declarationContextValue.TryGetSourceMemberShape(candidate, null, out shape) {
            return 0
        }

        declaredVerdict := ClassifyDeclaredOverrideTarget(shape.DeclaredMembers, name)
        if declaredVerdict != 0 {
            return declaredVerdict
        }

        // A SHAPE THAT WROTE A BASE THE CONTEXT COULD NOT RESOLVE IS NOT A SHAPE THAT ENDS AT
        // `object`. Walking on to the implicit root would search a surface this class does not
        // actually inherit and report a member that is virtual one link further up, so an unresolved
        // `:` clause answers "cannot tell" instead.
        if shape.BaseType == null && WritesUnresolvedBase(candidate) {
            return 0
        }

        return ClassifyOverrideTarget(shape.BaseType, name, depth + 1)
    }

    // WHETHER A DECLARED SHAPE NAMES A BASE THAT WAS NOT RESOLVED. Only a class can write one, and
    // the shape reports the RESOLVED base — so a written-but-null pair is exactly a resolution
    // failure rather than an absent clause.
    static func WritesUnresolvedBase(candidate: TypeInfo): bool {
        classType := candidate as ClassTypeInfo
        if classType == null {
            return false
        }

        return classType.BaseClass != null
    }

    // A SOURCE SHAPE'S OWN FUNCTION MEMBERS. Only functions answer: a field or a property of the same
    // name is not a method slot, and letting one answer would turn a real fault into silence. The
    // FIRST function of the name decides, because overloads of one name share one virtual-ness in
    // every shape this walk can read.
    static func ClassifyDeclaredOverrideTarget(declaredMembers: DeclaredMemberInfo[], name: string): int {
        for declared in declaredMembers {
            if declared.Kind == DeclaredMemberKind.Function && declared.Name == name {
                if declared.IsOverridable {
                    return 1
                }

                return 2
            }
        }

        return 0
    }

    // METADATA'S ANSWER. `GetMethods` already walks the CLR chain, so one call settles the whole
    // remaining base surface. `NonPublic` is in the flags because `protected virtual` is the shape
    // most worth catching; a method that is virtual but FINAL (a sealed override) is closed, not open.
    static func ClassifyReflectionOverrideTarget(clrType: Type, name: string): int {
        flags := BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Instance
        methods := clrType.GetMethods(flags)
        found := false
        for method in methods {
            if method.Name == name && !method.IsSpecialName {
                found = true
                if method.IsVirtual && !method.IsFinal {
                    return 1
                }
            }
        }

        if found {
            return 2
        }

        return 3
    }

    // THE IMPLICIT ROOT. A source chain that names no further base ends at `object`, whose only open
    // slots are `ToString`, `Equals` and `GetHashCode` — `GetType` is not virtual, which is why
    // `override func GetType()` is a real fault rather than a tolerated one.
    static func ClassifyObjectOverrideTarget(name: string): int {
        return ClassifyReflectionOverrideTarget(typeof(object), name)
    }

    // ---- a declared interface that the type does not implement ------------------------------------
    //
    // NOTHING EVER CHECKED THIS. `interface Greeter { func Greet(): string }` with
    // `class English : Greeter { }` beneath it reported nothing at all, and neither did
    // `class Resource : IDisposable { }` or `struct Point : Greeter { }`. A declared interface is a
    // promise to callers; an unkept one is a type that cannot satisfy the calls its own declaration
    // invites.
    //
    // WHERE THE INTERFACES ARE IS A SYNTACTIC ACCIDENT AND THIS RULE UNDOES IT. The parser splits a
    // class's `: A, B, C` by POSITION — `[0]` to `BaseClass`, the rest to `Interfaces` — so a class
    // whose only base entry is an interface carries it in the base-CLASS slot. Both slots are read
    // here and each is kept only if it RESOLVES to an interface, which is the semantic question the
    // parser could not answer. A struct and a record have no base-class slot at all, so for them the
    // list is already pure.
    //
    // N# HAS ONLY IMPLICIT IMPLEMENTATION. There is no explicit-interface-implementation syntax in the
    // grammar, in the parser or in the documentation, so a member satisfies an interface by NAME —
    // there is no second, differently-spelled way to satisfy one that this walk could miss.
    // EXPLICIT INTERFACE IMPLEMENTATIONS. The rules live in their own owner because all five of them
    // share one input — the written interface list resolved to its inherited closure — and because a
    // qualified member name is a language surface of its own, not a case of the completeness walk.
    func ValidateExplicitInterfaceImplementations(state: TypeDeclarationState) {
        if state.Form == 3 {
            return
        }

        validator := new AnalyzerExplicitInterfaceImplementation(diagnosticsValue, typeResolverValue)
        validator.Validate(DeclaredTypeNameFor(state), TypeMembers(state), WrittenInterfaceReferences(state))
    }

    func ValidateInterfaceImplementations(state: TypeDeclarationState) {
        if state.Form == 3 {
            return
        }

        if IsAbstractDeclaration(state) {
            return
        }

        declaredInterfaces := DeclaredInterfacesFor(state)
        if declaredInterfaces.Count == 0 {
            return
        }

        // WHAT THE TYPE SUPPLIES INCLUDES WHAT IT INHERITS. A base class that already implements the
        // member discharges the obligation, so the supply set is this type's own members plus every
        // member of its base-class chain — collected with the same tolerance for an unreadable link
        // that the abstract walk uses, except that here an unreadable base means "cannot tell" for the
        // whole type rather than a partial answer.
        suppliedFunctions := new HashSet<string>(StringComparer.Ordinal)
        suppliedValues := new HashSet<string>(StringComparer.Ordinal)
        CollectSuppliedMemberNames(state, suppliedFunctions, suppliedValues)

        baseType := DeclaredBaseTypeFor(state)
        if baseType != null && !IsInterfaceType(baseType) {
            if !CollectInheritedMemberNames(baseType, suppliedFunctions, suppliedValues, 0) {
                return
            }
        }

        missing := new List<string>()
        for declaredInterface in declaredInterfaces {
            if !CollectUnimplementedInterfaceMembers(declaredInterface, suppliedFunctions, suppliedValues, missing, 0) {
                return
            }
        }

        if missing.Count == 0 {
            return
        }

        ReportUnimplementedInterfaceMembers(state, missing)
    }

    // THE DECLARED INTERFACES, RESOLVED AND FILTERED BY KIND. An entry that does not resolve, or that
    // resolves to something that is not an interface, is dropped rather than guessed at — an
    // unresolved name is `NL201`'s business and a base CLASS is the abstract walk's.
    func DeclaredInterfacesFor(state: TypeDeclarationState): List<TypeInfo> {
        resolved := new List<TypeInfo>()
        written := WrittenInterfaceReferences(state)
        if written == null {
            return resolved
        }

        for reference in written {
            candidate := typeResolverValue.ResolveType(reference)
            if candidate != null && IsInterfaceType(candidate) {
                resolved.Add(candidate)
            }
        }

        return resolved
    }

    // The written list, including a class's base-CLASS slot — see the banner: the split is positional,
    // so the slot may hold an interface and the filter above is what decides.
    func WrittenInterfaceReferences(state: TypeDeclarationState): List<TypeReference>? {
        classDeclaration := state.Declaration as ClassDeclaration
        if classDeclaration != null {
            written := new List<TypeReference>()
            declaredBase := classDeclaration.BaseClass
            if declaredBase != null {
                written.Add(declaredBase)
            }

            for reference in classDeclaration.Interfaces {
                written.Add(reference)
            }

            return written
        }

        structDeclaration := state.Declaration as StructDeclaration
        if structDeclaration != null {
            return structDeclaration.Interfaces
        }

        recordDeclaration := state.Declaration as RecordDeclaration
        if recordDeclaration != null {
            return recordDeclaration.Interfaces
        }

        return null
    }

    static func IsInterfaceType(candidate: TypeInfo): bool {
        opened := OpenGenericInstantiation(candidate)
        if opened == null {
            return false
        }

        if (opened as InterfaceTypeInfo) != null {
            return true
        }

        reflectionType := opened as ReflectionTypeInfo
        if reflectionType != null {
            return reflectionType.Type.IsInterface
        }

        return false
    }

    // A CLOSED GENERIC IS A WRAPPER, AND THE MEMBER NAMES ARE ON THE DEFINITION. `IComparable<Version2>`
    // resolves to a `GenericTypeInfo` whose `GenericDefinition` is the interface itself, and every
    // question this family asks — is it an interface, what does it require — is answered by NAME, which
    // no type argument can change. So the wrapper is opened once, here, and both callers work on what
    // comes out. A wrapper with no definition is not opened and answers "cannot tell", which is why
    // this returns null rather than the wrapper.
    static func OpenGenericInstantiation(candidate: TypeInfo): TypeInfo? {
        generic := candidate as GenericTypeInfo
        if generic == null {
            return candidate
        }

        return generic.GenericDefinition
    }

    // Whether the DECLARATION carries `abstract`. An abstract class may leave an interface member to
    // its subclasses, exactly as it may leave an abstract member — and a struct or record can never be
    // abstract, so the question only has a class answer.
    func IsAbstractDeclaration(state: TypeDeclarationState): bool {
        classDeclaration := state.Declaration as ClassDeclaration
        if classDeclaration == null {
            return false
        }

        return (Convert.ToInt32(classDeclaration.Modifiers) & Convert.ToInt32(Modifiers.Abstract)) != 0
    }

    // WHAT THIS TYPE ITSELF SUPPLIES. Functions go in one set and VALUE members — fields and properties
    // together — in the other, because N# does not make the caller choose: an interface's value member
    // is written bare (`Id: int`, which the AST calls a field) and an implementer may spell it bare or
    // with an accessor. Splitting those two into different slots would report correct programs.
    func CollectSuppliedMemberNames(state: TypeDeclarationState, suppliedFunctions: HashSet<string>, suppliedValues: HashSet<string>) {
        members := TypeMembers(state)
        if members != null {
            AddDeclaredMemberNames(members, suppliedFunctions, suppliedValues)
        }

        primaryParameters := PrimaryConstructorParameters(state)
        if primaryParameters != null {
            for parameter in primaryParameters {
                suppliedValues.Add(parameter.Name)
            }
        }
    }

    // A record's positional parameters ARE its members, which is why they are counted above.
    static func AddDeclaredMemberNames(members: List<Declaration>, suppliedFunctions: HashSet<string>, suppliedValues: HashSet<string>) {
        for member in members {
            function := member as FunctionDeclaration
            if function != null {
                suppliedFunctions.Add(function.Name)
                // AN EXPLICIT IMPLEMENTATION SUPPLIES THE SLOT IT NAMES, and its key is the QUALIFIED
                // spelling — which is what keeps it off the type's own surface. The completeness walk
                // asks by the interface member's own name, so the simple half is supplied as well or a
                // correctly implemented interface would read as unimplemented.
                if ExplicitInterfaceMemberFacts.IsExplicitMemberName(function.Name) {
                    suppliedFunctions.Add(ExplicitInterfaceMemberFacts.SimpleNameOf(function.Name))
                }

                continue
            }

            property := member as PropertyDeclaration
            if property != null {
                suppliedValues.Add(property.Name)
                if ExplicitInterfaceMemberFacts.IsExplicitMemberName(property.Name) {
                    suppliedValues.Add(ExplicitInterfaceMemberFacts.SimpleNameOf(property.Name))
                }

                continue
            }

            field := member as FieldDeclaration
            if field != null {
                suppliedValues.Add(field.Name)
                continue
            }

            // AN EVENT SUPPLIES A NAME LIKE ANY OTHER VALUE MEMBER. It is what fills an interface's
            // event slot, and it is not a `FieldDeclaration` in the model, so it needs its own arm.
            eventMember := member as EventDeclaration
            if eventMember != null {
                suppliedValues.Add(eventMember.Name)
            }
        }
    }

    // THE BASE-CLASS CHAIN'S CONTRIBUTION. Returns false for "cannot tell", which abandons the whole
    // report — a supply set missing a link would accuse a type of not implementing what its base does.
    func CollectInheritedMemberNames(candidate: TypeInfo?, suppliedFunctions: HashSet<string>, suppliedValues: HashSet<string>, depth: int): bool {
        if depth > 24 {
            return false
        }

        if candidate == null {
            return true
        }

        if BuiltInTypes.IsUnknown(candidate) {
            return false
        }

        reflectionType := candidate as ReflectionTypeInfo
        if reflectionType != null {
            CollectReflectedMemberNames(reflectionType.Type, suppliedFunctions, suppliedValues)
            return true
        }

        shape := new AnalyzerSourceMemberShape()
        if !declarationContextValue.TryGetSourceMemberShape(candidate, null, out shape) {
            return false
        }

        declaredMembers := shape.DeclaredMembers
        for declared in declaredMembers {
            if declared.Kind == DeclaredMemberKind.Function {
                suppliedFunctions.Add(declared.Name)
            } else {
                if declared.Kind == DeclaredMemberKind.Property || declared.Kind == DeclaredMemberKind.Field || declared.Kind == DeclaredMemberKind.Event {
                    suppliedValues.Add(declared.Name)
                }
            }
        }

        if shape.BaseType == null && WritesUnresolvedBase(candidate) {
            return false
        }

        return CollectInheritedMemberNames(shape.BaseType, suppliedFunctions, suppliedValues, depth + 1)
    }

    // One `GetMethods`/`GetProperties` pair settles a CLR base chain, the same way it does for the
    // abstract walk. An abstract member of a CLR base supplies nothing — it is a slot, not a body — so
    // it is excluded here or a `class X : Stream, IDisposable` would look as if `Stream` had implemented
    // whatever names happened to match.
    //
    // MATCHING IS BY NAME, AND OVERLOADS ARE THE MEASURED LIMIT OF THAT. `Stream.Read` has two
    // declarations — `Read(byte[], int, int)` is abstract, `Read(Span<byte>)` is concrete — so the name
    // counts as SUPPLIED here even though one overload is a slot. That is the UNDER-reporting direction,
    // deliberately: this family's worst failure is the correct program it rejects, not the fault it
    // misses. It is also unreachable from N# source, which cannot spell overloads in a class body at
    // all (a class with overloaded methods does not parse).
    static func CollectReflectedMemberNames(clrType: Type, suppliedFunctions: HashSet<string>, suppliedValues: HashSet<string>) {
        flags := BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Instance
        methods := clrType.GetMethods(flags)
        for method in methods {
            if !method.IsSpecialName && !method.IsAbstract {
                suppliedFunctions.Add(method.Name)
            }
        }

        properties := clrType.GetProperties(flags)
        for property in properties {
            if !IsAbstractPropertyAccessor(property.GetGetMethod(true)) && !IsAbstractPropertyAccessor(property.GetSetMethod(true)) {
                suppliedValues.Add(property.Name)
            }
        }

        // A CONCRETE base's events supply their names too, for the same reason its properties do.
        events := clrType.GetEvents(flags)
        for eventMember in events {
            if !IsAbstractPropertyAccessor(eventMember.GetAddMethod(true)) && !IsAbstractPropertyAccessor(eventMember.GetRemoveMethod(true)) {
                suppliedValues.Add(eventMember.Name)
            }
        }
    }

    // AN INTERFACE'S REQUIREMENTS, INCLUDING THE ONES IT INHERITS. `IEnumerable<T>` requires
    // `IEnumerable`'s member too, so the base-interface list is walked as well; a name already supplied
    // is recorded so two interfaces demanding the same member report it once.
    func CollectUnimplementedInterfaceMembers(candidate: TypeInfo?, suppliedFunctions: HashSet<string>, suppliedValues: HashSet<string>, missing: List<string>, depth: int): bool {
        if depth > 24 {
            return false
        }

        if candidate == null {
            return true
        }

        if BuiltInTypes.IsUnknown(candidate) {
            return false
        }

        opened := OpenGenericInstantiation(candidate)
        if opened == null {
            return false
        }

        reflectionType := opened as ReflectionTypeInfo
        if reflectionType != null {
            CollectReflectedInterfaceRequirements(reflectionType.Type, suppliedFunctions, suppliedValues, missing)
            return true
        }

        shape := new AnalyzerSourceMemberShape()
        if !declarationContextValue.TryGetSourceMemberShape(opened, null, out shape) {
            return false
        }

        declaredMembers := shape.DeclaredMembers
        for declaredMember in declaredMembers {
            RequireInterfaceMember(declaredMember, suppliedFunctions, suppliedValues, missing)
        }

        return CollectSourceBaseInterfaceRequirements(opened, suppliedFunctions, suppliedValues, missing, depth)
    }

    // A source interface's own `: A, B` list. Each is resolved and walked; one that does not resolve to
    // an interface answers "cannot tell" for the whole report rather than being skipped, because a
    // requirement that was not read is not a requirement that was met.
    func CollectSourceBaseInterfaceRequirements(candidate: TypeInfo, suppliedFunctions: HashSet<string>, suppliedValues: HashSet<string>, missing: List<string>, depth: int): bool {
        interfaceType := candidate as InterfaceTypeInfo
        if interfaceType == null {
            return true
        }

        baseInterfaces := interfaceType.BaseInterfaces
        for baseInterface in baseInterfaces {
            resolved := typeResolverValue.ResolveType(baseInterface)
            if resolved == null {
                return false
            }

            if !CollectUnimplementedInterfaceMembers(resolved, suppliedFunctions, suppliedValues, missing, depth + 1) {
                return false
            }
        }

        return true
    }

    // A MEMBER WITH A BODY IS A DEFAULT IMPLEMENTATION AND REQUIRES NOTHING. Everything else is a slot
    // the implementer must fill.
    //
    // THIS ONE LINE IS WHAT THE FIRST CENSUS FOUND. `examples/06-classes-and-records/RecordsAndInterfaces.nl`
    // writes `interface IShape { func GetArea(): double; func Describe(): string { … } }` and a `Circle`
    // that implements only `GetArea` — CORRECT N#, because `Describe` comes with its body. Without the
    // body test the rule accused it, which is exactly the failure mode this family fears most: the
    // correct program it rejects, not the fault it misses. The example is right and stays as written.
    static func RequireInterfaceMember(declared: DeclaredMemberInfo, suppliedFunctions: HashSet<string>, suppliedValues: HashSet<string>, missing: List<string>) {
        if declared.HasBody {
            if declared.Kind == DeclaredMemberKind.Function {
                suppliedFunctions.Add(declared.Name)
            } else {
                suppliedValues.Add(declared.Name)
            }

            return
        }

        if declared.Kind == DeclaredMemberKind.Function {
            if suppliedFunctions.Add(declared.Name) {
                missing.Add(declared.Name)
            }

            return
        }

        if declared.Kind == DeclaredMemberKind.Property || declared.Kind == DeclaredMemberKind.Field || declared.Kind == DeclaredMemberKind.Event {
            if suppliedValues.Add(declared.Name) {
                missing.Add(declared.Name)
            }
        }
    }

    // A CLR INTERFACE'S REQUIREMENTS. `GetMethods` on an interface returns its own members only, so the
    // inherited ones come from `GetInterfaces`, which flattens the whole set — one call, no walk.
    // Property accessors are `IsSpecialName` and are excluded from the method half so a property is
    // demanded once, under its own name, rather than twice as `get_X`/`set_X`.
    static func CollectReflectedInterfaceRequirements(clrType: Type, suppliedFunctions: HashSet<string>, suppliedValues: HashSet<string>, missing: List<string>) {
        AddReflectedInterfaceMembers(clrType, suppliedFunctions, suppliedValues, missing)
        inherited := clrType.GetInterfaces()
        for inheritedItem in inherited {
            AddReflectedInterfaceMembers(inheritedItem, suppliedFunctions, suppliedValues, missing)
        }
    }

    static func AddReflectedInterfaceMembers(clrType: Type, suppliedFunctions: HashSet<string>, suppliedValues: HashSet<string>, missing: List<string>) {
        flags := BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Instance
        methods := clrType.GetMethods(flags)
        for method in methods {
            if !method.IsSpecialName && method.IsAbstract {
                if suppliedFunctions.Add(method.Name) {
                    missing.Add(method.Name)
                }
            }
        }

        properties := clrType.GetProperties(flags)
        for property in properties {
            if IsAbstractPropertyAccessor(property.GetGetMethod(true)) || IsAbstractPropertyAccessor(property.GetSetMethod(true)) {
                if suppliedValues.Add(property.Name) {
                    missing.Add(property.Name)
                }
            }
        }

        // AN EVENT A CLR INTERFACE DECLARES — `INotifyPropertyChanged.PropertyChanged` is the one every
        // reader meets. Its accessors are `SpecialName` and are skipped by the method walk on purpose,
        // so the event is demanded once under its own name rather than twice as `add_`/`remove_`.
        events := clrType.GetEvents(flags)
        for eventMember in events {
            if IsAbstractPropertyAccessor(eventMember.GetAddMethod(true)) || IsAbstractPropertyAccessor(eventMember.GetRemoveMethod(true)) {
                if suppliedValues.Add(eventMember.Name) {
                    missing.Add(eventMember.Name)
                }
            }
        }
    }

    // The same one-diagnostic-with-a-list rule the abstract report uses, in the interface's words. The
    // squiggle goes on the TYPE NAME for the same reason: the type is what is incomplete.
    func ReportUnimplementedInterfaceMembers(state: TypeDeclarationState, missing: List<string>) {
        typeName := DeclaredTypeNameFor(state)
        names := ""
        index := 0
        while index < missing.Count {
            if index > 0 {
                names = names + ", "
            }

            names = names + "'" + missing[index] + "'"
            index = index + 1
        }

        message := "'" + typeName + "' declares an interface but does not implement its member " + names
        suggestion := "Implement it in '" + typeName + "', inherit it from a base class, or drop the interface from the declaration."
        if missing.Count > 1 {
            message = "'" + typeName + "' declares an interface but does not implement " + missing.Count.ToString() + " of its members: " + names
            suggestion = "Implement all " + missing.Count.ToString() + " in '" + typeName + "', inherit them from a base class, or drop the interface from the declaration."
        }

        span := spansValue.GetTypeNameDiagnosticSpan(typeName, state.Declaration.Line, state.Declaration.Column)
        diagnosticsValue.Report(ErrorCode.InterfaceMemberNotImplemented, message, span.Line, span.Column, suggestion, span.Length)
    }

    func DeclaredTypeNameFor(state: TypeDeclarationState): string {
        classDeclaration := state.Declaration as ClassDeclaration
        if classDeclaration != null {
            return classDeclaration.Name
        }

        structDeclaration := state.Declaration as StructDeclaration
        if structDeclaration != null {
            return structDeclaration.Name
        }

        recordDeclaration := state.Declaration as RecordDeclaration
        if recordDeclaration != null {
            return recordDeclaration.Name
        }

        return "<unknown>"
    }

    // ---- an inherited abstract member that nobody implemented -------------------------------------
    //
    // A CONCRETE CLASS MUST CARRY EVERY ABSTRACT MEMBER IT INHERITS, AND N# LET ONE OUT THE DOOR.
    // `abstract class Shape { abstract Area: double => … }` with `class Circle : Shape { }` beneath it
    // reported nothing at all and EMITTED — a concrete type with an unimplemented abstract slot, which
    // is the CS0534 family and a language-correctness hole rather than a style rule. The method
    // spelling was equally silent.
    //
    // THE REPORT IS ONE DIAGNOSTIC NAMING EVERY MISSING MEMBER, not one per member. A half-written
    // subclass is a single mistake with a list attached, and three separate squiggles on the same class
    // header would read as three unrelated problems.
    //
    // SILENCE REMAINS THE DEFAULT, and here it is stricter than in the override rule: if ANY link in
    // the base chain cannot be opened, the whole check abandons rather than reporting the members it
    // did manage to see — a missing set computed from half a chain is not a missing set. Four shapes
    // are exempt outright: a type with no written base (it inherits `object`, which is concrete), an
    // ABSTRACT derived class (it may pass the obligation down), any non-class form, and a base clause
    // that did not resolve.
    //
    // MATCHING IS BY NAME AND KIND. A function answers a function and a property answers a property,
    // because a field named `Area` does not implement `abstract func Area()` and silencing on it would
    // be worse than the report. Overloads are not distinguished — a class with overloaded methods does
    // not parse in N# today, so a name is a slot for every source shape this walk can read.
    func ValidateAbstractMemberImplementations(state: TypeDeclarationState) {
        if state.Form != 0 {
            return
        }

        classDeclaration := state.Declaration as ClassDeclaration
        if classDeclaration == null {
            return
        }

        if (Convert.ToInt32(classDeclaration.Modifiers) & Convert.ToInt32(Modifiers.Abstract)) != 0 {
            return
        }

        declaredBase := DeclaredBaseTypeFor(state)
        if declaredBase == null {
            return
        }

        // A CLASS'S FIRST BASE-LIST ENTRY IS NOT NECESSARILY A CLASS. The parser splits `: A, B, C`
        // syntactically — `[0]` becomes `BaseClass` and the rest `Interfaces` — so `class R : IDisposable`
        // arrives here with an INTERFACE in the base-class slot. Reporting it as an unimplemented
        // ABSTRACT MEMBER would be the wrong sentence for the right fault; the interface rule below owns
        // it, and this walk steps aside. (Measured: before this guard, `class Resource : IDisposable {}`
        // answered NL324 "does not implement inherited abstract member 'Dispose'".)
        if IsInterfaceType(declaredBase) {
            return
        }

        seenFunctions := new HashSet<string>(StringComparer.Ordinal)
        seenProperties := new HashSet<string>(StringComparer.Ordinal)
        seenEvents := new HashSet<string>(StringComparer.Ordinal)
        hiding := new HashSet<string>(StringComparer.Ordinal)
        CollectDeclaredMemberNames(state, seenFunctions, seenProperties, seenEvents, hiding)

        missing := new List<string>()
        if !CollectUnimplementedAbstractMembers(declaredBase, seenFunctions, seenProperties, seenEvents, missing, 0) {
            return
        }

        if missing.Count == 0 {
            return
        }

        ReportUnimplementedAbstractMembers(classDeclaration, missing, hiding)
    }

    // WHAT THIS TYPE ITSELF BRINGS. Only a member written `override` fills an inherited abstract slot.
    // A member of the same name WITHOUT the word declares a NEW member beside the abstract one — the
    // CLR binds a slot only through an override — so the concrete class still has an abstract method
    // with no body, and the runtime refuses to load it the first time it is touched (`TypeLoadException:
    // Method 'Speak' in type 'Dog' … does not have an implementation`). C# reports that class as CS0534
    // too. Such a member is remembered in `hiding`, so the report can name the missing word.
    func CollectDeclaredMemberNames(state: TypeDeclarationState, seenFunctions: HashSet<string>, seenProperties: HashSet<string>, seenEvents: HashSet<string>, hiding: HashSet<string>) {
        members := TypeMembers(state)
        if members == null {
            return
        }

        for member in members {
            function := member as FunctionDeclaration
            if function != null {
                RecordOwnMember(function.Name, function.Modifiers, seenFunctions, hiding)
                continue
            }

            property := member as PropertyDeclaration
            if property != null {
                RecordOwnMember(property.Name, property.Modifiers, seenProperties, hiding)
                continue
            }

            // A bare member that `MemberStorageRules` makes an auto-property is a property here too —
            // `override Name: string` fills `abstract Name: string`. A field of the same name does not.
            field := member as FieldDeclaration
            if field != null {
                if MemberStorageRules.IsAutoPropertyField(state.Declaration, field) {
                    RecordOwnMember(field.Name, field.Modifiers, seenProperties, hiding)
                }
                continue
            }

            eventMember := member as EventDeclaration
            if eventMember != null {
                RecordOwnMember(eventMember.Name, eventMember.Modifiers, seenEvents, hiding)
            }
        }
    }

    static func RecordOwnMember(name: string, modifiers: Modifiers, seen: HashSet<string>, hiding: HashSet<string>) {
        if HasOverrideModifier(modifiers) {
            seen.Add(name)
            return
        }

        if (Convert.ToInt32(modifiers) & Convert.ToInt32(Modifiers.Static)) == 0 {
            hiding.Add(name)
        }
    }

    // Walk from the nearest base outward. A nearer override fills the slot until the walk
    // reaches the declaration that introduced it. An unresolved base abandons the report.
    func CollectUnimplementedAbstractMembers(candidate: TypeInfo?, seenFunctions: HashSet<string>, seenProperties: HashSet<string>, seenEvents: HashSet<string>, missing: List<string>, depth: int): bool {
        if depth > 24 {
            return false
        }

        // A class's first base-list entry may be an interface, even on an intermediate base.
        // Its members are checked by the interface implementation rules.
        if candidate == null || IsInterfaceType(candidate) {
            return true
        }

        if BuiltInTypes.IsUnknown(candidate) {
            return false
        }

        reflectionType := candidate as ReflectionTypeInfo
        if reflectionType != null {
            CollectReflectedAbstractMembers(reflectionType.Type, seenFunctions, seenProperties, seenEvents, missing)
            return true
        }

        shape := new AnalyzerSourceMemberShape()
        if !declarationContextValue.TryGetSourceMemberShape(candidate, null, out shape) {
            return false
        }

        declaredMembers := shape.DeclaredMembers
        for declared in declaredMembers {
            RecordAbstractCandidate(declared, seenFunctions, seenProperties, seenEvents, missing)
        }

        if shape.BaseType == null && WritesUnresolvedBase(candidate) {
            return false
        }

        return CollectUnimplementedAbstractMembers(shape.BaseType, seenFunctions, seenProperties, seenEvents, missing, depth + 1)
    }

    // A new virtual slot can absorb a nearer override while leaving an older abstract slot
    // unimplemented. At that boundary the nearer override no longer counts for the older slot.
    static func RecordAbstractCandidate(declared: DeclaredMemberInfo, seenFunctions: HashSet<string>, seenProperties: HashSet<string>, seenEvents: HashSet<string>, missing: List<string>) {
        if declared.Kind == DeclaredMemberKind.Function {
            RecordAbstractSlot(declared, seenFunctions, missing)
        } else if declared.Kind == DeclaredMemberKind.Property {
            RecordAbstractSlot(declared, seenProperties, missing)
        } else if declared.Kind == DeclaredMemberKind.Event {
            RecordAbstractSlot(declared, seenEvents, missing)
        }
    }

    static func RecordAbstractSlot(declared: DeclaredMemberInfo, seen: HashSet<string>, missing: List<string>) {
        bits := declared.DeclaredModifiers
        isAbstract := (bits & Convert.ToInt32(Modifiers.Abstract)) != 0
        isOverride := (bits & Convert.ToInt32(Modifiers.Override)) != 0
        if isAbstract && !seen.Contains(declared.Name) {
            missing.Add(declared.Name)
        }

        if isOverride {
            seen.Add(declared.Name)
        } else if isAbstract || (bits & Convert.ToInt32(Modifiers.Virtual)) != 0 {
            seen.Remove(declared.Name)
        }
    }

    // METADATA'S HALF, AND ONE CALL SETTLES THE WHOLE REMAINING CHAIN. `GetMethods` and `GetProperties`
    // already walk the CLR bases and already return the MOST DERIVED implementation of each virtual
    // slot, so a member that some intermediate CLR class overrode comes back non-abstract and is
    // correctly not required — the same property that lets the override rule ask them once.
    static func CollectReflectedAbstractMembers(clrType: Type, seenFunctions: HashSet<string>, seenProperties: HashSet<string>, seenEvents: HashSet<string>, missing: List<string>) {
        flags := BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Instance
        methods := clrType.GetMethods(flags)
        for method in methods {
            if !method.IsSpecialName && method.IsAbstract {
                if seenFunctions.Add(method.Name) {
                    missing.Add(method.Name)
                }
            }
        }

        properties := clrType.GetProperties(flags)
        for property in properties {
            if IsAbstractPropertyAccessor(property.GetGetMethod(true)) || IsAbstractPropertyAccessor(property.GetSetMethod(true)) {
                if seenProperties.Add(property.Name) {
                    missing.Add(property.Name)
                }
            }
        }

        // An EVENT's abstractness lives on its accessors, exactly as a property's does. The method
        // walk above cannot see them: an accessor is `SpecialName` and is skipped there on purpose, so
        // that a missing event is reported once, by its own name, rather than twice as `add_Ping` and
        // `remove_Ping`.
        events := clrType.GetEvents(flags)
        for eventMember in events {
            if IsAbstractPropertyAccessor(eventMember.GetAddMethod(true)) || IsAbstractPropertyAccessor(eventMember.GetRemoveMethod(true)) {
                if seenEvents.Add(eventMember.Name) {
                    missing.Add(eventMember.Name)
                }
            }
        }
    }

    static func IsAbstractPropertyAccessor(accessor: MethodInfo?): bool {
        if accessor == null {
            return false
        }

        return accessor.IsAbstract
    }

    // THE SENTENCE COUNTS, because "does not implement 3 inherited abstract members" followed by the
    // list is what a reader can act on, and the singular form must not read like a truncated plural.
    // The squiggle goes on the CLASS NAME — the class is what is incomplete, and no one member is more
    // to blame than the others.
    func ReportUnimplementedAbstractMembers(classDeclaration: ClassDeclaration, missing: List<string>, hiding: HashSet<string>) {
        names := ""
        index := 0
        while index < missing.Count {
            if index > 0 {
                names = names + ", "
            }

            names = names + "'" + missing[index] + "'"
            index = index + 1
        }

        message := "'" + classDeclaration.Name + "' does not implement inherited abstract member " + names
        suggestion := "Implement it in '" + classDeclaration.Name + "', or declare '" + classDeclaration.Name + "' abstract so a subclass must."
        if missing.Count > 1 {
            message = "'" + classDeclaration.Name + "' does not implement " + missing.Count.ToString() + " inherited abstract members: " + names
            suggestion = "Implement all " + missing.Count.ToString() + " in '" + classDeclaration.Name + "', or declare '" + classDeclaration.Name + "' abstract so a subclass must."
        }

        // THE COMMONEST CAUSE IS ONE MISSING WORD, so when the class does declare a member of that
        // name, the suggestion says so rather than asking for a member the reader can already see.
        for name in missing {
            if hiding.Contains(name) {
                message = message + " ('" + name + "' is declared without 'override', so it is a new member beside the abstract one)"
                suggestion = "Write 'override' on '" + name + "' so it fills the inherited abstract slot. " + suggestion
                break
            }
        }

        span := spansValue.GetTypeNameDiagnosticSpan(classDeclaration.Name, classDeclaration.Line, classDeclaration.Column)
        diagnosticsValue.Report(ErrorCode.AbstractMemberNotImplemented, message, span.Line, span.Column, suggestion, span.Length)
    }

    // ---- the property half of the same question -------------------------------------------------
    //
    // A PROPERTY OVERRIDE ASKS THE SAME QUESTION ABOUT A DIFFERENT SLOT, AND IT COULD NOT BORROW THE
    // FUNCTION WALK FOR EITHER ANSWER. On the source side `ClassifyDeclaredOverrideTarget` matches
    // `DeclaredMemberKind.Function` and its own comment refuses a property deliberately — a method slot
    // is not a property slot. On the metadata side the refusal is subtler and would have been silent:
    // `ClassifyReflectionOverrideTarget` walks `GetMethods` and skips every `IsSpecialName`, which is
    // EXACTLY what a property accessor is, so a property override against a CLR base would have
    // searched a surface that structurally cannot contain it and answered "no base member" for every
    // correct program. Hence a separate pair, built to the same shape and the same verdict codes:
    // 0 cannot tell · 1 an overridable base property · 2 one that is sealed shut · 3 none of that name.
    //
    // The conservatism is inherited unchanged: an unresolved base, an unopenable shape and a depth
    // blow-out all answer "cannot tell", because a false `override` error on a correct program is worse
    // than the missing one it replaces.
    func ClassifyOverridePropertyTarget(candidate: TypeInfo?, name: string, depth: int): int {
        if depth > 24 {
            return 0
        }

        if candidate == null {
            return ClassifyObjectOverridePropertyTarget(name)
        }

        if BuiltInTypes.IsUnknown(candidate) {
            return 0
        }

        reflectionType := candidate as ReflectionTypeInfo
        if reflectionType != null {
            return ClassifyReflectionOverridePropertyTarget(reflectionType.Type, name)
        }

        shape := new AnalyzerSourceMemberShape()
        if !declarationContextValue.TryGetSourceMemberShape(candidate, null, out shape) {
            return 0
        }

        declaredVerdict := ClassifyDeclaredOverridePropertyTarget(shape.DeclaredMembers, name)
        if declaredVerdict != 0 {
            return declaredVerdict
        }

        if shape.BaseType == null && WritesUnresolvedBase(candidate) {
            return 0
        }

        return ClassifyOverridePropertyTarget(shape.BaseType, name, depth + 1)
    }

    // A SOURCE SHAPE'S OWN PROPERTY MEMBERS. Only properties answer, for the mirror of the reason only
    // functions answer above: a base FIELD of the same name is not a property slot either. A bare
    // `Name: Type` member answers when `MemberStorageRules` makes it an auto-property — the member
    // model records it as a property — and is overridable when it was written `virtual`, `abstract`
    // or `override`, exactly as a written property is.
    static func ClassifyDeclaredOverridePropertyTarget(declaredMembers: DeclaredMemberInfo[], name: string): int {
        for declared in declaredMembers {
            if declared.Kind == DeclaredMemberKind.Property && declared.Name == name {
                if declared.IsOverridable {
                    return 1
                }

                return 2
            }
        }

        return 0
    }

    // METADATA'S ANSWER FOR A PROPERTY. `GetProperties` walks the CLR chain the way `GetMethods` does,
    // and virtual-ness lives on the ACCESSORS rather than on the property: a property is overridable
    // exactly when one of its accessors is virtual and not final. `GetGetMethod(true)`/`GetSetMethod(true)`
    // take the non-public ones, because `protected virtual` is the shape most worth catching — the same
    // reason `NonPublic` is in the method walk's flags.
    static func ClassifyReflectionOverridePropertyTarget(clrType: Type, name: string): int {
        flags := BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Instance
        properties := clrType.GetProperties(flags)
        found := false
        for property in properties {
            if property.Name == name {
                found = true
                if IsOverridablePropertyAccessor(property.GetGetMethod(true)) {
                    return 1
                }

                if IsOverridablePropertyAccessor(property.GetSetMethod(true)) {
                    return 1
                }
            }
        }

        if found {
            return 2
        }

        return 3
    }

    // An accessor opens the slot when it is virtual and NOT final — a sealed override is closed, which
    // is the same test the method walk makes and the reason `sealed override` cannot be overridden again.
    static func IsOverridablePropertyAccessor(accessor: MethodInfo?): bool {
        if accessor == null {
            return false
        }

        return accessor.IsVirtual && !accessor.IsFinal
    }

    // THE IMPLICIT ROOT, FOR PROPERTIES. `object` declares no properties at all, so a source chain that
    // names no further base has nothing a property can override — the answer is always 3, and it is
    // asked through the same reflection walk rather than hard-coded so the two stay in step.
    static func ClassifyObjectOverridePropertyTarget(name: string): int {
        return ClassifyReflectionOverridePropertyTarget(typeof(object), name)
    }

    // WHETHER THE OVERRIDDEN PROPERTY OPENS A SETTER SLOT TOO, which a bare `override Name: T` needs
    // because an auto-property overrides both accessors. The walk is `ClassifyOverridePropertyTarget`'s,
    // answering 0 cannot tell · 1 an overridable setter · 2 no setter to override. A source property's
    // `virtual` covers both of its accessors, so a source answer is whether it declares a setter at all.
    func ClassifyOverridePropertySetter(candidate: TypeInfo?, name: string, depth: int): int {
        if depth > 24 || candidate == null || BuiltInTypes.IsUnknown(candidate) {
            return 0
        }

        reflectionType := candidate as ReflectionTypeInfo
        if reflectionType != null {
            flags := BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Instance
            for property in reflectionType.Type.GetProperties(flags) {
                if property.Name == name && IsOverridablePropertyAccessor(property.GetSetMethod(true)) {
                    return 1
                }
            }

            return 2
        }

        shape := new AnalyzerSourceMemberShape()
        if !declarationContextValue.TryGetSourceMemberShape(candidate, null, out shape) {
            return 0
        }

        for declared in shape.DeclaredMembers {
            if declared.Kind == DeclaredMemberKind.Property && declared.Name == name {
                return declared.HasSetter ? 1 : 2
            }
        }

        return ClassifyOverridePropertySetter(shape.BaseType, name, depth + 1)
    }

    // ---- a member that silently hides an inherited virtual one (NL354) ----------------------------
    //
    // `func ToString(): string` WITHOUT `override` DECLARES A NEW METHOD BESIDE `object.ToString`, it
    // does not replace it. Every caller that reaches the value through `object`, an interface, string
    // interpolation, `Dictionary<K, V>` or a base-class reference still dispatches to the inherited
    // slot, so the member the author wrote runs only when the static type is exactly the declaring
    // type — `Equals`/`GetHashCode` written this way leave hashing and equality on reference identity
    // while looking customised. C# reports the same declaration as CS0114; N# has no `new` modifier
    // to say "I meant to hide it", so the only sentence worth writing is the one that names
    // `override`.
    //
    // IT IS A WARNING, NOT AN ERROR, exactly as CS0114 is: the program is well-formed and does what
    // the metadata says, and a hide can be deliberate when the base member is unrelated. It never
    // fires on an interface — an interface member declares a contract, not a slot of its own — nor on
    // a `static` member, which has no slot to hide. A form with no written base (a struct, a record, a
    // union, a base-less class) walks to `object`; a struct's real base `ValueType` overrides the same
    // three slots, so the walk names the same members either way.
    //
    // A FUNCTION HIDES ONLY ON AN EXACT SIGNATURE MATCH. `func Equals(other: Point): bool` is the
    // ordinary `IEquatable<Point>` overload beside `object.Equals(object?)` and hides nothing, so the
    // parameter list is compared type by type, and a parameter this owner cannot resolve answers "no
    // match" — the warning is silent whenever it cannot be sure.
    func WarnHiddenInheritedMembers(state: TypeDeclarationState) {
        members := TypeMembers(state)
        if members == null || state.Form == 3 {
            return
        }

        declaredBase := DeclaredBaseTypeFor(state)
        for member in members {
            function := member as FunctionDeclaration
            if function != null {
                if !HasOverrideModifier(function.Modifiers) {
                    WarnIfFunctionHidesInheritedVirtual(state, declaredBase, function)
                }

                continue
            }

            property := member as PropertyDeclaration
            if property != null {
                if !HasOverrideModifier(property.Modifiers) {
                    WarnIfPropertyHidesInheritedVirtual(state, declaredBase, property.Name, Convert.ToInt32(property.Modifiers), spansValue.GetPropertyNameDiagnosticSpan(property))
                }

                continue
            }

            field := member as FieldDeclaration
            if field != null && !HasOverrideModifier(field.Modifiers) && MemberStorageRules.IsAutoPropertyField(state.Declaration, field) {
                WarnIfPropertyHidesInheritedVirtual(state, declaredBase, field.Name, Convert.ToInt32(field.Modifiers), spansValue.GetFieldNameDiagnosticSpan(field))
            }
        }
    }

    func WarnIfFunctionHidesInheritedVirtual(state: TypeDeclarationState, declaredBase: TypeInfo?, function: FunctionDeclaration) {
        if state.Form == 3 {
            return
        }

        modifierBits := Convert.ToInt32(function.Modifiers)
        if (modifierBits & Convert.ToInt32(Modifiers.Static)) != 0 {
            return
        }

        typeParameters := function.TypeParameters
        if typeParameters != null && typeParameters.Count > 0 {
            return
        }

        parameterTypes := QuietlyResolveParameterTypes(function)
        if parameterTypes == null {
            return
        }

        hidden := FindHiddenVirtualMethod(InheritedClassBase(declaredBase), function.Name, parameterTypes, new HashSet<object>())
        if hidden == null {
            return
        }

        span := spansValue.GetFunctionNameDiagnosticSpan(function)
        diagnosticsValue.Warn(ErrorCode.HidesInheritedMember, "'" + function.Name + "' hides the inherited virtual member '" + hidden + "' instead of overriding it, so calls through a base type or 'object' never reach it", span.Line, span.Column, "Write 'override func " + function.Name + "(…)' to replace the inherited member. If a separate member is what you want, give it another name.", span.Length)
    }

    // A PROPERTY HIDES BY NAME, the way the CLR binds a property override by name and accessor
    // signature: `Message: string => …` on an `Exception` subclass is read through `Exception` by
    // every logger, `catch` handler and `ToString()` in the runtime, and all of them see the base text.
    func WarnIfPropertyHidesInheritedVirtual(state: TypeDeclarationState, declaredBase: TypeInfo?, name: string, modifierBits: int, span: DiagnosticSpan) {
        if state.Form == 3 || (modifierBits & Convert.ToInt32(Modifiers.Static)) != 0 {
            return
        }

        if ClassifyOverridePropertyTarget(InheritedClassBase(declaredBase), name, 0) != 1 {
            return
        }

        diagnosticsValue.Warn(ErrorCode.HidesInheritedMember, "'" + name + "' hides the inherited virtual property '" + name + "' instead of overriding it, so reads through a base type never reach it", span.Line, span.Column, "Write 'override " + name + ": <type> => …' to replace the inherited property. If a separate property is what you want, give it another name.", span.Length)
    }

    // THE CLASS CHAIN, NOT THE IMPLEMENTS LIST. The parser hands a class's FIRST `:` entry to the
    // base-class slot whatever it names, so `class Converter: IYamlTypeConverter` arrives with an
    // interface there. Implementing an interface member is not hiding anything — its methods are
    // abstract slots the class fills — so an interface in that slot means the class inherits from
    // `object`, which is what `null` walks to.
    static func InheritedClassBase(declaredBase: TypeInfo?): TypeInfo? {
        if declaredBase != null && IsInterfaceType(declaredBase) {
            return null
        }

        return declaredBase
    }

    // A function's parameter types, or null when any of them is by-reference or cannot be resolved —
    // the signature walks that compare against a base member stay silent rather than guess.
    func QuietlyResolveParameterTypes(function: FunctionDeclaration): List<TypeInfo>? {
        parameterTypes := new List<TypeInfo>()
        for parameter in function.Parameters {
            if parameter.Modifier != NSharpLang.Compiler.Ast.ParameterModifier.None {
                return null
            }

            resolved := QuietlyResolveMemberType(parameter.Type)
            if resolved == null {
                return null
            }

            parameterTypes.Add(resolved)
        }

        return parameterTypes
    }

    func QuietlyResolveMemberType(reference: TypeReference): TypeInfo? {
        mark := diagnosticsValue.ErrorCount
        resolved := typeResolverValue.ResolveType(reference)
        diagnosticsValue.RollbackErrorsTo(mark)
        if BuiltInTypes.IsUnknown(resolved) {
            return null
        }

        return resolved
    }

    // The display name of the virtual, non-final base method this signature would hide, or null.
    // The walk mirrors `ClassifyOverrideTarget`: source shapes first, then metadata, then `object`.
    func FindHiddenVirtualMethod(candidate: TypeInfo?, name: string, parameterTypes: List<TypeInfo>, visited: HashSet<object>): string? {
        if candidate == null {
            return FindHiddenReflectionMethod(typeof(object), name, parameterTypes)
        }

        if BuiltInTypes.IsUnknown(candidate) {
            return null
        }

        reflectionType := candidate as ReflectionTypeInfo
        if reflectionType != null {
            return FindHiddenReflectionMethod(reflectionType.Type, name, parameterTypes)
        }

        shape := new AnalyzerSourceMemberShape()
        substitution: Dictionary<string, TypeInfo>? = null
        if !TryGetSourceSlotShape(candidate, visited, out shape, out substitution) {
            return null
        }

        for declared in shape.DeclaredMembers {
            if declared.Kind == DeclaredMemberKind.Function && declared.Name == name && SourceParametersMatch(declared, parameterTypes, shape.Owner, substitution) {
                if declared.IsOverridable {
                    return TypeMismatchDisplay.Display(candidate) + "." + name + "(" + DisplayParameterList(parameterTypes) + ")"
                }

                return null
            }
        }

        if shape.BaseType == null && WritesUnresolvedBase(shape.Owner) {
            return null
        }

        return FindHiddenVirtualMethod(shape.BaseType, name, parameterTypes, visited)
    }

    func SourceParametersMatch(declared: DeclaredMemberInfo, parameterTypes: List<TypeInfo>, owner: TypeInfo, substitution: Dictionary<string, TypeInfo>?): bool {
        declaredTypes := declared.ParameterTypes
        if declaredTypes == null || declaredTypes.Length != parameterTypes.Count {
            return false
        }

        index := 0
        while index < declaredTypes.Length {
            resolved := ResolveSourceSlotType(declaredTypes[index], owner, substitution)
            if resolved == null || !TypeInfoIdentityFacts.AreEqual(SlotIdentityType(resolved), SlotIdentityType(parameterTypes[index])) {
                return false
            }

            index = index + 1
        }

        return true
    }

    static func FindHiddenReflectionMethod(clrType: Type, name: string, parameterTypes: List<TypeInfo>): string? {
        flags := BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Instance
        for method in clrType.GetMethods(flags) {
            if method.Name != name || method.IsSpecialName || method.IsGenericMethodDefinition || !method.IsVirtual || method.IsFinal {
                continue
            }

            if ReflectionParametersMatch(method.GetParameters(), parameterTypes) {
                declaring := method.DeclaringType
                owner := name
                if declaring != null {
                    owner = ClrOwnerDisplay(declaring) + "." + name
                }

                return owner + "(" + DisplayParameterList(parameterTypes) + ")"
            }
        }

        return null
    }

    // `object`'s members are named the way a reader writes them; any other CLR type by its short name.
    static func ClrOwnerDisplay(declaring: Type): string {
        if declaring.FullName == "System.Object" {
            return "object"
        }

        return declaring.Name
    }

    static func ReflectionParametersMatch(parameters: ParameterInfo[], parameterTypes: List<TypeInfo>): bool {
        if parameters.Length != parameterTypes.Count {
            return false
        }

        index := 0
        while index < parameters.Length {
            parameterType := parameters[index].ParameterType
            if parameterType.IsByRef {
                return false
            }

            ours := ClrTypeFor(parameterTypes[index])
            if ours == null || ours.FullName != parameterType.FullName {
                return false
            }

            index = index + 1
        }

        return true
    }

    // The CLR type a parameter's TypeInfo stands for, or null when it has none this owner can name.
    // A nullable REFERENCE type is the same CLR type as its inner type — `object?` is `object` — so
    // the annotation is looked through; a nullable VALUE type stays `Nullable<T>`.
    static func ClrTypeFor(candidate: TypeInfo): Type? {
        reflectionType := candidate as ReflectionTypeInfo
        if reflectionType != null {
            return reflectionType.Type
        }

        nullableType := candidate as NullableTypeInfo
        if nullableType != null {
            inner := ClrTypeFor(nullableType.InnerType)
            if inner != null && !inner.IsValueType {
                return inner
            }
        }

        return AnalyzerWellKnownTypeFacts.BuiltInRuntimeClrType(candidate)
    }

    static func DisplayParameterList(parameterTypes: List<TypeInfo>): string {
        parts := new List<string>()
        for parameterType in parameterTypes {
            parts.Add(TypeMismatchDisplay.Display(parameterType))
        }

        return string.Join(", ", parts)
    }

    // A GET-ONLY OVERRIDE LEAVES AN ABSTRACT SETTER UNFILLED. Overriding only the getter of a
    // `virtual` get/set property is fine — the base setter stays — but an `abstract` setter has no
    // body to fall back on, and the CLR refuses to load a concrete class with one (`TypeLoadException:
    // Method 'set_Name' … does not have an implementation`) the first time the class is touched. C#
    // reports the same declaration as CS0534; this is NL324 on the property's name. An abstract class
    // may leave the setter for its own subclass to fill, exactly as it may leave any abstract member.
    func ValidateGetOnlyOverrideOfAbstractSetter(state: TypeDeclarationState, declaredBase: TypeInfo?, property: PropertyDeclaration) {
        if property.SetBody != null || (property.GetBody == null && property.ExpressionBody == null) || IsAbstractClassDeclaration(state) {
            return
        }

        if !HasAbstractPropertySetter(declaredBase, property.Name, new HashSet<object>()) {
            return
        }

        span := spansValue.GetPropertyNameDiagnosticSpan(property)
        diagnosticsValue.Report(ErrorCode.AbstractMemberNotImplemented, "'" + property.Name + "' overrides only the getter, but the abstract base property's setter has no implementation to fall back on", span.Line, span.Column, "Override both accessors — `override " + property.Name + ": T` (an auto-property), or a `get { }` with a `set { }` — or declare the class abstract so a subclass supplies the setter.", span.Length)
    }

    // Whether the NEAREST declaration of the property along the base chain has an abstract setter.
    func HasAbstractPropertySetter(candidate: TypeInfo?, name: string, visited: HashSet<object>): bool {
        if candidate == null || BuiltInTypes.IsUnknown(candidate) {
            return false
        }

        reflectionType := candidate as ReflectionTypeInfo
        if reflectionType != null {
            flags := BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Instance
            for clrProperty in reflectionType.Type.GetProperties(flags) {
                if clrProperty.Name == name {
                    return IsAbstractPropertyAccessor(clrProperty.GetSetMethod(true))
                }
            }

            return false
        }

        shape := new AnalyzerSourceMemberShape()
        substitution: Dictionary<string, TypeInfo>? = null
        if !TryGetSourceSlotShape(candidate, visited, out shape, out substitution) {
            return false
        }

        for declared in shape.DeclaredMembers {
            if declared.Kind == DeclaredMemberKind.Property && declared.Name == name {
                return declared.HasSetter && (declared.DeclaredModifiers & Convert.ToInt32(Modifiers.Abstract)) != 0
            }
        }

        return HasAbstractPropertySetter(shape.BaseType, name, visited)
    }

    // An override must match the CLR slot's type. Reference nullability annotations do not
    // affect slot identity. Resolve source members in their own declaration scope.
    func ValidateOverridePropertyType(declaredBase: TypeInfo?, name: string, typeReference: TypeReference, span: DiagnosticSpan): bool {
        ours := QuietlyResolveMemberType(typeReference)
        if ours == null {
            return false
        }

        baseDisplay := OverriddenPropertyTypeMismatch(declaredBase, name, ours, new HashSet<object>())
        if baseDisplay == null {
            return false
        }

        oursDisplay := TypeMismatchDisplay.Display(ours)
        diagnosticsValue.Report(ErrorCode.TypeMismatch, "'" + name + "' has type '" + oursDisplay + "', but the base property it overrides has type '" + baseDisplay + "'", span.Line, span.Column, "An override keeps the type of the property it replaces: declare 'override " + name + ": " + baseDisplay + "'. If a separate '" + oursDisplay + "' property is what you want, give it another name and drop 'override'.", span.Length)
        return true
    }

    // The display of the overridden property's type when it differs from `ours`, or null for a match
    // or for "cannot tell". The NEAREST declaration of the name along the chain is the slot.
    func OverriddenPropertyTypeMismatch(candidate: TypeInfo?, name: string, ours: TypeInfo, visited: HashSet<object>): string? {
        if candidate == null || BuiltInTypes.IsUnknown(candidate) {
            return null
        }

        reflectionType := candidate as ReflectionTypeInfo
        if reflectionType != null {
            return ReflectedPropertyTypeMismatch(reflectionType.Type, name, ours)
        }

        shape := new AnalyzerSourceMemberShape()
        substitution: Dictionary<string, TypeInfo>? = null
        if !TryGetSourceSlotShape(candidate, visited, out shape, out substitution) {
            return null
        }

        for declared in shape.DeclaredMembers {
            if declared.Kind == DeclaredMemberKind.Property && declared.Name == name {
                declaredType := declared.Type
                if declaredType == null {
                    return null
                }

                return SourceSlotTypeMismatch(declaredType, ours, shape.Owner, substitution)
            }
        }

        if shape.BaseType == null && WritesUnresolvedBase(shape.Owner) {
            return null
        }

        return OverriddenPropertyTypeMismatch(shape.BaseType, name, ours, visited)
    }

    static func ReflectedPropertyTypeMismatch(clrType: Type, name: string, ours: TypeInfo): string? {
        oursName := ClrFullNameFor(ours)
        if oursName == null {
            return null
        }

        flags := BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Instance
        mismatched: Type? = null
        for clrProperty in clrType.GetProperties(flags) {
            if clrProperty.Name != name || clrProperty.GetIndexParameters().Length != 0 {
                continue
            }

            propertyName := clrProperty.PropertyType.FullName
            if propertyName == null || propertyName == oursName {
                return null
            }

            mismatched = clrProperty.PropertyType
        }

        if mismatched == null {
            return null
        }

        return TypeMismatchDisplay.Display(AnalyzerReflectionTypeConversion.ConvertReflectionType(mismatched))
    }

    // The method half: `override func Name(): int` over `virtual func Name(): string`. The slot is the
    // base method of the same name AND parameter list; its return must be the override's. An async or
    // generator member on either side is left to `ValidateAsyncSlotReturn`, which owns task families.
    func ValidateOverrideReturnType(declaredBase: TypeInfo?, function: FunctionDeclaration) {
        modifierBits := Convert.ToInt32(function.Modifiers)
        if (modifierBits & Convert.ToInt32(Modifiers.Async)) != 0 || (modifierBits & Convert.ToInt32(Modifiers.Generator)) != 0 {
            return
        }

        typeParameters := function.TypeParameters
        if typeParameters != null && typeParameters.Count > 0 {
            return
        }

        parameterTypes := QuietlyResolveParameterTypes(function)
        if parameterTypes == null {
            return
        }

        ours: TypeInfo = BuiltInTypes.Void
        returnReference := function.ReturnType
        if returnReference != null {
            resolvedReturn := QuietlyResolveMemberType(returnReference)
            if resolvedReturn == null {
                return
            }

            ours = resolvedReturn
        }

        baseDisplay := OverriddenMethodReturnMismatch(declaredBase, function.Name, parameterTypes, ours, new HashSet<object>())
        if baseDisplay == null {
            return
        }

        oursDisplay := TypeMismatchDisplay.Display(ours)
        span := spansValue.GetFunctionNameDiagnosticSpan(function)
        diagnosticsValue.Report(ErrorCode.TypeMismatch, "'" + function.Name + "' returns '" + oursDisplay + "', but the base method it overrides returns '" + baseDisplay + "'", span.Line, span.Column, "An override keeps the return type of the method it replaces: declare 'override func " + function.Name + "(…): " + baseDisplay + "'. If a separate method is what you want, give it another name and drop 'override'.", span.Length)
    }

    func OverriddenMethodReturnMismatch(candidate: TypeInfo?, name: string, parameterTypes: List<TypeInfo>, ours: TypeInfo, visited: HashSet<object>): string? {
        if candidate == null || BuiltInTypes.IsUnknown(candidate) {
            return null
        }

        reflectionType := candidate as ReflectionTypeInfo
        if reflectionType != null {
            return ReflectedMethodReturnMismatch(reflectionType.Type, name, parameterTypes, ours)
        }

        shape := new AnalyzerSourceMemberShape()
        substitution: Dictionary<string, TypeInfo>? = null
        if !TryGetSourceSlotShape(candidate, visited, out shape, out substitution) {
            return null
        }

        for declared in shape.DeclaredMembers {
            if declared.Kind == DeclaredMemberKind.Function && declared.Name == name && SourceParametersMatch(declared, parameterTypes, shape.Owner, substitution) {
                if declared.IsAsync || declared.IsGenerator || declared.TypeParameterCount > 0 {
                    return null
                }

                declaredReturn := declared.ReturnType
                if declaredReturn == null {
                    if IsVoidType(ours) {
                        return null
                    }

                    return "void"
                }

                return SourceSlotTypeMismatch(declaredReturn, ours, shape.Owner, substitution)
            }
        }

        if shape.BaseType == null && WritesUnresolvedBase(shape.Owner) {
            return null
        }

        return OverriddenMethodReturnMismatch(shape.BaseType, name, parameterTypes, ours, visited)
    }

    static func ReflectedMethodReturnMismatch(clrType: Type, name: string, parameterTypes: List<TypeInfo>, ours: TypeInfo): string? {
        oursName := "System.Void"
        if !IsVoidType(ours) {
            clrName := ClrFullNameFor(ours)
            if clrName == null {
                return null
            }

            oursName = clrName
        }

        flags := BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Instance
        for method in clrType.GetMethods(flags) {
            if method.Name != name || method.IsSpecialName || method.IsGenericMethodDefinition || !method.IsVirtual {
                continue
            }

            if !ReflectionParametersMatch(method.GetParameters(), parameterTypes) {
                continue
            }

            returnName := method.ReturnType.FullName
            if returnName == null || returnName == oursName {
                return null
            }

            if returnName == "System.Void" {
                return "void"
            }

            return TypeMismatchDisplay.Display(AnalyzerReflectionTypeConversion.ConvertReflectionType(method.ReturnType))
        }

        return null
    }

    // A source slot's written type, resolved here, against the override's: null when they agree (or
    // when the base's type cannot be resolved), else the base's display.
    func SourceSlotTypeMismatch(declaredType: TypeReference, ours: TypeInfo, owner: TypeInfo, substitution: Dictionary<string, TypeInfo>?): string? {
        baseType := ResolveSourceSlotType(declaredType, owner, substitution)
        if baseType == null {
            return null
        }

        if IsVoidType(baseType) && IsVoidType(ours) {
            return null
        }

        left := SlotIdentityType(baseType)
        right := SlotIdentityType(ours)
        if TypeInfoIdentityFacts.AreEqual(left, right) {
            return null
        }

        return TypeMismatchDisplay.Display(baseType)
    }

    func TryGetSourceSlotShape(candidate: TypeInfo, visited: HashSet<object>, out shape: AnalyzerSourceMemberShape, out substitution: Dictionary<string, TypeInfo>?): bool {
        owner := candidate
        substitution = null
        generic := candidate as GenericTypeInfo
        if generic != null && generic.GenericDefinition != null {
            owner = generic.GenericDefinition
            substitution = declarationContextValue.CreateGenericSubstitution(owner, generic.TypeArguments)
        }

        if !visited.Add(owner) {
            shape = new AnalyzerSourceMemberShape()
            return false
        }

        return declarationContextValue.TryGetSourceMemberShape(owner, substitution, out shape)
    }

    func ResolveSourceSlotType(reference: TypeReference, owner: TypeInfo, substitution: Dictionary<string, TypeInfo>?): TypeInfo? {
        resolved: TypeInfo = BuiltInTypes.Unknown
        if declarationContextValue.TryResolveTypeForOwner(reference, owner, substitution, out resolved) {
            if BuiltInTypes.IsUnknown(resolved) {
                return null
            }
            return resolved
        }

        return QuietlyResolveMemberType(reference)
    }

    // The part of a type the CLR signature carries: aliases and oblivious shells are looked through,
    // and a nullable REFERENCE annotation is dropped (a nullable VALUE type is `Nullable<T>` and stays).
    func SlotIdentityType(candidate: TypeInfo): TypeInfo {
        resolved := declarationContextValue.ResolveDeclaredAlias(candidate)
        nullableType := resolved as NullableTypeInfo
        if nullableType != null {
            inner := declarationContextValue.ResolveDeclaredAlias(nullableType.InnerType)
            if AnalyzerConversionFacts.IsReferenceType(inner) {
                return inner
            }
        }

        return resolved
    }

    static func IsVoidType(candidate: TypeInfo): bool {
        return BuiltInTypes.Is(candidate, BuiltInTypes.Void)
    }

    // The CLR full name of a type this owner can name, or null.
    static func ClrFullNameFor(candidate: TypeInfo): string? {
        clrType := ClrTypeFor(candidate)
        if clrType == null {
            return null
        }

        return clrType.FullName
    }

    static func HasOverrideModifier(modifiers: Modifiers): bool {
        return (Convert.ToInt32(modifiers) & Convert.ToInt32(Modifiers.Override)) != 0
    }

    // THE NESTED TYPES OF THIS DECLARATION, DECLARED INTO THE SCOPE THAT IS NOW OPEN. A declaration
    // whose shape the context cannot read declares none, which is not an error: it means the type has
    // no source shape to walk.
    func DeclareNestedTypesInCurrentScope(owner: TypeInfo) {
        shape := new AnalyzerSourceMemberShape()
        if !declarationContextValue.TryGetSourceMemberShape(owner, null, out shape) {
            return
        }

        for nested in shape.NestedTypes {
            scopesValue.DeclareNestedTypeIfAbsent(nested.Name, nested.Type)
        }
    }

    func DeclareTypeParameters(state: TypeDeclarationState) {
        typeParameters := TypeParameters(state)
        if typeParameters == null {
            return
        }

        for typeParameter in typeParameters {
            scopesValue.DeclareTypeParameter(typeParameter.Name)
        }

        scopesValue.RecordConstructibleTypeParameters(TypeConstraints(state))
    }

    // The `where` clauses of the declaration, for each form that may write one.
    func TypeConstraints(state: TypeDeclarationState): List<GenericConstraint>? {
        classDeclaration := state.Declaration as ClassDeclaration
        if classDeclaration != null {
            return classDeclaration.Constraints
        }

        structDeclaration := state.Declaration as StructDeclaration
        if structDeclaration != null {
            return structDeclaration.Constraints
        }

        recordDeclaration := state.Declaration as RecordDeclaration
        if recordDeclaration != null {
            return recordDeclaration.Constraints
        }

        interfaceDeclaration := state.Declaration as InterfaceDeclaration
        if interfaceDeclaration != null {
            return interfaceDeclaration.Constraints
        }

        return null
    }

    // THE BASES, IN THE ORDER EACH FORM WRITES THEM. A class resolves its base class and THEN its
    // interfaces; a struct and a record have no base to resolve; an interface resolves its base
    // interfaces. The order is visible whenever both are unresolvable, because the two reports land in
    // it.
    func ResolveDeclaredBases(state: TypeDeclarationState) {
        if state.Form == 0 {
            classDeclaration := state.Declaration as ClassDeclaration
            if classDeclaration != null {
                typeResolverValue.ResolveTypeIfPresent(classDeclaration.BaseClass)
                typeResolverValue.ResolveTypeReferences(classDeclaration.Interfaces)
            }

            return
        }

        if state.Form == 1 {
            structDeclaration := state.Declaration as StructDeclaration
            if structDeclaration != null {
                typeResolverValue.ResolveTypeReferences(structDeclaration.Interfaces)
            }

            return
        }

        if state.Form == 2 {
            recordDeclaration := state.Declaration as RecordDeclaration
            if recordDeclaration != null {
                typeResolverValue.ResolveTypeReferences(recordDeclaration.Interfaces)
            }

            return
        }

        interfaceDeclaration := state.Declaration as InterfaceDeclaration
        if interfaceDeclaration != null {
            typeResolverValue.ResolveTypeReferences(interfaceDeclaration.BaseInterfaces)
        }
    }

    // THE TYPE `this` IS DECLARED UNDER AND THE OWNER WHOSE NESTED TYPES ARE DECLARED. It is the type
    // the SCOPE STACK already knows when the declaration has been discovered, and a freshly built
    // nominal type when it has not — which is the case for a type declared inside a member body.
    func OwnerTypeFor(state: TypeDeclarationState): TypeInfo {
        declared := state.DeclaredType
        if declared != null {
            return declared
        }

        if state.Form == 0 {
            return NominalTypeInfoFactory.FromClassDeclaration(state.Declaration)
        }

        if state.Form == 1 {
            return NominalTypeInfoFactory.FromStructDeclaration(state.Declaration)
        }

        if state.Form == 2 {
            return NominalTypeInfoFactory.FromRecordDeclaration(state.Declaration)
        }

        return NominalTypeInfoFactory.FromInterfaceDeclaration(state.Declaration)
    }

    func TypeScopeKind(state: TypeDeclarationState): ScopeKind {
        if state.Form == 0 {
            return ScopeKind.Class
        }

        if state.Form == 1 {
            return ScopeKind.Struct
        }

        if state.Form == 2 {
            return ScopeKind.Record
        }

        return ScopeKind.Interface
    }

    func TypeName(state: TypeDeclarationState): string {
        classDeclaration := state.Declaration as ClassDeclaration
        if classDeclaration != null {
            return classDeclaration.Name
        }

        structDeclaration := state.Declaration as StructDeclaration
        if structDeclaration != null {
            return structDeclaration.Name
        }

        recordDeclaration := state.Declaration as RecordDeclaration
        if recordDeclaration != null {
            return recordDeclaration.Name
        }

        interfaceDeclaration := state.Declaration as InterfaceDeclaration
        if interfaceDeclaration != null {
            return interfaceDeclaration.Name
        }

        unionDeclaration := state.Declaration as UnionDeclaration
        if unionDeclaration != null {
            return unionDeclaration.Name
        }

        enumDeclaration := state.Declaration as EnumDeclaration
        if enumDeclaration != null {
            return enumDeclaration.Name
        }

        return ""
    }

    func TypeModifiers(state: TypeDeclarationState): Modifiers {
        classDeclaration := state.Declaration as ClassDeclaration
        if classDeclaration != null {
            return classDeclaration.Modifiers
        }

        structDeclaration := state.Declaration as StructDeclaration
        if structDeclaration != null {
            return structDeclaration.Modifiers
        }

        recordDeclaration := state.Declaration as RecordDeclaration
        if recordDeclaration != null {
            return recordDeclaration.Modifiers
        }

        interfaceDeclaration := state.Declaration as InterfaceDeclaration
        if interfaceDeclaration != null {
            return interfaceDeclaration.Modifiers
        }

        unionDeclaration := state.Declaration as UnionDeclaration
        if unionDeclaration != null {
            return unionDeclaration.Modifiers
        }

        enumDeclaration := state.Declaration as EnumDeclaration
        if enumDeclaration != null {
            return enumDeclaration.Modifiers
        }

        return Modifiers.None
    }

    func TypeParameters(state: TypeDeclarationState): List<TypeParameter>? {
        classDeclaration := state.Declaration as ClassDeclaration
        if classDeclaration != null {
            return classDeclaration.TypeParameters
        }

        structDeclaration := state.Declaration as StructDeclaration
        if structDeclaration != null {
            return structDeclaration.TypeParameters
        }

        recordDeclaration := state.Declaration as RecordDeclaration
        if recordDeclaration != null {
            return recordDeclaration.TypeParameters
        }

        interfaceDeclaration := state.Declaration as InterfaceDeclaration
        if interfaceDeclaration != null {
            return interfaceDeclaration.TypeParameters
        }

        unionDeclaration := state.Declaration as UnionDeclaration
        if unionDeclaration != null {
            return unionDeclaration.TypeParameters
        }

        return null
    }

    func TypeMembers(state: TypeDeclarationState): List<Declaration>? {
        classDeclaration := state.Declaration as ClassDeclaration
        if classDeclaration != null {
            return classDeclaration.Members
        }

        structDeclaration := state.Declaration as StructDeclaration
        if structDeclaration != null {
            return structDeclaration.Members
        }

        recordDeclaration := state.Declaration as RecordDeclaration
        if recordDeclaration != null {
            return recordDeclaration.Members
        }

        interfaceDeclaration := state.Declaration as InterfaceDeclaration
        if interfaceDeclaration != null {
            return interfaceDeclaration.Members
        }

        return null
    }

    func PrimaryConstructorParameters(state: TypeDeclarationState): List<Parameter>? {
        classDeclaration := state.Declaration as ClassDeclaration
        if classDeclaration != null {
            return classDeclaration.PrimaryConstructorParameters
        }

        structDeclaration := state.Declaration as StructDeclaration
        if structDeclaration != null {
            return structDeclaration.PrimaryConstructorParameters
        }

        recordDeclaration := state.Declaration as RecordDeclaration
        if recordDeclaration != null {
            return recordDeclaration.PrimaryConstructorParameters
        }

        return null
    }

    // THE SAME TWELVE BUILT-IN TYPES `Analyzer.cs`'s numeric predicate lists, `char` INCLUDED — which
    // is why `E: int { A = 'x' }` is accepted. That predicate stays in the shell for its many other
    // callers; this is the enum rule's own copy of the question, and the twelve are pinned by a
    // contract so the two cannot drift silently.
    static func IsNumericValueType(candidate: TypeInfo): bool {
        return BuiltInTypes.Is(candidate, BuiltInTypes.Int) || BuiltInTypes.Is(candidate, BuiltInTypes.Long) || BuiltInTypes.Is(candidate, BuiltInTypes.Float) || BuiltInTypes.Is(candidate, BuiltInTypes.Double) || BuiltInTypes.Is(candidate, BuiltInTypes.Decimal) || BuiltInTypes.Is(candidate, BuiltInTypes.Byte) || BuiltInTypes.Is(candidate, BuiltInTypes.SByte) || BuiltInTypes.Is(candidate, BuiltInTypes.Short) || BuiltInTypes.Is(candidate, BuiltInTypes.UShort) || BuiltInTypes.Is(candidate, BuiltInTypes.UInt) || BuiltInTypes.Is(candidate, BuiltInTypes.ULong) || BuiltInTypes.Is(candidate, BuiltInTypes.Char)
    }

    // A TYPE'S DISPLAY TEXT, THROUGH `object`. A `ToString()` on the TYPED receiver declines columnar
    // emission; boxing first is the estate's established idiom for the same question.
    static func TypeText(candidate: TypeInfo): string {
        boxed := candidate as object
        rendered := boxed.ToString()
        if rendered != null {
            return rendered
        }

        return ""
    }
}
