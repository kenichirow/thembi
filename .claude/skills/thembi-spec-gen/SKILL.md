---
name: thembi-spec-gen
description: "PRD・設計書・仕様ドキュメントから Thembi の spec.json を生成する。状態変数・初期条件・ブランチ・不変条件を抽出してJSON化し、`thembi` で構文チェックまで実施する。"
---

# Thembi spec.json 生成

PRD または設計ドキュメントから Thembi spec.json を生成し、`thembi` で検証するまでを担当する。

## Thembi spec.json のフォーマット

```json
{
  "description": "仕様の説明",
  "variables": ["x", "phase", "flag"],
  "actors": {
    "billing": ["billing.phase", "billing.retry_count"],
    "mor":     ["mor.status"]
  },
  "init": { "and": [{"eq": ["$x", 0]}, {"eq": ["$phase", "ready"]}] },
  "next": {
    "or": [
      {
        "name":  "increment",
        "actor": "billing",
        "and":   [{"eq": ["$phase", "ready"]}, {"eq": ["$x'", {"add": ["$x", 1]}]}]
      }
    ]
  },
  "invariants": [
    {"name": "x_bounded", "description": "x は 100 未満", "expr": {"lt": ["$x", 100]}}
  ]
}
```

**フォーマット規則:**
- 変数参照: `$varname`（現在状態）、`$varname'`（次状態）
- `actors` はオプション。マルチアクター仕様のときだけ記述する
- 各 `or` ブランチには `name` を必ず付ける（識別・カバレッジ追跡に使用）
- `actor` フィールドはオプション。省略するとすべてのアクターに適用されるグローバルブランチ
- `actors` を省略した場合、単一アクター仕様として扱う

**式演算子:**

| JSON キー | 意味 | 引数 |
|-----------|------|------|
| `eq`      | 等値 | `[expr, expr]` |
| `neq`     | 非等値 | `[expr, expr]` |
| `lt`/`leq`/`gt`/`geq` | 数値比較 | `[expr, expr]` |
| `and`/`or` | 論理 | `[...expr]` |
| `not`     | 否定 | `expr` |
| `add`/`sub`/`mul` | 算術 | `[expr, expr]` |
| `in`      | 配列メンバー | `[expr, [val, ...]]` |

## 生成手順

### Step 1: ドキュメント読解と情報抽出

ドキュメントから以下を抽出する。曖昧な点は仮定を明示して先に進み、後で確認する:

- **状態変数**: システムが追跡する変数名と取りうる値の範囲
- **アクター**: 複数のコンポーネント・サービスが独立して状態を変更するか
- **初期状態**: システム起動時・リセット時の変数の初期値
- **状態遷移**: どんな条件のときに、どの変数がどう変化するか（ブランチ単位）
- **不変条件**: 常に成立しなければならない制約

### Step 2: ブランチ設計

各ブランチを決定する:
- ブランチ名はスネークケースで動作を表す動詞句にする（`increment`, `billing_start`, `mor_accept`）
- ブランチの述語（現在状態の条件）と効果（次状態への変更）を分離して記述する
- フレーム条件: 変更しない変数も `{"eq": ["$v'", "$v"]}` で明示する（特にマルチアクター仕様）
- 1つの `or` ブランチが複数の条件を持つ場合は `and` でまとめる

### Step 3: spec.json を生成する

フォーマット規則に従って spec.json を生成する。

### Step 4: 構文チェック

最小トレースを用意して `thembi` で構文チェックを実施する:

```bash
# init 状態のみの1行トレースで init チェックだけを確認
echo '{"x": 0, "phase": "ready", "flag": false}' > /tmp/minimal_trace.jsonl
thembi spec.json /tmp/minimal_trace.jsonl
# 期待: {"status": "ok", "steps": 1, ...}
```

エラーが出た場合:
- `inputError`: spec.json の構文・変数名の問題
- `violation` (kind=init): init 条件と初期状態が不一致
- parser error: JSON 形式の問題

### Step 5: 仮定を報告する

以下を出力する:
- 生成した spec.json のパス
- ドキュメントから読み取れなかった曖昧な点と、採用した仮定
- 不変条件として追加した制約とその根拠
- 次のステップ: `thembi-coding-loop` で実装との適合を検証

## 仮定を置く場合のルール

ドキュメントが曖昧な場合:
- 「XはYの範囲で変化すると仮定した」と明示する
- より厳しい制約（不変条件を追加）ではなく、ドキュメントに書かれた内容に限定する
- 観測できないビジネスルールは不変条件に含めない

## 生成例（カウンター仕様）

**入力PRD抜粋:**
> カウンターは0から始まり、`increment` で1増加する。`reset` でカウンターを0に戻す。カウンターは負にならない。

**出力 spec.json:**
```json
{
  "description": "カウンタースペック",
  "variables": ["x"],
  "init": {"eq": ["$x", 0]},
  "next": {
    "or": [
      {
        "name": "increment",
        "and": [{"eq": ["$x'", {"add": ["$x", 1]}]}]
      },
      {
        "name": "reset",
        "and": [{"eq": ["$x'", 0]}]
      }
    ]
  },
  "invariants": [
    {"name": "non_negative", "description": "x は負にならない", "expr": {"geq": ["$x", 0]}}
  ]
}
```

**採用した仮定:**
- インクリメントの事前条件は不明なため制限なしとした
- リセットの条件（いつでも可能か）は不明なため無条件とした
