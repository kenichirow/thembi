import Lean.Data.Json

namespace Thembi

-- State は JSON object。変数名から値へのマッピング。
abbrev State := Lean.Json

-- Trace は状態の有限列。
abbrev Trace := Array State

-- 式の型。仕様の Init / Next / Invariant を記述するために使う。
-- プライム変数（"x'"）は次状態の変数を指す。
inductive Expr where
  -- リテラル
  | lit   (v : Lean.Json)
  -- 変数参照（"x" は現在状態、"x'" は次状態）
  | var   (name : String)
  -- 比較
  | eq    (a b : Expr)
  | neq   (a b : Expr)
  | lt    (a b : Expr)
  | leq   (a b : Expr)
  | gt    (a b : Expr)
  | geq   (a b : Expr)
  -- 論理
  | and   (es : Array Expr)
  | or    (es : Array Expr)
  | not   (e : Expr)
  -- 算術
  | add   (a b : Expr)
  | sub   (a b : Expr)
  | mul   (a b : Expr)
  -- 配列メンバー
  | in_   (a : Expr) (arr : Expr)
  deriving Inhabited

structure Invariant where
  name        : String
  description : String
  expr        : Expr
  deriving Inhabited

-- next の各 or-ブランチをアクター情報付きで保持する
structure ActorBranch where
  name  : String         -- ブランチ識別子。省略時は "branch_N" が自動付与される
  actor : Option String  -- Some "billing" | None（グローバルブランチ）
  expr  : Expr
  deriving Inhabited

structure Spec where
  description   : String
  variables     : Array String
  actorVars     : Array (String × Array String)  -- (actor名, そのアクターが所有する変数名の配列)
  init          : Expr
  next          : Expr
  actorBranches : Array ActorBranch              -- next の or-ブランチをアクタータグ付きで展開したもの
  invariants    : Array Invariant
  deriving Inhabited

-- checkStep の各ブランチの試行結果
structure BranchAttempt where
  name         : String
  predicateHeld : Bool          -- 述語が true だったか
  frameOk      : Bool           -- フレーム条件が OK だったか
  failedVars   : Array String   -- フレーム条件で失敗した変数名
  deriving Inhabited

inductive ViolationKind where
  | init
  | next (attempts : Array BranchAttempt)  -- 試みたブランチの診断情報
  | invariant_ (name : String) (description : String)
  deriving Inhabited

structure Violation where
  kind      : ViolationKind
  step      : Nat
  state     : State
  nextState : Option State  -- next 違反のときだけ Some
  deriving Inhabited

inductive Result where
  | ok           (steps : Nat) (coverage : Array (String × Nat))
  | violation    (v : Violation)
  | inconclusive (reason : String)
  | inputError   (message : String)
  deriving Inhabited

end Thembi
