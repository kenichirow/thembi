import Thembi

open Thembi

private def loadAndValidate (specPath tracePath : String) : IO Result := do
  let specContent  ← IO.FS.readFile specPath
  let traceContent ← IO.FS.readFile tracePath
  match Parser.parseSpec specContent, Parser.parseTrace traceContent with
  | .error e, _ => throw (IO.userError s!"spec parse error: {e}")
  | _, .error e => throw (IO.userError s!"trace parse error: {e}")
  | .ok spec, .ok trace => return Checker.validate spec trace

private def assertOk (result : Result) (label : String) : IO Unit := do
  match result with
  | .ok _        => IO.println s!"[PASS] {label}"
  | .violation v => do
      IO.println s!"[FAIL] {label}"
      IO.println s!"  expected ok, got violation: {Output.resultToString (.violation v)}"

private def assertViolationKind (result : Result) (expected : String) (label : String) : IO Unit := do
  match result with
  | .ok steps => do
      IO.println s!"[FAIL] {label}"
      IO.println s!"  expected violation({expected}), got ok (steps={steps})"
  | .violation v =>
      let actual := match v.kind with
        | .init           => "init"
        | .next           => "next"
        | .invariant_ n _ => s!"invariant:{n}"
      if actual == expected then
        IO.println s!"[PASS] {label}"
      else do
        IO.println s!"[FAIL] {label}"
        IO.println s!"  expected violation({expected}), got violation({actual})"

def main : IO Unit := do
  let base := "tests/fixtures"

  -- T22: 正常系
  let r1 ← loadAndValidate s!"{base}/counter_spec.json" s!"{base}/counter_ok.jsonl"
  assertOk r1 "T22: 正常系 (ok)"

  -- T23: init 違反
  let r2 ← loadAndValidate s!"{base}/counter_spec.json" s!"{base}/counter_violation_init.jsonl"
  assertViolationKind r2 "init" "T23: init 違反"

  -- T24: next 違反
  let r3 ← loadAndValidate s!"{base}/counter_spec.json" s!"{base}/counter_violation_next.jsonl"
  assertViolationKind r3 "next" "T24: next 違反"

  -- T25: invariant 違反
  let r4 ← loadAndValidate s!"{base}/counter_spec.json" s!"{base}/counter_violation_inv.jsonl"
  assertViolationKind r4 "invariant:x_bounded" "T25: invariant 違反 (x_bounded)"

  -- T26: stuttering step が合法として通る
  let r5 ← loadAndValidate s!"{base}/counter_spec.json" s!"{base}/counter_stuttering.jsonl"
  assertOk r5 "T26: stuttering step が合法"

  -- T27: frame condition 違反（言及されていない変数が変化）
  let r6 ← loadAndValidate s!"{base}/counter_spec.json" s!"{base}/counter_violation_frame.jsonl"
  assertViolationKind r6 "next" "T27: frame condition 違反"
