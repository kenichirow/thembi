# Thembi — Architecture & Formal Semantics Review

- 日付: 2026-12-06
- 対象: 現時点のREADME・仕様・アーキテクチャ
- 目的: 汎用Runtime Verificationツールとしての意味論と信頼性を確立する
- 注意: 本レビューは提示された仕様に基づく。ソースコード、ビルド、テスト、証明の実物は未確認であり、指摘は実装を確認してから修正すること。

## 1. 総評

現在のThembiは、TLA+に着想を得た有限状態列の仕様適合性チェッカーである。イベントから次状態を計算する方式ではなく、観測された現在状態と次状態の関係を述語で検査する設計を評価する。

この設計では、システムの非決定性と検査器の決定性を分離できる。非決定的な遷移であっても、実際の次状態が十分に観測されていれば、関係述語への適合性を決定論的に判定できる。

以下の方針を維持すること。

- JSONによる実行時の仕様ロード。
- 状態列を入力とする、実装言語非依存の検査器。
- TLA+に着想を得た `Init / Next / Invariant / Stuttering` の意味論。
- 純粋かつ決定論的な検証コア。CLIのI/Oはコアから分離する。
- 人間・AIエージェント・CIによる共通CLIの利用。
- 仕様と検証対象の実装の独立性。

現状はLeanで実装されたチェッカーであり、READMEの記述上、形式証明済みのチェッカーではまだない。分散システム対応の拡張よりも、まず現在の意味論を確定し、検査器の健全性を証明することを優先する。

## 2. P0: Action単位のFrame condition

READMEの「`next` に登場しないプライム変数は変化禁止」という説明では、Next全体に現れるプライム変数を集めているように読める。実装が実際にそうなっているか確認すること。

例えば、リトライActionだけが `retry_count'` を参照する場合、リクエスト送信Actionで `retry_count` が変化してはならない。Next全体の参照集合を利用すると、この不正な変更を許容する可能性がある。

### 修正方針

- Actionを明示的な単位として定義する。
- 各Actionに安定したIDを付与する。
- 各Actionの変更許可集合を定義する。暗黙のプライム変数参照から導出するなら、その規則を厳密に定義する。
- Action内のネストした選言による意図しない変更許可を避けるため、初期版では明示的な `modifies` 集合を優先するか、Actionの構文を制限する。
- Actionの述語と、そのAction固有のFrame conditionを同時に満たす場合にのみ遷移を受理する。
- 複数Actionが候補になる場合、いずれか一つが述語とFrame conditionの両方を満たせば受理する。最初に述語が成立したActionだけで判定しない。
- TLA+では通常 `UNCHANGED` を明示するため、Thembiの暗黙Frame conditionは独自の意味論であることを文書化する。

概念的な定義:

```text
ValidAction(a, s, t) :=
  Predicate(a, s, t)
  ∧ ∀ v ∉ Modifies(a), s[v] = t[v]

ValidStep(s, t) :=
  Stuttering(s, t)
  ∨ ∃ a, ValidAction(a, s, t)
```

### 受け入れ条件

- 他Actionのみが変更を許可する変数を変更した遷移が拒否される。
- 同一の変数を異なるActionで合法的に変更できる。
- 複数Actionが成立するケースで正しい受理判定になる。
- StutteringとFrame conditionの相互作用が明文化され、テストされる。

## 3. P0: 宣言的意味論の確定

実行可能な評価器・検査器から独立した仕様の意味論をLeanで定義すること。

有限状態列 `τ = [s₀, ..., sₙ]` が適合する条件は、概念的には以下である。

```text
ValidBehavior(M, τ) :=
  NonEmpty(τ)
  ∧ WellTypedStates(M, τ)
  ∧ Init(M, s₀)
  ∧ ∀ i ≤ n, Invariant(M, sᵢ)
  ∧ ∀ i < n, ValidStep(M, sᵢ, sᵢ₊₁)
```

次の意味論を明文化する。

| 項目 | 要求 |
|---|---|
| Init | 最初の状態に対して評価する |
| Next | 隣接する二状態の関係として評価する |
| Invariant | 初期状態・中間状態・最終状態のすべてで評価する |
| Stuttering | 宣言済み状態変数の値がすべて等しい場合に合法とする |
| Frame | Action単位で変更可能な変数を制限する |
| 変数参照 | 現在値・次状態値の有効範囲を定義する |
| 演算子 | 型、引数個数、数値演算、等価性、nullの意味論を定義する |
| 不正な式 | falseと評価エラーを区別する |
| 追加フィールド | 状態変数への射影とメタデータの扱いを定義する |

`ValidBehavior` を `check = ok` と定義してはならない。宣言的意味論は実装とは独立に理解・レビュー可能でなければならない。

Safetyについては、観測された有限の違反接頭辞を検出することと、将来も違反しないことを保証することを区別する。有限トレースの受理は無限の振る舞いの安全性やLivenessの証明ではない。

## 4. P0: Checker Soundnessの形式証明

Leanによる証明を主要な成果物とする。少なくとも以下の定理または同等の保証を整備する。

| 定理（仮称） | 証明対象 |
|---|---|
| `eval_sound` | 式の評価結果が宣言的意味論に適合する |
| `frame_sound` | 許可されない状態変数は変化しない |
| `step_sound` | 受理した遷移は有効なActionまたはStutteringである |
| `trace_sound` | 受理した有限状態列は形式仕様に適合する |
| `invariant_sound` | 受理した状態列の全状態でInvariantが成立する |
| `violation_sound` | 報告した意味論的違反が実際の違反に対応する |
| `checker_complete` | 対応範囲内の適合する状態列を拒否しない（可能な範囲で証明） |

中心定理の概念例:

```lean
theorem checker_sound
    (spec : WellTypedSpec)
    (trace : Trace) :
    check spec trace = .ok →
    ValidBehavior spec trace := by
  -- actual proof required
```

コード例の型・コンストラクタ名は概念的なものであり、実装に合わせて調整すること。

### 証明の健全性

- `sorry`、`admit`、未承認の公理を禁止する。
- `unsafe` などによる証明義務の迂回を禁止する。
- `#print axioms` 等で中心定理の依存関係を監査する。
- 証明を通すために仕様や定理を暗黙的に弱めない。
- JSONパーサー、Elaboration、外部観測、コンパイル済み実行ファイルなど、証明の対象外となる信頼境界を明示する。

汎用チェッカーのSoundnessは、個々のモデルの全到達可能状態における安全性の証明とは異なる。また、観測されていない実装の振る舞いまでは保証しない。

## 5. P0: 不正入力と観測不足の区別

現状の `ok / violation` だけでは、仕様違反と検証不能を区別できない可能性がある。

| Status | 意味 |
|---|---|
| `ok` | 入力状態列が仕様に適合する |
| `violation` | 妥当な入力に対する具体的な仕様違反 |
| `inconclusive` | 観測不足・順序不明等で適合性を確定できない |
| `error` | 不正な仕様・入力形式・評価エラー・未対応機能等 |

終了コードは例えば `0 / 1 / 2 / 3` とし、正式な契約を文書化する。

以下のケースを明示的に処理する。

- 空トレース。空であることを理由に `ok` としない。
- 不正JSON、変数欠落、未知の変数参照、重複宣言。
- 不正な演算子、引数個数、型の不一致。
- InitやInvariantでのプライム変数参照。
- 途中から取得された状態列や、欠落した状態遷移。
- 順序が不明な分散ログ。

観測の完全性を状態列だけから一般に判定することはできない。`ok` は供給された状態列への適合を意味するものとし、実システム全体への保証を主張する場合は、別途観測契約と証跡を必要とする。

## 6. P1: 型付き仕様・型付きAST

現状の変数名のみの宣言から、型付き状態変数の宣言へ移行することを検討する。

```json
{
  "variables": {
    "order_id": {"type": "string"},
    "phase": {
      "type": "enum",
      "values": ["pending", "awaiting_mor", "completed", "failed", "refunded"]
    },
    "amount_jpy": {"type": "int"},
    "retry_count": {"type": "nat"},
    "mor_response": {
      "type": "optional",
      "of": {"type": "enum", "values": ["success", "failure"]}
    }
  }
}
```

この形式は提案であり、既存のJSON仕様との互換性や移行方法はADRで決定する。

- JSONを名前解決・型検査済みのASTへElaborateする。
- Indexed inductive type等を利用し、不正な式を内部表現として構築できない設計を優先する。
- GuardやInvariantはBoolean型の式に制限する。
- 型不一致を単なる述語の不成立として扱わない。
- 文字列リテラルと `$x` 形式の変数参照の衝突を解決する。明示的な変数参照構文も検討する。
- 数値精度、負数、自然数の減算、null、enum、optionalの意味を明示する。

型付きASTへの移行が中心定理に大きく影響する場合、P0の証明と並行して設計を確定し、不要な証明の作り直しを避けること。

## 7. P1: Action ID・カバレッジ・検証証跡

AIエージェントが未検証の振る舞いを探索できるようにする。

```json
{
  "status": "ok",
  "steps": 4,
  "coverage": {
    "actions": {
      "request_payment": 1,
      "mor_success": 1,
      "mor_retry": 0,
      "mor_failure": 0,
      "refund": 1
    },
    "invariants_checked": 12,
    "stuttering_steps": 0
  },
  "uncovered_actions": ["mor_retry", "mor_failure"]
}
```

上記は出力例であり、実測値ではない。

- `steps` が状態数か遷移数かを明示する。可能なら `state_count` と `transition_count` を分離する。
- Actionに安定したIDを付ける。
- 複数Actionに適合する遷移は、適合候補の集合として報告するか、実行時のAction IDを観測する。実際に実行されたActionを根拠なく断定しない。
- 仕様・入力トレースのハッシュ、チェッカーバージョン、スキーマバージョンを出力する。
- 仕様違反にはAction候補、違反箇所、状態、期待された制約を含める。

Action Coverageは全状態空間のカバレッジではない。未到達Action、境界値、並行実行の組み合わせなどは別途評価する。

## 8. P2: 分散システム対応とOpenTelemetry

観測された分散イベントから状態列を構築する責務と、状態列を検査する責務を分離する。

```text
Application / Effect Boundaries
        ↓
OpenTelemetry / Structured Logs
        ↓
Trace Reconstruction
  - Correlation
  - Deduplication
  - Ordering / Causality
  - State Reconstruction
  - Observation Completeness
        ↓
Canonical State Trace (JSONL)
        ↓
Thembi / Verified Core
        ↓
Verification Evidence
```

Thembiのコアにはログ収集、ネットワーク通信、分散ログの整列、永続化を持ち込まない。Vector型のElixirパイプラインは将来的な外部アダプターとして位置付ける。

### Actor Ownership

- 各状態変数の所有者を定義する。
- `_actor` は原則として直前状態から当該状態への遷移を実行した主体として定義する。初期状態の扱いも明記する。
- Actionのactorと観測されたactorの整合性を検査する。
- 他actorの所有変数を変更する遷移を拒否する。
- Actionの変更許可集合とactorの所有変数集合の両方による制約を適用する。
- `_actor` は状態変数ではなく遷移メタデータとして扱い、Stutteringの比較対象を明示する。

Actor Ownershipだけでは、分散ログの因果順序、観測漏れ、メッセージ配送、原子的な複数主体更新を解決できない。初期版の単一actor遷移モデルの制約を明記する。

### Observability Contract

- OTel Trace IDと業務トランザクションIDを区別する。
- タイムスタンプ順を因果順序として無条件に採用しない。
- 書き込み・HTTPリクエスト等の副作用境界で観測する。
- 状態更新の要求と実際の成功・確定を区別する。
- イベントの欠落、重複、順序不明を検出可能なプロトコルを検討する。
- 状態再構築器が生成する状態列と元の観測データの対応を追跡可能にする。
- 将来的に部分順序を扱う場合、任意の一つの線形化を選んだ結果だけで全実行の適合性を主張しない。

## 9. テスト戦略

形式証明と実証テストを相互補完的に用いる。

| 対象 | 手段 |
|---|---|
| 宣言的意味論と検査器 | Leanによる証明 |
| Parser / Elaborator | 正常・不正入力テスト |
| CLI / JSONL | 統合テスト、終了コード検査 |
| Frame / Actor Ownership | 正常・違反・曖昧なActionの回帰テスト |
| OTel Adapter | 実際のOTLP JSON Fixtureによる検査 |
| 汎用性 | 小規模モデルの網羅的検査またはPBT |
| 個別モデル | Positive Witness / Negative Witness |

既存のテストT21–T27を確認し、以下の回帰テストを追加すること。

- Action間のFrame conditionの混同。
- 述語が成立する複数Actionのうち一つだけがFrameを満たす場合。
- 初期・中間・最終状態それぞれでのInvariant違反。
- 空トレース、単一状態、Stuttering。
- 不正な型や演算子のエラー分類。
- 他actorの状態変更、actorメタデータの欠落。
- 同じ入力に対する決定論的な結果。

## 10. 実装優先順位

| 優先度 | 対象 |
|---|---|
| P0 | Action単位のFrame condition |
| P0 | 宣言的意味論の確定 |
| P0 | Checker Soundness・違反証跡の証明 |
| P0 | 空トレース・不正入力・観測不足の扱い |
| P1 | 型付きAST・型付き状態変数（証明との依存関係を先に整理） |
| P1 | Action ID・カバレッジ出力 |
| P1 | モデル・トレースのハッシュとバージョン |
| P2 | OpenTelemetry Adapter |
| P2 | 分散状態の再構築・Actor Ownership |
| P3 | 量化・集合・Map |
| P3 | 有界時間のTemporal Property |

## 11. エージェントへの実行指示

1. 現在のREADME、Leanソース、テストを読み、各指摘が実装に該当するか確認する。
2. 意味論上の問題と単なるドキュメント上の問題を区別する。
3. P0の修正方針と証明義務を `SPEC.md` およびADRに記録する。
4. 必要な型付き内部表現の設計を確定する。
5. 回帰テストを追加し、P0を実装する。
6. Leanによる中心定理の証明を完成させる。
7. `lake build` とテストを実行し、定理の依存公理を監査する。
8. P0が完了するまで分散対応や新規演算子の拡張を優先しない。

### Definition of Done（次のマイルストーン）

- [ ] Action単位のFrame conditionが意味論・実装・テストで一致している。
- [ ] `ValidBehavior` がチェッカーとは独立に定義されている。
- [ ] 中心定理のSoundnessがLeanで証明されている。
- [ ] 意味論的違反と検証エラーが区別されている。
- [ ] 空トレースや不正なモデルが誤って受理されない。
- [ ] 証明にプレースホルダーや未承認の公理がない。
- [ ] ビルドと回帰テストの実行結果が記録されている。
- [ ] READMEの保証範囲が実際の証明・実装と一致している。

### 提出する検証レポート

- 指摘ごとの確認結果と修正内容。
- 変更した意味論とADR。
- 証明した定理の名前・命題・依存公理。
- 実行したコマンドと実際のビルド・テスト結果。
- 未対応ケースと残存リスク。
- 人間による判断が必要な事項。

証明やテストを通すために仕様を暗黙的に弱めないこと。確認できていない結果を成功として報告しないこと。

## 12. 最終方針

Thembiの価値は、大規模なログ処理基盤を構築することではなく、実装から独立した正しさの判定系を提供することにある。

人間は形式仕様、観測契約、検証範囲と結果をレビューする。エージェントは実装・実行・検証・反例に基づく修正を自律的に繰り返す。

まず小さな形式意味論を証明済みのコアとして確立し、その後に表現能力と観測能力を拡張すること。

**Trust through verification.**
