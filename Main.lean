import Thembi

open Thembi

def main (args : List String) : IO Unit := do
  match args with
  | [specPath, tracePath] =>
    let specContent  ← IO.FS.readFile specPath
    let traceContent ← IO.FS.readFile tracePath
    match Parser.parseSpec specContent, Parser.parseTrace traceContent with
    | .error e, _ =>
      IO.eprintln s!"Error parsing spec: {e}"
      IO.Process.exit 3
    | _, .error e =>
      IO.eprintln s!"Error parsing trace: {e}"
      IO.Process.exit 3
    | .ok spec, .ok trace =>
      let result := Checker.validate spec trace
      IO.println (Output.resultToString result)
      match result with
      | .ok _ _         => pure ()
      | .violation _    => IO.Process.exit 1
      | .inconclusive _ => IO.Process.exit 2
      | .inputError _   => IO.Process.exit 3
  | _ =>
    IO.eprintln "Usage: thembi <spec.json> <trace.jsonl>"
    IO.Process.exit 1
