# 階段 1 開發計畫：核心框架

目標：把原型重構為「設定驅動、三段獨立執行」的框架。
關卡 1：重構後，`spec/reference_values.yaml` 中 `lung` 的所有參考值測試全數通過。

範圍：M1、M4、derive 介面、交接檔、run.py、檢定規則集、M5（Table 1）、M6、M7（僅 Cox）、M8（固定時間點 ROC）、M10。
不在範圍內：M2 的 Excel 與 Big5（階段 2）、M3 的完整健檢（階段 2，本階段只需產生 schema.json）、M9、線性與邏輯迴歸、相關分析、時間相依 ROC（階段 3）、Shiny（v2）。

## 任務清單

| 編號 | 任務 | 前置 | 完成標準 |
| --- | --- | --- | --- |
| P1-01 | 專案骨架 | — | 目錄結構同 SA 第 7 節；`pyproject.toml`（uv）、三個 R 套件骨架（zstatlab、zstatlab.km、zstatlab.roc），DESCRIPTION 的 License 分別為 MIT、GPL (>= 2)、GPL (>= 3)；`LICENSE`、`LICENSES/`；renv 初始化；CI 可跑 pytest 與 testthat |
| P1-02 | M1 設定載入 | P1-01 | 以 `spec/config.schema.json` 驗證並套用預設值；錯誤訊息列出欄位路徑與原因（繁中）；寫出 `config.resolved.json`；測試涵蓋：缺必填、型別錯、未知欄位、預設值套用 |
| P1-03 | derive 登記與檢查 | P1-01 | `zstatlab.derive.register` 與 `spec/module_contracts.md` 2.2 的 5 項檢查；每項檢查都有會失敗的測試案例；`spec/derive.example.py` 可直接使用 |
| P1-04 | M4 資料清理與交接檔 | P1-02、P1-03 | 清理順序固定；未定義寫法時中止；清理紀錄每個衍生欄位各一列；寫出 4 個交接檔（CSV 與 Parquet 兩種格式）；schema.json 依 SA 第 6 節判定型態；以 lung 驗證清理紀錄 230 → 230 → 228 → 228 → 227 |
| P1-05 | R 端讀取交接檔 | P1-04 | `zs_read_handoff(dir)` 回傳 data、config、schema；依 schema 建立 factor 與 levels 順序；Parquet 用 nanoparquet（預設）或 arrow；CSV 與 Parquet 讀出的資料相同（測試） |
| P1-06 | 檢定選擇規則引擎 | P1-05 | 從 `spec/test_selection_rules.yaml` 讀門檻；計算 6 項資料性質；依序套用 C1–C4、K1–K2、R1–R2；回傳檢定名稱與規則追蹤文字；`tests` 覆寫生效；每條規則至少一個觸發測試 |
| P1-07 | 規則集模擬驗證 | P1-06 | 依 `test_selection_rules.yaml` 的 `acceptance` 跑模擬（建議以 C 或向量化 R 實作）；輸出各情境的誤判率與檢定力表；未達標時提出門檻調整建議，記入 `OPEN_QUESTIONS.md`，**不自行修改門檻** |
| P1-08 | M5 Table 1 | P1-06 | `zs_table_one(data, spec)` 回傳統一結構；p、BH q、SMD 欄位依 show_p、show_smd；檢定與規則兩欄；Welch ANOVA 取代 anova(lm())；以 lung 驗證人數與檢定選擇 |
| P1-09 | M6 存活分析 | P1-05 | 核心 `zs_survival()`：KM 估計、中位存活期與 95% CI、log-rank；`zstatlab.km::zs_km_plot()` 以 survminer 畫 KM 圖與風險人數表；未安裝 km 擴充時以警示停用圖；參考值：中位數 310／426／270 日、χ² = 10.008174 |
| P1-10 | M7 Cox | P1-05 | `zs_cox()` 於 regression.R；森林圖、HR 表、Concordance、cox.zph、每個共變數事件數 ≥ 10 檢查；參考值見 `reference_values.yaml` 的 cox 區塊 |
| P1-11 | M8 ROC（固定時間點） | P1-05 | `zstatlab.roc::zs_roc()`；單一指標與模型 AUC、DeLong；圖下標註「樣本內估計」與設限處理；`time_dependent.enabled = true` 時回傳警示「時間相依 ROC 將於階段 3 實作」；參考值 AUC 0.602069、0.670394，DeLong p 0.108533 |
| P1-12 | zs_run 與結果存檔 | P1-08～P1-11 | 依 config 啟用模組，存 `output/results/<模組>.rds` 與 `index.json`；擴充套件未安裝時略過並警示 |
| P1-13 | M10 報告範本 | P1-12 | `report.qmd` 只讀 `output/results/`，依 index.json 產生頁面；不含任何 Python 區塊；字型與資源內嵌、不連網；頁尾印出版本、資料雜湊前 8 碼、產出時間 |
| P1-14 | run.py | P1-04、P1-12、P1-13 | 依 `spec/module_contracts.md` 第 1 節：三步驟子程序、`--from-step`／`--to-step`、結束碼 0–4、繁中錯誤訊息、寫出 run_info.json |
| P1-15 | 關卡 1 驗收 | 全部 | `python run.py --config spec/config.example.yml` 一次跑完產出 report.html；所有 lung 參考值測試通過；與原型報告的數字逐項一致 |

## 建議順序

P1-01 → P1-02、P1-03（可並行）→ P1-04 → P1-05 → P1-06 → P1-07 與 P1-08～P1-11（可並行）→ P1-12 → P1-13 → P1-14 → P1-15

## 已知需要注意的地方

- 原型的 Table 1 用 `anova(lm())` 做三組比較，正式版改為 Welch ANOVA；人數與檢定選擇可能因此和原型略有不同，以規格為準。
- Cox 模型因 ph.karno 缺 1 筆，n = 226（不是 227）。
- ROC 排除一年前即設限者後 n = 184。原型報告早期版本顯示 185，那是修正清理順序之前的數字。
- 原型使用 Google Fonts（cosmo 主題），正式版必須改為內嵌字型。
