# Thembi PRD

## 概要

Thembi は Runtime Verification ツール。システムの振る舞いを状態遷移仕様（JSON）として記述し、実行トレース（JSONL）がその仕様に適合しているかを決定論的に判定する。

## 背景と動機

分散システム・外部通信・マルチサービスアーキテクチャでは、システムの振る舞いが仕様通りかを実行時に確認する手段が乏しい。静的解析や単体テストでは捕捉できない「状態遷移のズレ」が本番障害の原因になる。

エージェントが自律的にシステムを動かしてコードを生成する開発フローでは、エージェントがトレースを取得して Thembi に照合することで仕様適合性をフィードバックループに組み込める。同一エンジンが本番の継続監視にも使える。

## 設計思想

**仕様と検査機を分離する。**

仕様（何が正しいか）はシステム設計者または人間がレビューした上で確定させる。検査機（仕様に照合する）は決定論的で純粋な関数として実装する。エージェントはトレース取得と違反への対応を担うが、仕様の中身には関知しない。

## 利用フロー

### 開発時

```
人間が仕様ファイルを定義・レビューして承認
  ↓
エージェントがシステムを動かしてトレースを取得
  ↓
Thembi が仕様 + トレースを照合して Ok / Violation を返す
  ↓
Violation があればエージェントがコードを修正して再試行
```

### 本番時

```
システム稼働中にトレースをログとして収集
  ↓
Thembi が仕様 + トレースを照合
  ↓
Violation があればアラート
```

## スコープ（MVP）

### 対象

- 単一プロセスの直列トレース
- Safety property（Invariant 検査）
- Init 条件検査
- Next-state 遷移検査

### 対象外（MVP 以降）

- Liveness property（◇P、□◇P）
- 並行プロセス・マルチサービスのトレース合流
- 確率的遷移
- 連続時間モデル

## 仕様フォーマット（spec.json）

```json
{
  "description": "仕様の説明",
  "variables": ["x", "flag", "phase"],

  "init": {
    "and": [
      {"eq": ["x", 0]},
      {"eq": ["flag", false]},
      {"eq": ["phase", "ready"]}
    ]
  },

  "next": {
    "or": [
      {
        "description": "increment",
        "and": [
          {"eq":  ["flag", false]},
          {"eq":  ["x'", {"add": ["x", 1]}]},
          {"eq":  ["flag'", true]},
          {"eq":  ["phase'", "running"]}
        ]
      },
      {
        "description": "reset",
        "and": [
          {"eq":  ["flag", true]},
          {"eq":  ["flag'", false]},
          {"eq":  ["x'", "x"]},
          {"eq":  ["phase'", "ready"]}
        ]
      }
    ]
  },

  "invariants": [
    {
      "name": "x_bounded",
      "description": "カウンターは10を超えてはならない",
      "expr": {"leq": ["x", 10]}
    },
    {
      "name": "valid_phase",
      "description": "phase は常に ready か running のいずれか",
      "expr": {"in": ["phase", ["ready", "running"]]}
    }
  ]
}
```

### 変数の制約

- `variables` に宣言した変数がトレースに欠けている場合はエラー
- トレースに `variables` 以外のフィールドがある場合は無視
- `next` に登場しないプライム変数は **変化禁止**（frame condition）

### 式（Expr）の演算子

**比較**

| 演算子 | 意味 |
|---|---|
| `{"eq": [a, b]}` | a = b |
| `{"neq": [a, b]}` | a ≠ b |
| `{"lt": [a, b]}` | a < b |
| `{"leq": [a, b]}` | a ≤ b |
| `{"gt": [a, b]}` | a > b |
| `{"geq": [a, b]}` | a ≥ b |

**論理**

| 演算子 | 意味 |
|---|---|
| `{"and": [...]}` | 全て真 |
| `{"or": [...]}` | いずれか真 |
| `{"not": expr}` | 否定 |

**算術**

| 演算子 | 意味 |
|---|---|
| `{"add": [a, b]}` | a + b |
| `{"sub": [a, b]}` | a - b |
| `{"mul": [a, b]}` | a × b |

**その他**

| 演算子 | 意味 |
|---|---|
| `{"in": [a, arr]}` | a が配列 arr に含まれる |

**リテラルと変数の区別**

- `$` プレフィックス付き文字列 → 変数名（例: `"$x"`）
- 数値・真偽値・null・プレフィックスなし文字列 → リテラル（例: `0`, `true`, `null`, `"ready"`）
- プライム変数 → `"$x'"` で表現（次状態の x）

## トレースフォーマット（trace.jsonl）

JSONL。1行が1状態。

```jsonl
{"x": 0, "flag": false, "phase": "ready"}
{"x": 1, "flag": true,  "phase": "running"}
{"x": 1, "flag": false, "phase": "ready"}
{"x": 2, "flag": true,  "phase": "running"}
```

## 出力フォーマット（result.json）

**成功**

```json
{"status": "ok", "steps": 42}
```

**init 違反**

```json
{
  "status": "violation",
  "kind": "init",
  "step": 0,
  "state": {"x": 1, "flag": false, "phase": "ready"},
  "message": "init condition not satisfied"
}
```

**next 違反**

```json
{
  "status": "violation",
  "kind": "next",
  "step": 2,
  "state":      {"x": 1, "flag": false, "phase": "ready"},
  "next_state": {"x": 5, "flag": true,  "phase": "running"},
  "message": "no matching next-state transition"
}
```

**invariant 違反**

```json
{
  "status": "violation",
  "kind": "invariant",
  "invariant_name": "x_bounded",
  "invariant_description": "カウンターは10を超えてはならない",
  "step": 7,
  "state": {"x": 11, "flag": true, "phase": "running"},
  "message": "invariant x_bounded violated"
}
```

## 検査アルゴリズム（決定論的）

```
1. trace[0] ⊨ Init を検査 → 失敗なら ViolationInit を返す
2. 各 i について:
   a. trace[i] ⊨ Invariant を検査 → 失敗なら ViolationInv を返す
   b. i < len-1 のとき (trace[i], trace[i+1]) ⊨ [Next]_vars を検査
      - Next が一致 → ok
      - Next が不一致かつ全変数が不変（stuttering step）→ ok
      - それ以外 → ViolationNext を返す
3. 最後まで通過したら Ok を返す
```

## 実装

- 言語: Lean 4
- 入力: spec.json のパス + trace.jsonl のパス（CLI 引数）
- 出力: stdout に result.json
- 副作用なし（ファイル読み込み以外）

## 未解決事項

- 並行プロセスのトレース合流（MVP 以降）
- Liveness property の有限トレースでの近似判定（MVP 以降）
- 仕様ファイルのバリデーションエラーの詳細フォーマット
- 大規模トレース（数百万行）への性能要件
