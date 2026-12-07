---
name: thembi-coding-loop
description: "spec.json を起点に実装コードを計装し、トレースを収集して thembi で検証するループを実行する。violation があれば診断情報をもとに実装バグか仕様の穴かを判断し、ok になるまで繰り返す。"
---

# Thembi AI コーディングループ

spec.json を持つプロジェクトで実装の仕様適合性を検証し、問題を修正するまでをループする。

## 前提

- `spec.json` が存在し `thembi` で構文チェック済みであること
- 実装コードが存在すること（テストがあれば望ましい）
- `thembi` が `PATH` に通っている、または `lake exe thembi` で実行可能であること

## ループ全体像

```
Phase 1: spec.json 理解
Phase 2: 計装仕様（instrumentation-spec.md）作成
Phase 3: トレース収集コード追加
Phase 4: テスト実行・トレース収集
Phase 5: thembi で検証
Phase 6: 結果に応じて分岐
  ok          → Phase 7: coverage 確認
  violation   → Phase 8: 診断・修正
  inputError  → 計装コードの問題を修正して Phase 4 へ
  inconclusive→ トレースが空か不完全。Phase 3 へ
```

## Phase 1: spec.json 理解

spec.json を読んで以下を把握する:
- `variables`: 追跡すべき状態変数一覧
- `actors`: 複数コンポーネント構成か
- `next.or` の各ブランチ名と述語（どの関数呼び出しに対応するか推測）
- `invariants`: 常に確認すべき制約

## Phase 2: 計装仕様（instrumentation-spec.md）作成

`instrumentation-spec.md` をプロジェクトルートに作成する。

```markdown
# Instrumentation Spec

生成日: YYYY-MM-DD
対象 spec: spec.json

## ブランチとコードの対応

| ブランチ名 | 対応関数/メソッド | emit タイミング |
|-----------|-----------------|----------------|
| increment | counter.go:Increment() | 関数末尾（状態更新後） |
| reset     | counter.go:Reset()     | 関数末尾 |

## 変数マッピング

| spec 変数 | コードのフィールド/変数 |
|-----------|----------------------|
| x         | c.Value              |
| flag      | c.Flag               |
| phase     | c.Phase              |

## トレース収集方法

テスト実行時に各操作後の状態スナップショットを JSONL ファイルへ追記する。
```

## Phase 3: トレース収集コード追加

各ブランチの実行後に JSONL 形式でスナップショットを emit する計装コードを追加する。

**emit するフィールド:**
- spec.json の `variables` に定義された変数すべて（過不足なく）
- `_event`: 実行したブランチ名（`"increment"` など）
- `_actor`: マルチアクター仕様のとき、実行したアクター名

**計装の原則:**
- 状態更新が完了した後に emit する（中途半端な状態を記録しない）
- テスト用の一時ファイルに追記する。本番コードのログとは分離する
- ファイルの先頭は初期状態（Init に対応する状態）から始める

**トレースファイル例:**
```jsonl
{"x": 0, "flag": false, "phase": "ready"}
{"x": 1, "flag": true, "phase": "running", "_event": "increment"}
{"x": 1, "flag": false, "phase": "ready", "_event": "reset"}
```

## Phase 4: テスト実行・トレース収集

```bash
# テストを実行してトレースファイルを生成
go test ./... -run TestXxx 2>&1
# または
npm test -- --reporter=trace 2>&1
```

トレースファイルが生成されていることを確認する:
```bash
wc -l trace.jsonl  # 行数 = 状態数
head -1 trace.jsonl  # 初期状態を確認
```

## Phase 5: thembi で検証

```bash
thembi spec.json trace.jsonl
```

または:
```bash
lake exe thembi spec.json trace.jsonl
```

exit code の意味:
- `0`: ok - 仕様に適合
- `1`: violation - 仕様違反あり
- `2`: inconclusive - トレースが空
- `3`: inputError - spec/trace の形式問題、または評価エラー

## Phase 6: 結果に応じた分岐

### ok の場合 → Phase 7

### violation の場合 → Phase 8

### inputError の場合

出力の `message` フィールドを確認する:
- `"variable \"X\" declared in spec but missing from trace"` → 計装コードで変数名が違う
- `"init expression could not be evaluated"` → spec の init 式の問題（`thembi-spec-gen` で確認）
- `"invariant \"X\" expression could not be evaluated"` → 型不一致（数値 vs 文字列など）

問題を修正して Phase 4 に戻る。

### inconclusive の場合

トレースが空（0行）になっている。テストが実行されていないか、emit コードが呼ばれていない。
Phase 3 に戻って emit タイミングを確認する。

## Phase 7: Coverage 確認

```json
{
  "status": "ok",
  "steps": 5,
  "coverage": {"increment": 2, "reset": 2},
  "uncovered_branches": []
}
```

`uncovered_branches` が空でない場合、そのブランチを実行するテストケースを追加して Phase 4 に戻る。

すべてのブランチがカバーされたらループ完了。

## Phase 8: Violation の診断と修正

violation の出力例:
```json
{
  "status": "violation",
  "kind": "next",
  "step": 2,
  "state": {"x": 5, "phase": "ready"},
  "next_state": {"x": 7, "phase": "running", "_event": "increment"},
  "attempted_branches": [
    {"name": "increment", "predicate_held": true, "frame_ok": false, "failed_frame_vars": ["x"]},
    {"name": "reset",     "predicate_held": false, "frame_ok": false}
  ]
}
```

**診断フロー:**

1. `kind` を確認する:
   - `init`: 初期状態が Init を満たさない → 計装の emit タイミングか Init 条件を確認
   - `next`: 状態遷移が全ブランチと不一致 → 以下の `attempted_branches` 診断へ
   - `invariant`: 不変条件違反 → 実装バグか仕様の見直しを検討

2. `attempted_branches` の各エントリを確認する:
   - `predicate_held: false`: そのブランチの事前条件を満たさない（`state` を見て確認）
   - `predicate_held: true, frame_ok: false`: 述語は成立するがフレーム条件違反
   - `failed_frame_vars`: 変化してはいけないのに変化した変数名

3. **実装バグか仕様の穴かを判断する:**

   | 状況 | 判断 | 対応 |
   |------|------|------|
   | コードが意図通りに動いているが spec と不一致 | 仕様の穴 | spec.json を修正して Phase 1 へ |
   | コードが spec の通りに動いていない | 実装バグ | 実装を修正して Phase 4 へ |
   | 計装コードが間違った状態を emit している | 計装バグ | Phase 3 へ |

4. 修正して Phase 4 に戻る。

## ループ終了条件

以下がすべて満たされたらループを終了する:
- `thembi` が `ok` を返す
- `uncovered_branches` が空
- 仮定した instrumentation-spec.md が実際の実装と一致している

終了時に以下を報告する:
- 検証に使用したトレースファイルの行数（状態数）
- coverage の内訳
- 発見・修正した問題の一覧（実装バグ / 仕様の穴 / 計装バグ）
