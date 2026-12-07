import Thembi.Types
import Thembi.Eval

namespace Thembi.Checker

open Thembi.Eval

-- 仕様に宣言された変数がすべて状態に存在するかを検証する。
def validateVariables (spec : Spec) (state : State) (step : Nat) : Option String :=
  spec.variables.foldl (fun err v =>
    match err with
    | some _ => err
    | none =>
      match state.getObjVal? v with
      | .ok _    => none
      | .error _ => some s!"step {step}: variable \"{v}\" declared in spec but missing from trace"
  ) none

-- trace[0] が Init を満たすかを検査する。
-- none は init 式が評価不能（型不一致など）を意味する。
def checkInit (spec : Spec) (state : State) : Option Bool :=
  evalBool { current := state } spec.init

-- Next に登場するプライム変数の基底名（"x'" → "x"）を収集する。
def collectPrimedVars : Expr → List String
  | .var name   =>
    if name.endsWith "'" then
      [name.toRawSubstring.dropRight 1 |>.toString]
    else []
  | .lit _      => []
  | .eq a b     => collectPrimedVars a ++ collectPrimedVars b
  | .neq a b    => collectPrimedVars a ++ collectPrimedVars b
  | .lt a b     => collectPrimedVars a ++ collectPrimedVars b
  | .leq a b    => collectPrimedVars a ++ collectPrimedVars b
  | .gt a b     => collectPrimedVars a ++ collectPrimedVars b
  | .geq a b    => collectPrimedVars a ++ collectPrimedVars b
  | .add a b    => collectPrimedVars a ++ collectPrimedVars b
  | .sub a b    => collectPrimedVars a ++ collectPrimedVars b
  | .mul a b    => collectPrimedVars a ++ collectPrimedVars b
  | .and es     => es.attach.toList.flatMap fun ⟨e, _h⟩ => collectPrimedVars e
  | .or es      => es.attach.toList.flatMap fun ⟨e, _h⟩ => collectPrimedVars e
  | .not e      => collectPrimedVars e
  | .in_ a b    => collectPrimedVars a ++ collectPrimedVars b
termination_by e => sizeOf e
decreasing_by
  all_goals simp_wf
  all_goals (first
    | omega
    | (have := Array.sizeOf_lt_of_mem ‹_ ∈ _›; omega))

-- ブランチ単位のフレーム条件チェック。
-- そのブランチが言及したプライム変数だけ変化を許す。
-- actor が Some a のとき、他アクターが所有する変数は言及有無にかかわらず変化禁止。
def checkBranchFrameCondition
    (spec : Spec) (state nextState : State)
    (branchExpr : Expr) (actor : Option String) : Bool :=
  let mentionedVars := collectPrimedVars branchExpr
  spec.variables.all fun v =>
    let otherOwns := match actor with
      | none   => false
      | some a => spec.actorVars.any fun (name, vars) => name != a && vars.contains v
    if otherOwns then
      match state.getObjVal? v, nextState.getObjVal? v with
      | .ok x, .ok y => x == y
      | _, _         => true
    else if mentionedVars.contains v then
      true
    else
      match state.getObjVal? v, nextState.getObjVal? v with
      | .ok x, .ok y => x == y
      | _, _         => true

def getActor (state : State) : Option String :=
  state.getObjValAs? String "_actor" |>.toOption

-- フレーム条件に違反した変数名を収集する。
private def failedFrameVars
    (spec : Spec) (state nextState : State)
    (branchExpr : Expr) (actor : Option String) : Array String :=
  let mentionedVars := collectPrimedVars branchExpr
  spec.variables.foldl (fun acc v =>
    let otherOwns := match actor with
      | none   => false
      | some a => spec.actorVars.any fun (name, vars) => name != a && vars.contains v
    let mustNotChange := otherOwns || !mentionedVars.contains v
    if !mustNotChange then acc
    else
      match state.getObjVal? v, nextState.getObjVal? v with
      | .ok x, .ok y => if x == y then acc else acc.push v
      | _, _         => acc
  ) #[]

def getEvent (state : State) : Option String :=
  state.getObjValAs? String "_event" |>.toOption

-- 各ブランチを述語とそのブランチ固有のフレーム条件で個別に検査する。
-- マッチしたブランチ名と試行結果の診断情報を返す。
-- None = 合法ステップなし（violation）、Some name = マッチしたブランチ名
-- _event が存在するときはそのブランチを先頭に並べて優先的に試す。
def checkStep (spec : Spec) (state : State) (nextState : State)
    : Option String × Array BranchAttempt :=
  let actor := getActor nextState
  let event := getEvent nextState
  let candidates := match actor with
    | none   => spec.actorBranches
    | some a => spec.actorBranches.filter fun b => b.actor.isNone || b.actor == some a
  -- _event が指定されている場合は対応するブランチを先頭に移動
  let branches : Array ActorBranch := match event with
    | none   => candidates
    | some e =>
      let hinted := candidates.filter fun b => b.name == e
      let rest   := candidates.filter fun b => b.name != e
      hinted ++ rest
  let env : Env := { current := state, next := some nextState }
  let attempts := branches.map fun b =>
    -- evalBool が none（評価エラー）の場合は述語不成立として扱う
    let predOk  := evalBool env b.expr == some true
    let failed  := if predOk then failedFrameVars spec state nextState b.expr actor else #[]
    let frameOk := predOk && failed.isEmpty
    { name := b.name, predicateHeld := predOk, frameOk, failedVars := failed }
  match attempts.find? (fun a => a.frameOk) with
  | some matched => (some matched.name, attempts)
  | none         =>
    -- スタッタリングかを確認（診断情報なし）
    let isStutter := spec.variables.all fun v =>
      match state.getObjVal? v, nextState.getObjVal? v with
      | .ok a, .ok b => a == b
      | _, _         => false
    if isStutter then (some "_stutter", #[])
    else (none, attempts)

-- 1つの Invariant を評価するステップ関数（Semantics の証明でも参照される）
def invFn (st : State) (stp : Nat)
    (acc : Option (Except String Violation)) (inv : Invariant) :
    Option (Except String Violation) :=
  match acc with
  | some _ => acc
  | none =>
    match evalBool { current := st } inv.expr with
    | some true  => none
    | some false =>
      some (.ok { kind      := .invariant_ inv.name inv.description
                  step      := stp
                  state     := st
                  nextState := none })
    | none =>
      some (.error s!"step {stp}: invariant \"{inv.name}\" expression could not be evaluated")

-- 各 Invariant を検査する。
-- ok = none, 違反 = some (.ok violation), 評価エラー = some (.error msg)
def checkInvariants (spec : Spec) (state : State) (step : Nat)
    : Option (Except String Violation) :=
  spec.invariants.foldl (invFn state step) none

-- Trace 全体を検査する。
def validate (spec : Spec) (trace : Trace) : Result :=
  if trace.isEmpty then
    .inconclusive "empty trace: no states to verify"
  else
    let varCheck : Option String := Id.run do
      for h : i in [:trace.size] do
        if let some msg := validateVariables spec trace[i] i then
          return some msg
      return none
    match varCheck with
    | some msg => .inputError msg
    | none =>
      let s0 := trace[0]!
      match checkInit spec s0 with
      | none       => .inputError "step 0: init expression could not be evaluated"
      | some false => .violation { kind := .init, step := 0, state := s0, nextState := none }
      | some true  =>
        -- coverage カウンタ: ブランチ名 → 実行回数
        let initCov : Array (String × Nat) :=
          spec.actorBranches.map fun b => (b.name, 0)
        Id.run do
          let mut coverage := initCov
          for h : i in [:trace.size] do
            let state := trace[i]
            match checkInvariants spec state i with
            | some (.error msg) => return .inputError msg
            | some (.ok v)      => return .violation v
            | none              => pure ()
            if h2 : i + 1 < trace.size then
              let nextState := trace[i + 1]'h2
              match checkStep spec state nextState with
              | (none, attempts) =>
                return .violation {
                  kind      := .next attempts
                  step      := i
                  state     := state
                  nextState := some nextState
                }
              | (some branchName, _) =>
                -- coverage を更新（_stutter はカウントしない）
                if branchName != "_stutter" then
                  coverage := coverage.map fun (n, c) =>
                    if n == branchName then (n, c + 1) else (n, c)
          return .ok trace.size coverage

end Thembi.Checker
