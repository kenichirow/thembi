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
  sorry

-- 補題: checkStep が Some name を返す ⟹ ValidStep
-- checkStep は (Option String × Array BranchAttempt) を返す。
-- Some name は合法ステップが存在することを意味する。
theorem checkStep_sound (spec : Spec) (s t : State) (name : String) (diag : Array BranchAttempt)
    (h : Checker.checkStep spec s t = (some name, diag)) :
    ValidStep spec s t := by
  sorry

-- 補題: checkInvariants が none を返す ⟹ AllInvariantsHold
theorem checkInvariants_sound (spec : Spec) (state : State) (step : Nat)
    (h : Checker.checkInvariants spec state step = none) :
    AllInvariantsHold spec state := by
  sorry

-- メインの健全性定理: validate が ok を返す ⟹ ValidBehavior
-- これが Thembi の「Verified Checker」設計原則の中核。
theorem checker_sound (spec : Spec) (trace : Trace) (cov : Array (String × Nat))
    (h : Checker.validate spec trace = .ok trace.size cov) :
    ValidBehavior spec trace := by
  constructor
  · exact validate_ok_nonempty spec trace cov h
  all_goals sorry

end Thembi.Semantics
