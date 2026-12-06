import Lean.Data.Json
import Thembi.Types

namespace Thembi.Output

open Lean (Json)

private def jstr (s : String) : Json := Json.str s
private def jnum (n : Nat)    : Json := Json.num n

private def attemptToJson (a : BranchAttempt) : Json :=
  let base : List (String × Json) :=
    [ ("name",           jstr a.name)
    , ("predicate_held", Json.bool a.predicateHeld)
    , ("frame_ok",       Json.bool a.frameOk)
    ]
  let withVars :=
    if a.failedVars.isEmpty then base
    else base ++ [("failed_frame_vars", Json.arr (a.failedVars.map Json.str))]
  Json.mkObj withVars

def resultToJson (r : Result) : Json :=
  match r with
  | .ok steps coverage =>
    let covJson := Json.mkObj (coverage.toList.map fun (n, c) => (n, jnum c))
    let uncovered := Json.arr (coverage.filterMap fun (n, c) =>
      if c == 0 then some (Json.str n) else none)
    Json.mkObj [
      ("status",             jstr "ok"),
      ("steps",              jnum steps),
      ("coverage",           covJson),
      ("uncovered_branches", uncovered)
    ]
  | .violation v =>
    let base : List (String × Json) :=
      [ ("step",  jnum v.step)
      , ("state", v.state)
      ]
    let full : List (String × Json) :=
      match v.kind with
      | .init =>
        [("status",  jstr "violation"),
         ("kind",    jstr "init")]
        ++ base ++
        [("message", jstr "init condition not satisfied")]
      | .next attempts =>
        let withNext := match v.nextState with
          | some ns => base ++ [("next_state", ns)]
          | none    => base
        let attJson := Json.arr (attempts.map attemptToJson)
        [("status",              jstr "violation"),
         ("kind",                jstr "next")]
        ++ withNext ++
        [("message",             jstr "no matching next-state transition"),
         ("attempted_branches",  attJson)]
      | .invariant_ name description =>
        [("status",                 jstr "violation"),
         ("kind",                   jstr "invariant")]
        ++ base ++
        [("invariant_name",         jstr name),
         ("invariant_description",  jstr description),
         ("message",                jstr s!"invariant {name} violated")]
    Json.mkObj full
  | .inconclusive reason =>
    Json.mkObj [
      ("status", jstr "inconclusive"),
      ("reason", jstr reason)
    ]
  | .inputError message =>
    Json.mkObj [
      ("status",  jstr "error"),
      ("message", jstr message)
    ]

def resultToString (r : Result) : String :=
  (resultToJson r).pretty

end Thembi.Output
