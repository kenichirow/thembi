import Lean.Data.Json
import Thembi.Types

namespace Thembi.Eval

open Lean (Json JsonNumber)

-- 評価環境。現在状態と次状態を保持する。
-- 次状態は Next 評価時のみ Some。
structure Env where
  current : State
  next    : Option State := none

private def getVar (env : Env) (name : String) : Option Json :=
  if name.endsWith "'" then
    -- プライム変数は次状態から取得
    let base := name.toRawSubstring.dropRight 1 |>.toString
    env.next.bind (fun s => s.getObjVal? base |>.toOption)
  else
    env.current.getObjVal? name |>.toOption

-- JsonNumber の大小比較（整数演算のみ、Float 不使用）
-- 値: mantissa × 10^(-exponent)
-- a < b ⟺ a.mantissa × 10^b.exponent < b.mantissa × 10^a.exponent
private def jsonNumCompare (na nb : JsonNumber) : Ordering :=
  let lhs := na.mantissa * (10 : Int) ^ nb.exponent
  let rhs := nb.mantissa * (10 : Int) ^ na.exponent
  compare lhs rhs

private def jsonNumAdd (na nb : JsonNumber) : JsonNumber :=
  if na.exponent == nb.exponent then
    { mantissa := na.mantissa + nb.mantissa, exponent := na.exponent }
  else
    let maxExp := max na.exponent nb.exponent
    let lhs := na.mantissa * (10 : Int) ^ (maxExp - na.exponent)
    let rhs := nb.mantissa * (10 : Int) ^ (maxExp - nb.exponent)
    { mantissa := lhs + rhs, exponent := maxExp }

private def jsonNumSub (na nb : JsonNumber) : JsonNumber :=
  if na.exponent == nb.exponent then
    { mantissa := na.mantissa - nb.mantissa, exponent := na.exponent }
  else
    let maxExp := max na.exponent nb.exponent
    let lhs := na.mantissa * (10 : Int) ^ (maxExp - na.exponent)
    let rhs := nb.mantissa * (10 : Int) ^ (maxExp - nb.exponent)
    { mantissa := lhs - rhs, exponent := maxExp }

private def jsonNumMul (na nb : JsonNumber) : JsonNumber :=
  { mantissa := na.mantissa * nb.mantissa, exponent := na.exponent + nb.exponent }

-- Json の数値比較
private def compareNums (a b : Json) : Option Ordering :=
  match a, b with
  | Json.num na, Json.num nb => some (jsonNumCompare na nb)
  | _, _                     => none

-- 式を評価して Json 値を返す。
-- エラー（型不一致、未定義変数）は none を返す。
partial def evalExpr (env : Env) (expr : Expr) : Option Json :=
  match expr with
  | .lit v      => some v
  | .var name   => getVar env name
  | .eq a b     => do
      let va ← evalExpr env a
      let vb ← evalExpr env b
      return Json.bool (va == vb)
  | .neq a b    => do
      let va ← evalExpr env a
      let vb ← evalExpr env b
      return Json.bool (va != vb)
  | .lt a b     => do
      let va ← evalExpr env a
      let vb ← evalExpr env b
      let ord ← compareNums va vb
      return Json.bool (ord == .lt)
  | .leq a b    => do
      let va ← evalExpr env a
      let vb ← evalExpr env b
      let ord ← compareNums va vb
      return Json.bool (ord == .lt || ord == .eq)
  | .gt a b     => do
      let va ← evalExpr env a
      let vb ← evalExpr env b
      let ord ← compareNums va vb
      return Json.bool (ord == .gt)
  | .geq a b    => do
      let va ← evalExpr env a
      let vb ← evalExpr env b
      let ord ← compareNums va vb
      return Json.bool (ord == .gt || ord == .eq)
  | .and es     =>
      -- 全要素が true のとき true。一つでも false なら false。評価不能なら none。
      es.foldl (fun acc e =>
        match acc with
        | some (Json.bool false) => some (Json.bool false)  -- short-circuit
        | some _ =>
          match evalExpr env e with
          | some (Json.bool false) => some (Json.bool false)
          | some (Json.bool true)  => some (Json.bool true)
          | _                      => none
        | none => none
      ) (some (Json.bool true))
  | .or es      =>
      -- いずれか true なら true。全て false なら false。評価不能なら none。
      es.foldl (fun acc e =>
        match acc with
        | some (Json.bool true) => some (Json.bool true)  -- short-circuit
        | some _ =>
          match evalExpr env e with
          | some (Json.bool true)  => some (Json.bool true)
          | some (Json.bool false) => some (Json.bool false)
          | _                      => none
        | none => none
      ) (some (Json.bool false))
  | .not e      => do
      let v ← evalExpr env e
      match v with
      | Json.bool b => return Json.bool (!b)
      | _           => none
  | .add a b    => do
      let va ← evalExpr env a
      let vb ← evalExpr env b
      match va, vb with
      | Json.num na, Json.num nb => return Json.num (jsonNumAdd na nb)
      | _, _                     => none
  | .sub a b    => do
      let va ← evalExpr env a
      let vb ← evalExpr env b
      match va, vb with
      | Json.num na, Json.num nb => return Json.num (jsonNumSub na nb)
      | _, _                     => none
  | .mul a b    => do
      let va ← evalExpr env a
      let vb ← evalExpr env b
      match va, vb with
      | Json.num na, Json.num nb => return Json.num (jsonNumMul na nb)
      | _, _                     => none
  | .in_ a arr  => do
      let va   ← evalExpr env a
      let varr ← evalExpr env arr
      match varr with
      | Json.arr elems => return Json.bool (elems.contains va)
      | _              => none

-- 式をブール値として評価する。
-- none は評価エラー（型不一致・未定義変数）を意味し、false とは区別する。
def evalBool (env : Env) (expr : Expr) : Option Bool :=
  match evalExpr env expr with
  | some (Json.bool b) => some b
  | _                  => none

end Thembi.Eval
