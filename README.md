# ZStat Lab 開發套件（dev kit）v0.4

本套件提供給開發 Agent（以及人類開發者）使用，內容依據 2026-12-17 定稿的《ZStat Lab 系統分析（SA）規劃設計文件 v0.4》。

## 內容

| 路徑 | 用途 |
| --- | --- |
| `AGENTS.md` | 開發 Agent 的工作守則：設計原則、統計實作規則、工作流程、完成定義 |
| `CLAUDE.md` | 指向 AGENTS.md（供 Claude Code 自動載入） |
| `docs/SA_v0.4.md` | 系統規格全文（架構圖與路線圖已轉為 Mermaid 與表格） |
| `docs/phase1_plan.md` | 階段 1 的 15 項任務、相依關係與完成標準 |
| `spec/config.schema.json` | 設定檔 JSON Schema（含預設值） |
| `spec/config.example.yml` | 設定檔範例（lung 資料） |
| `spec/derive.example.py` | 衍生變數函式範例 |
| `spec/test_selection_rules.yaml` | 檢定選擇規則集與門檻（機器可讀） |
| `spec/module_contracts.md` | 模組介面、交接檔格式、run.py 規格 |
| `spec/reference_values.yaml` | 參考值測試的預期數字（R 實測） |
| `prototype/` | 已驗證的原型程式與範例資料，只供參考 |
| `tools/validate_kit.py` | 驗證本套件規格彼此一致，並以參考實作重現清理結果 |

## 使用方式

1. 把本套件放進新的程式庫 `zstat-lab/` 的根目錄（`docs/`、`spec/` 保留在原位）。
2. 執行 `python tools/validate_kit.py`，確認規格一致（需要 pandas、numpy、pyyaml、jsonschema）。
3. 交給開發 Agent：「請閱讀 AGENTS.md，從 docs/phase1_plan.md 的 P1-01 開始。」
4. 定期檢查根目錄的 `OPEN_QUESTIONS.md`：Agent 遇到規格未定義或矛盾時會記在這裡，由你決定後更新 SA 文件與本套件。

## 本套件補充、SA 文件未明列的規格

以下細節是為了讓規格可以直接實作而補上的，請確認後回寫 SA 文件：

- 設定檔新增欄位：`data.sheet`、`statistics.alpha`、`modules.table_one.paired`、`modules.cox.time／event／strata`，以及階段 3 的 `regression`、`correlation`、`trend` 模組設定格式
- run.py 的指令參數與結束碼 0–4
- R 結果以 `output/results/<模組>.rds` 交給報告範本，使步驟 2 與步驟 3 也以檔案交接
- 精確 McNemar 檢定以基礎 R 的 `binom.test()` 實作，不另加套件
- 規則集模擬驗證的情境設計（分布、樣本數、變異數比、模擬次數）

## 版本

| 套件版本 | 對應 SA | 日期 |
| --- | --- | --- |
| v0.4 | v0.4 | 2026-12-17 |
