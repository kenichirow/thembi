# Tasks

## 進行中

なし

## 未着手

### P1: 次フェーズ
- [ ] P1-01: Typed AST / 型付き変数（Soundness 証明の基盤強化に必要）
- [ ] P1-02: Action ID と coverage 出力（どのブランチが実行されたか）
- [ ] P2-01: OpenTelemetry アダプター
- [ ] P2-02: 分散システムの状態再構築

### Soundness 証明の完成（sorry 解消）
- [ ] S01: `validate_ok_nonempty` 証明（Array.isEmpty の unfold + omega）
- [ ] S02: `checkInvariants_sound` 証明（foldl 帰納法）
- [ ] S03: `checkStep_sound` 証明（branches.any の unfold + BranchFrameOk への接続）
- [ ] S04: `checker_sound` メイン定理（S01-S03 を使って構成）

## 完了

### 環境構築
- [x] T01: elan 4.5.0 インストール済み
- [x] T02: Lean 4.36.0 プロジェクト初期化済み（lake）
- [x] T03: batteries v4.36.0 追加済み、ビルド確認済み

### コアデータ型
- [x] T04: Value 型 → Lean.Json を abbrev として利用
- [x] T05: State 型 → Lean.Json (obj) を abbrev として利用
- [x] T06: Expr 型 → Thembi/Types.lean に inductive で定義
- [x] T07: Spec 型 → Thembi/Types.lean に structure で定義
- [x] T08: Trace 型 → Array State を abbrev として利用
- [x] T09: Result 型 → Thembi/Types.lean に inductive で定義

### JSON パーサー
- [x] T10: Value の JSON パーサー → Lean.Json.parse を利用
- [x] T11: Expr の JSON パーサー → Thembi/Parser.lean に実装
- [x] T12: Spec の JSON パーサー → Thembi/Parser.lean に実装
- [x] T13: Trace の JSONL パーサー → Thembi/Parser.lean に実装（空行スキップ）

### 式評価器
- [x] T14: evalExpr の実装 → Thembi/Eval.lean
- [x] T15: evalBool の実装 → Thembi/Eval.lean
- [x] T16: プライム変数（次状態）のサポート → Env.next で処理

### チェッカー
- [x] T17: checkInit の実装
- [x] T18: checkStep の実装（frame condition 含む）
- [x] T19: checkInvariants の実装
- [x] T20: validate の実装

### CLI
- [x] T21: Main.lean の実装（thembi <spec.json> <trace.jsonl>）
- [x] T22: Output.lean の実装（JSON 出力）

### 分散システム対応
- [x] T23: ActorBranch 型の追加（actor タグ付き or ブランチ）
- [x] T24: Spec.actorVars の追加（アクター所有変数マップ）
- [x] T25: Parser の更新（actors セクション + actor タグ）
- [x] T26: Checker の更新（_actor フィールド + per-actor frame condition）
- [x] T27: billing/MOR フィクスチャ作成

### THEMBI_REVIEW.md 対応（P0）
- [x] R01: P0 Frame condition バグ修正 → per-branch primed vars に変更
- [x] R02: P0 Result 型を 4 値に拡張（ok / violation / inconclusive / inputError）
         exit codes: ok=0, violation=1, inconclusive=2, inputError=3
- [x] R03: P0 ValidBehavior の宣言的定義 → Thembi/Semantics.lean
- [x] R04: P0 Checker Soundness 定理の骨格 → 4 つの sorry 付き定理で構造確立
- [x] R05: per-branch frame condition の専用テストフィクスチャ作成
