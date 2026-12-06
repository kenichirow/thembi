import Thembi.Types
import Thembi.Eval
import Thembi.Checker

namespace Thembi.Semantics

open Thembi.Eval (Env evalBool)

-- ==================== 宣言的意味論 ====================
-- チェッカー実装とは独立した仕様の形式的意味。
-- ValidBehavior が「適合」の定義であり、
-- Checker.validate はそれを Boolean で近似する実装。
-- 健全性定理 checker_sound が両者を接続する。

-- 状態が全不変条件を満たす
def AllInvariantsHold (spec : Spec) (state : State) : Prop :=
  ∀ inv ∈ spec.invariants.toList,
    evalBool { current := state } inv.expr = some true

-- 2状態間のスタッタリング: 全宣言変数が不変
def IsStutter (spec : Spec) (s t : State) : Prop :=
  ∀ v ∈ spec.variables.toList, s.getObjVal? v = t.getObjVal? v

-- ブランチがアクターに適用可能か
-- (None ブランチはすべてのアクターに適用可能)
def BranchApplicable (b : ActorBranch) (actor : Option String) : Prop :=
  actor = none ∨ b.actor = none ∨ b.actor = actor

-- actor が none でなく、spec 中の他アクターが v を所有する
def OtherActorOwns (spec : Spec) (actor : Option String) (v : String) : Prop :=
  match actor with
  | none   => False
  | some a => ∃ name vars, (name, vars) ∈ spec.actorVars.toList ∧ name ≠ a ∧ v ∈ vars.toList

-- ブランチ固有のフレーム条件:
-- 他アクターが所有する変数、またはこのブランチが言及しないプライム変数は変化禁止
def BranchFrameOk
    (spec : Spec) (s t : State) (b : ActorBranch) (actor : Option String) : Prop :=
  ∀ v ∈ spec.variables.toList,
    OtherActorOwns spec actor v ∨ v ∉ Checker.collectPrimedVars b.expr →
    s.getObjVal? v = t.getObjVal? v

-- 1ステップが合法:
-- スタッタリングか、いずれかのブランチが述語 ∧ フレーム条件を満たす
def ValidStep (spec : Spec) (s t : State) : Prop :=
  IsStutter spec s t ∨
  ∃ b ∈ spec.actorBranches.toList,
    BranchApplicable b (Checker.getActor t) ∧
    evalBool { current := s, next := some t } b.expr = some true ∧
    BranchFrameOk spec s t b (Checker.getActor t)

-- トレース全体の有効性 (有限トレース版 TLA+ Safety 仕様):
--   1. trace は非空
--   2. 初期状態が Init を満たす
--   3. 連続する各ステップが ValidStep を満たす
--   4. 全状態で全不変条件が成立する
structure ValidBehavior (spec : Spec) (trace : Trace) : Prop where
  nonempty    : 0 < trace.size
  init_holds  : evalBool { current := trace[0]! } spec.init = some true
  steps_valid : ∀ i, i + 1 < trace.size →
    ValidStep spec (trace[i]!) (trace[i + 1]!)
  invs_hold   : ∀ i, i < trace.size →
    AllInvariantsHold spec (trace[i]!)

-- ==================== Soundness 定理 ====================
-- 以下の定理は Checker の実装と ValidBehavior を接続する。
-- 現時点では sorry で骨格のみ確立。
-- 証明の手順: checkStep_sound → checkInvariants_sound → checker_sound の順に積み上げる。

-- validate が ok を返したなら trace は非空
-- (empty trace は .inconclusive を返すので .ok との区別が保証される)
-- 証明方針: validate が if trace.isEmpty then .inconclusive ... を先に処理するため、
--   .ok が返るなら trace.isEmpty = false、つまり trace.size ≠ 0 が成立する。
theorem validate_ok_nonempty (spec : Spec) (trace : Trace) (cov : Array (String × Nat))
    (h : Checker.validate spec trace = .ok trace.size cov) :
    0 < trace.size := by
  cases Nat.eq_zero_or_pos trace.size with
  | inl h0 =>
    have hempty : trace.isEmpty = true := by simp [Array.isEmpty, h0]
    simp [Checker.validate, hempty] at h
  | inr hpos => exact hpos

-- once some, always some: invFn で some が生成されると tl も some を返す
theorem invFn_some_propagates (state : State) (step : Nat)
    (invs : List Invariant) (x : Except String Violation) :
    invs.foldl (Checker.invFn state step) (some x) = some x := by
  induction invs with
  | nil      => rfl
  | cons _ _ ih => simp [List.foldl, Checker.invFn]; exact ih

-- foldl none = none ⟹ 各要素で evalBool = some true
theorem invFoldl_none_implies_all
    (state : State) (step : Nat) (invs : List Invariant)
    (h : invs.foldl (Checker.invFn state step) none = none)
    (inv : Invariant) (hmem : inv ∈ invs) :
    evalBool { current := state } inv.expr = some true := by
  induction invs with
  | nil  => simp at hmem
  | cons hd tl ih =>
    simp only [List.foldl] at h
    have hstep : Checker.invFn state step none hd = none := by
      cases hv : (Checker.invFn state step none hd) with
      | none => rfl
      | some x =>
        rw [hv] at h
        simp [invFn_some_propagates] at h
    rw [hstep] at h
    cases hmem with
    | head =>
      simp only [Checker.invFn] at hstep
      split at hstep
      · next heq => exact heq
      · simp at hstep
      · simp at hstep
    | tail _ htail => exact ih h htail

-- 補題: checkInvariants が none を返す ⟹ AllInvariantsHold
theorem checkInvariants_sound (spec : Spec) (state : State) (step : Nat)
    (h : Checker.checkInvariants spec state step = none) :
    AllInvariantsHold spec state := by
  unfold AllInvariantsHold Checker.checkInvariants at *
  rw [← Array.foldl_toList] at h
  intro inv hmem
  exact invFoldl_none_implies_all state step _ h inv hmem

-- checkStep が some name を返すならば ValidStep が成立する
-- 証明方針:
--   _stutter: spec 変数全不変 → IsStutter の左辺
--   branch: find? で見つかった b について evalBool=some true + failedVars.isEmpty=true → ValidStep の右辺
--   BranchFrameOk には validateVariables 通過済みを前提とした failedFrameVars #[] の解析が必要
theorem checkStep_sound (spec : Spec) (s t : State) (name : String)
    (diag : Array BranchAttempt)
    (h : Checker.checkStep spec s t = (some name, diag)) :
    ValidStep spec s t := by
  sorry

-- validate が ok を返すならば init チェックは通過している
-- 証明方針: validate の if/match の case-analysis
--   isEmpty false (validate_ok_nonempty)
--   varCheck = none (some なら .inputError ≠ .ok)
--   checkInit = some true (none → .inputError, some false → .violation)
theorem validate_init_ok (spec : Spec) (trace : Trace) (cov : Array (String × Nat))
    (h : Checker.validate spec trace = .ok trace.size cov) :
    Checker.checkInit spec (trace[0]!) = some true := by
  sorry

-- validate が ok を返すならば全ステップで checkInvariants は none を返している
-- 証明方針: Id.run do ループの帰納法
--   some を返すアームは early return して .violation/.inputError を返すため .ok と矛盾
theorem validate_invs_ok (spec : Spec) (trace : Trace) (cov : Array (String × Nat))
    (h : Checker.validate spec trace = .ok trace.size cov)
    (i : Nat) (hi : i < trace.size) :
    Checker.checkInvariants spec (trace[i]!) i = none := by
  sorry

-- validate が ok を返すならば各遷移で checkStep は some を返している
-- 証明方針: Id.run do ループが early return しない証明
--   checkStep が none なら .violation ≠ .ok
theorem validate_steps_ok (spec : Spec) (trace : Trace) (cov : Array (String × Nat))
    (h : Checker.validate spec trace = .ok trace.size cov)
    (i : Nat) (hi : i + 1 < trace.size) :
    ∃ name diag, Checker.checkStep spec (trace[i]!) (trace[i + 1]!) = (some name, diag) := by
  sorry

-- メインの健全性定理: validate が ok を返す ⟹ ValidBehavior
-- これが Thembi の「Verified Checker」設計原則の中核。
theorem checker_sound (spec : Spec) (trace : Trace) (cov : Array (String × Nat))
    (h : Checker.validate spec trace = .ok trace.size cov) :
    ValidBehavior spec trace := {
  nonempty    := validate_ok_nonempty spec trace cov h
  init_holds  := validate_init_ok spec trace cov h
  invs_hold   := fun i hi =>
    checkInvariants_sound spec _ i (validate_invs_ok spec trace cov h i hi)
  steps_valid := fun i hi => by
    obtain ⟨name, diag, hstep⟩ := validate_steps_ok spec trace cov h i hi
    exact checkStep_sound spec (trace[i]!) (trace[i + 1]!) name diag hstep
}

end Thembi.Semantics
