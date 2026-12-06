import Thembi

open Lean (Json)
open Thembi

def main : IO Unit := do
  let specContent  ← IO.FS.readFile "tests/fixtures/counter_spec.json"
  let traceContent ← IO.FS.readFile "tests/fixtures/counter_violation_inv.jsonl"
  match Parser.parseSpec specContent, Parser.parseTrace traceContent with
  | .error e, _ => IO.println s!"spec err: {e}"
  | _, .error e => IO.println s!"trace err: {e}"
  | .ok spec, .ok trace =>
      IO.println s!"trace size: {trace.size}"
      let r := Checker.validate spec trace
      IO.println (Output.resultToString r)
