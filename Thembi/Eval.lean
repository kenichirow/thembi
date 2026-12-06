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

-- JsonNumber を Float に変換（算術比較用）
private def jsonNumToFloat (n : JsonNumber) : Float :=
  let m := n.mantissa.toFloat
  let e := n.exponent
  m / (10.0 ^ e.toFloat)

-- Json の数値比較
private def compareNums (a b : Json) : Option Ordering :=
  match a, b with
  | Json.num na, Json.num nb =>
    let fa := jsonNumToFloat na
    let fb := jsonNumToFloat nb
    if fa < fb then some .lt
    else if fa > fb then some .gt
    else some .eq
  | _, _ => none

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
      | Json.num na, Json.num nb =>
        let fa := jsonNumToFloat na
        let fb := jsonNumToFloat nb
        -- 整数のみ対応（MVP）
        return Json.num { mantissa := (fa + fb).toInt64.toInt, exponent := 0 }
      | _, _ => none
  | .sub a b    => do
      let va ← evalExpr env a
      let vb ← evalExpr env b
      match va, vb with
      | Json.num na, Json.num nb =>
        let fa := jsonNumToFloat na
        let fb := jsonNumToFloat nb
        return Json.num { mantissa := (fa - fb).toInt64.toInt, exponent := 0 }
      | _, _ => none
  | .mul a b    => do
      let va ← evalExpr env a
      let vb ← evalExpr env b
      match va, vb with
      | Json.num na, Json.num nb =>
        let fa := jsonNumToFloat na
        let fb := jsonNumToFloat nb
        return Json.num { mantissa := (fa * fb).toInt64.toInt, exponent := 0 }
      | _, _ => none
  | .in_ a arr  => do
      let va   ← evalExpr env a
      let varr ← evalExpr env arr
      match varr with
      | Json.arr elems => return Json.bool (elems.contains va)
      | _              => none

-- 式がブール値 true に評価されるかを判定する。
def evalBool (env : Env) (expr : Expr) : Bool :=
  match evalExpr env expr with
  | some (Json.bool true) => true
  | _                     => false

end Thembi.Eval
