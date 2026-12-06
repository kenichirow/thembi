import Lean.Data.Json
import Thembi.Types

namespace Thembi.Parser

open Lean (Json)

-- JSON 文字列から Expr をパースする。
-- 文字列はリテラルではなく変数名として扱う。
-- 数値・真偽値・null はリテラル。
partial def parseExpr (j : Json) : Except String Expr :=
  match j with
  -- 数値・真偽値・null はリテラル。
  -- 文字列は "$x" なら変数 x、それ以外は文字列リテラル。
  -- プライム変数は "$x'" で表現。
  | Json.null       => .ok (.lit Json.null)
  | Json.bool b     => .ok (.lit (Json.bool b))
  | Json.num n      => .ok (.lit (Json.num n))
  | Json.str s      =>
    if s.startsWith "$" then
      .ok (.var (s.toRawSubstring.drop 1 |>.toString))
    else
      .ok (.lit (Json.str s))
  | Json.arr elems  =>
    -- 配列リテラル（in の第2引数として使われる）
    .ok (.lit (Json.arr elems))
  | Json.obj kvs    =>
    -- {"op": args} 形式。op はキー名から判断。
    match kvs.toList with
    | [(key, args)] => parseOp key args
    | [] => .error "empty object is not a valid expression"
    | pairs =>
      -- description キーを持つ and/or の場合を考慮して
      -- description を除いた残りを取り出す
      let meaningful := pairs.filter (fun (k, _) => k != "description" && k != "actor" && k != "name")
      match meaningful with
      | [(key, args)] => parseOp key args
      | _ => .error s!"expression object must have exactly one operator key, got: {pairs.map (·.1)}"

where
  parseOp (key : String) (args : Json) : Except String Expr := do
    match key with
    | "eq"  => parseBinOp Expr.eq args
    | "neq" => parseBinOp Expr.neq args
    | "lt"  => parseBinOp Expr.lt args
    | "leq" => parseBinOp Expr.leq args
    | "gt"  => parseBinOp Expr.gt args
    | "geq" => parseBinOp Expr.geq args
    | "add" => parseBinOp Expr.add args
    | "sub" => parseBinOp Expr.sub args
    | "mul" => parseBinOp Expr.mul args
    | "not" => do
        let e ← parseExpr args
        return .not e
    | "and" => parseNaryOp Expr.and args
    | "or"  => parseNaryOp Expr.or args
    | "in"  =>
        match args with
        | Json.arr elems =>
          if elems.size != 2 then
            .error "\"in\" requires exactly 2 arguments"
          else do
            let a   ← parseExpr elems[0]!
            let arr ← parseExpr elems[1]!
            return .in_ a arr
        | _ => .error "\"in\" requires an array argument"
    | other => .error s!"unknown operator: {other}"

  parseBinOp (ctor : Expr → Expr → Expr) (args : Json) : Except String Expr := do
    match args with
    | Json.arr elems =>
      if elems.size != 2 then
        .error "binary operator requires exactly 2 arguments"
      else do
        let a ← parseExpr elems[0]!
        let b ← parseExpr elems[1]!
        return ctor a b
    | _ => .error "binary operator requires an array argument"

  parseNaryOp (ctor : Array Expr → Expr) (args : Json) : Except String Expr := do
    match args with
    | Json.arr elems => do
        let es ← elems.mapM parseExpr
        return ctor es
    | _ => .error "n-ary operator requires an array argument"

def parseInvariant (j : Json) : Except String Invariant := do
  let name ← match j.getObjValAs? String "name" with
    | .ok v => pure v
    | .error e => .error s!"invariant missing \"name\": {e}"
  let description := j.getObjValAs? String "description" |>.toOption |>.getD ""
  let exprJson ← match j.getObjVal? "expr" with
    | .ok v => pure v
    | .error e => .error s!"invariant missing \"expr\": {e}"
  let expr ← parseExpr exprJson
  return { name, description, expr }

-- nextJson が {"or": [...]} なら各ブランチの name/actor タグを抽出して返す
-- そうでなければ単一のタグなしブランチを返す
private def extractActorBranches (nextJson : Json) : Array (Option String × Option String × Json) :=
  match nextJson with
  | Json.obj kvs =>
    let pairs := kvs.toList.filter (fun (k, _) => k != "description" && k != "actor" && k != "name")
    match pairs with
    | [("or", Json.arr branches)] =>
      branches.mapIdx fun i branch =>
        let name  := branch.getObjValAs? String "name"  |>.toOption
        let actor := branch.getObjValAs? String "actor" |>.toOption
        let autoName := name.getD s!"branch_{i}"
        (some autoName, actor, branch)
    | _ => #[(some "branch_0", none, nextJson)]
  | _ => #[(some "branch_0", none, nextJson)]

def parseSpec (s : String) : Except String Spec := do
  let j ← Lean.Json.parse s
  let description := j.getObjValAs? String "description" |>.toOption |>.getD ""
  let varsJson ← match j.getObjVal? "variables" with
    | .ok v => pure v
    | .error e => .error s!"spec missing \"variables\": {e}"
  let variables ← match varsJson with
    | Json.arr elems =>
      elems.mapM fun e => match e with
        | Json.str s => pure s
        | _ => .error "variables must be an array of strings"
    | _ => .error "\"variables\" must be an array"
  let initJson ← match j.getObjVal? "init" with
    | .ok v => pure v
    | .error e => .error s!"spec missing \"init\": {e}"
  let init ← parseExpr initJson
  let nextJson ← match j.getObjVal? "next" with
    | .ok v => pure v
    | .error e => .error s!"spec missing \"next\": {e}"
  let next ← parseExpr nextJson
  let invsJson := j.getObjVal? "invariants" |>.toOption |>.getD (Json.arr #[])
  let invariants ← match invsJson with
    | Json.arr elems => elems.mapM parseInvariant
    | _ => .error "\"invariants\" must be an array"
  -- actors セクション: {"billing": ["billing.phase", ...], "mor": [...]}
  let actorVars : Array (String × Array String) ←
    match j.getObjVal? "actors" with
    | .error _ => pure #[]
    | .ok (Json.obj kvs) =>
      kvs.toList.toArray.mapM fun (actorName, varsJson) => do
        match varsJson with
        | Json.arr elems =>
          let vars ← elems.mapM fun e => match e with
            | Json.str s => pure s
            | _ => .error s!"actor \"{actorName}\" の変数名は文字列である必要があります"
          return (actorName, vars)
        | _ => .error s!"actor \"{actorName}\" の変数リストは配列である必要があります"
    | .ok _ => .error "\"actors\" はオブジェクトである必要があります"
  -- nextJson から name/actor-tagged ブランチを抽出してパース
  let branchPairs := extractActorBranches nextJson
  let actorBranches ← branchPairs.mapM fun (name, actor, branchJson) => do
    let expr ← parseExpr branchJson
    return ({ name := name.getD "branch_0", actor, expr } : ActorBranch)
  return { description, variables, actorVars, init, next, actorBranches, invariants }

-- JSONL を State の配列にパースする。空行はスキップ。
def parseTrace (s : String) : Except String Trace := do
  let lines := s.splitOn "\n"
  let states ← lines.toArray.filterMap (fun line =>
    let trimmed := line.toRawSubstring.trim.toString
    if trimmed.isEmpty then none else some trimmed
  ) |>.mapM fun line => do
    let j ← Lean.Json.parse line
    match j with
    | Json.obj _ => pure j
    | _ => .error s!"trace line must be a JSON object, got: {line}"
  return states

end Thembi.Parser
