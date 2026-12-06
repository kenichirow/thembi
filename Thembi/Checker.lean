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
def checkInit (spec : Spec) (state : State) : Bool :=
  let env : Env := { current := state }
  evalBool env spec.init

-- Next に登場するプライム変数の基底名（"x'" → "x"）を収集する。
-- partial にしてターミネーション証明を回避する（MVP では十分）。
partial def collectPrimedVars : Expr → List String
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
  | .and es     => es.toList.flatMap collectPrimedVars
  | .or es      => es.toList.flatMap collectPrimedVars
  | .not e      => collectPrimedVars e
  | .in_ a b    => collectPrimedVars a ++ collectPrimedVars b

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

-- 各ブランチを述語とそのブランチ固有のフレーム条件で個別に検査する。
-- いずれかのブランチが述語 ∧ フレーム条件を満たせば合法。
-- いずれも満たさなければ stuttering step（全宣言変数不変）かを確認する。
def checkStep (spec : Spec) (state : State) (nextState : State) : Bool :=
  let actor := getActor nextState
  let branches := match actor with
    | none   => spec.actorBranches
    | some a => spec.actorBranches.filter fun b => b.actor.isNone || b.actor == some a
  let env : Env := { current := state, next := some nextState }
  if branches.any fun b =>
    evalBool env b.expr && checkBranchFrameCondition spec state nextState b.expr actor
  then
    true
  else
    spec.variables.all fun v =>
      match state.getObjVal? v, nextState.getObjVal? v with
      | .ok a, .ok b => a == b
      | _, _         => false

-- 各 Invariant を検査する。違反があれば最初のものを返す。
def checkInvariants (spec : Spec) (state : State) (step : Nat) : Option Violation :=
  spec.invariants.foldl (fun acc inv =>
    match acc with
    | some _ => acc
    | none =>
      let env : Env := { current := state }
      if evalBool env inv.expr then
        none
      else
        some {
          kind      := .invariant_ inv.name inv.description
          step      := step
          state     := state
          nextState := none
        }
  ) none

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
      if !checkInit spec s0 then
        .violation { kind := .init, step := 0, state := s0, nextState := none }
      else
        Id.run do
          for h : i in [:trace.size] do
            let state := trace[i]
            if let some v := checkInvariants spec state i then
              return .violation v
            if h2 : i + 1 < trace.size then
              let nextState := trace[i + 1]'h2
              if !checkStep spec state nextState then
                return .violation {
                  kind      := .next
                  step      := i
                  state     := state
                  nextState := some nextState
                }
          return .ok trace.size

end Thembi.Checker
