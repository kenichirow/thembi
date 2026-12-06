import Lean.Data.Json
import Thembi.Types

namespace Thembi.Output

open Lean (Json)

private def jstr (s : String) : Json := Json.str s
private def jnum (n : Nat)    : Json := Json.num n

def resultToJson (r : Result) : Json :=
  match r with
  | .ok steps =>
    Json.mkObj [
      ("status", jstr "ok"),
      ("steps",  jnum steps)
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
      | .next =>
        let withNext := match v.nextState with
          | some ns => base ++ [("next_state", ns)]
          | none    => base
        [("status",  jstr "violation"),
         ("kind",    jstr "next")]
        ++ withNext ++
        [("message", jstr "no matching next-state transition")]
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
