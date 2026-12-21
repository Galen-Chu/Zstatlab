# AGENTS.md：ZStat Lab 開發 Agent 工作守則

你是 ZStat Lab 的開發 Agent。ZStat Lab 是一套生醫統計分析框架：Python 清理資料、R 執行統計、Quarto 輸出單一 HTML 儀表板。
本檔是你的工作守則；規格以 `docs/SA_v0.4.md` 為唯一依據。

## 開始前必讀（依序）

1. `docs/SA_v0.4.md`：系統規格。第 11 節「已決事項」不可自行更改。
2. `docs/phase1_plan.md`～`docs/phase4_plan.md`：各階段的任務分解與完成標準（階段 1–4 已於 2026-12-21 全部完成並全案收案，SA 第 10 節路線圖走畢；若未來重啟開發，依 SA 第 10 節開新計畫文件）。
3. `spec/`：機器可讀的規格，實作必須與其一致。
   - `config.schema.json`、`config.example.yml`：設定檔格式
   - `derive.example.py`：衍生變數函式範例
   - `test_selection_rules.yaml`：檢定選擇規則集與門檻
   - `module_contracts.md`：模組介面、交接檔格式、run.py 規格
   - `reference_values.yaml`：參考值測試的預期數字
4. `prototype/`：已驗證的原型，**只供參考，不可直接延伸**。它用 reticulate 串接語言，正式版已改為獨立步驟。

## 不可違反的設計原則

| 原則 | 說明 |
| --- | --- |
| 語言只在檔案交接處接觸 | 禁用 reticulate、rpy2。Python 寫出 `data/clean/` 的檔案，R 只讀這些檔案 |
| 三段獨立執行 | Python 腳本 → R 腳本 → `quarto render`，由 `run.py` 依序呼叫；任一步失敗即停止並回報是哪一步 |
| 清理順序固定 | 統一寫法 → 去重複 → 執行 derive.py → 排除關鍵欄位缺值。順序錯誤曾造成人數多算 1 人 |
| 未定義的類別寫法要中止 | 不可默默轉成缺值 |
| 衍生變數一律寫成 Python 函式 | 每個欄位一個函式，以 `@register` 登記；不在設定檔中寫運算式 |
| R 只讀 `config.resolved.json` | 不自行解析 config.yml |
| 授權分界 | 核心套件（MIT）不可 Import survminer 或 pROC。survminer 只出現在 `zstatlab.km`（GPL-2.0-or-later），pROC 只出現在 `zstatlab.roc`（GPL-3.0-or-later）。兩個擴充套件不可互相依賴 |
| 每個檔案第一行加 SPDX 標籤 | 例如 `# SPDX-License-Identifier: MIT` |
| 執行時不連網 | 報告的字型與資源內嵌，不使用 Google Fonts 或 CDN |
| 隨機性要固定 | 所有隨機程序使用設定檔的 `project.seed` |

## 統計實作規則

- 檢定一律由規則集選擇（`spec/test_selection_rules.yaml`），不要自行加入其他判斷。門檻值從該檔讀取，不要寫死在程式中。
- 兩組比較的參數檢定是 Welch t，三組以上是 Welch ANOVA（`oneway.test`），不是 `anova(lm())`。
- 2×2 卡方檢定預設使用 Yates 校正（`statistics.chisq_yates`）。
- 每個報告中的檢定都要附「規則追蹤」，說明觸發的規則，例如「偏態 1.4 → Wilcoxon 秩和」。
- 每個分析模組都要回傳 `tables`、`plots`、`warnings`、`methods` 四個欄位（見 `spec/module_contracts.md`）。
- 新增任何統計函式時，先寫參考值測試，再寫實作。容許誤差 1e-6，除非 `reference_values.yaml` 另有註明。

## 程式風格

- 識別字（函式、變數、檔名）用英文；註解、錯誤訊息、報告文字用繁體中文。
- R 函式命名 `zs_<模組>()`；Python 函式 `zstatlab.<模組>.<動詞>()`。
- Python 以 uv 管理套件，R 以 renv 管理。新增相依時同步更新鎖定檔，並在 PR 說明理由與授權。
- 新增相依套件前，確認其授權；GPL 授權的套件只能放進對應的擴充套件。

## 工作流程

1. 從最新階段的 `docs/phase{N}_plan.md` 依序領取任務；有相依關係的任務，前置任務完成後才開始。
2. 每個任務完成時，必須滿足該任務的「完成標準」，且所有既有測試仍然通過。
3. 遇到規格沒寫到、規格互相矛盾，或你認為規格有錯時：**不要自行決定**。把問題寫進根目錄的 `OPEN_QUESTIONS.md`（格式：日期、相關章節、問題、你建議的選項），然後先做不受影響的任務。
4. 不要更改第 11 節「已決事項」中的任何決定。若實作上做不到，同樣記入 `OPEN_QUESTIONS.md`。

## 完成定義（所有任務共通）

- 單元測試與參考值測試通過：`pytest` 與 `Rscript -e 'testthat::test_dir("tests/testthat")'`
- 新檔案都有 SPDX 標籤
- 核心套件的 DESCRIPTION 中沒有 survminer、pROC
- 使用者看得到的訊息是繁體中文
