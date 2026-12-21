# 階段 4（v2.0）開發計畫

依 SA 第 10 節路線圖，階段 4 範圍：交叉驗證 AUC 與校準曲線（FR-13）、Shiny for R 與
Python 兩版互動模式（FR-14）、長格式重複測量資料；多重插補「v2 再評估」（§11 已有
2026-12-14「v1.0 維持完整個案分析」前例，傾向維持不納入，記 OPEN_QUESTIONS）。
SA 未為階段 4 定義關卡（「—」）；驗收＝功能需求實作＋參考值／單元／端對端測試全綠＋
既有測試不回歸＋CI 綠。

範圍判定與實作預設（規格未細述處，比照階段 3 模式先記錄；分析性選擇同步記 OPEN_QUESTIONS.md）：

| # | 主題 | 預設作法 | 依據 |
| --- | --- | --- | --- |
| U1 | 交叉驗證對象 | 僅**多變數模型**做 k 折交叉驗證（單一指標不涉配適、無樂觀偏差，維持樣本內 AUC）；分層抽折（依結果變數平衡事件率） | CV 的目的在校正配適過度的樂觀偏差 |
| U2 | CV 設定 | `roc.cross_validation: {enabled, folds}`（folds 整數 ≥2，預設 5）；種子用 `project.seed`（SA §7 註解「隨機種子：交叉驗證」既有預期） | 規格僅說「交叉驗證」 |
| U3 | CV AUC 統計量 | 彙集袋外（out-of-fold）預測機率後以 pROC 計 AUC＋DeLong 95% CI；另附各折 AUC 表；報告註明「k 折交叉驗證（袋外預測）」 | 袋外彙集為常用做法，且可沿用 DeLong CI |
| U4 | 校準曲線 | 以袋外預測機率畫校準曲線（十分位分組：預測均值 vs 觀察事件率）＋對角線參考；另估校準截距與斜率（OOF logit 重新配適 logistic）與 Brier 分數 | val.prob 慣例 |
| U5 | 長格式範圍 | 管線已天然支援一人多列（清理以列為單位）；階段 4 的分析載體＝**配對 Table 1**：`table_one.pair_id` 指定受試者識別欄，連續變數以配對差值走 C1–C4 配對分支、類別走 McNemar（規則集既有 paired 欄位）；其餘模組（存活／Cox／ROC／趨勢）仍要求一列一人，偵測到 id 重複時警示 | SA 僅一行「列為 v2 項目」；解 OPEN_QUESTIONS 既有 pair_id 項（採選項 A） |
| U6 | Shiny 兩版內容 | 讀 `data/clean` 交接檔，互動切換 Table 1 的分組與變數（＋KM 分組曲線）；R 版直接呼叫 zstatlab／zstatlab.km 函式，Python 版依 §11 已決事項以 Rscript 呼叫同一套 R 函式並快取結果 | FR-14「切換分組與變數後重新分析」 |
| U7 | Shiny 相依 | R `shiny`（MIT）入 renv；Python `shiny`（MIT）入 uv；僅供互動模式，不進三個分析套件的 Imports | 授權分界不變 |
| U8 | Shiny 測試 | R 版以 `shiny::testServer()` 無瀏覽器測 server 邏輯＋app 物件建構；Python 版測 app 建構與 Rscript 橋接函式（結果 JSON 化）；視覺外觀列入人工驗收清單 | CI 無瀏覽器 |
| U9 | 多重插補 | 不納入（§11 前例＋mice 為 GPL 需另立擴充），記 OPEN_QUESTIONS 供裁決；**2026-12-21 裁決 A：維持完整個案分析，寫入 SA v0.6** | 「v2 再評估」 |

## 任務清單

| 任務 | 內容 | 完成標準 | 相依 |
| --- | --- | --- | --- |
| P4-01 ✅ | 規格同步：config.schema 新增 `roc.cross_validation`、`table_one.pair_id`；config.example.yml、SA §7 範例同步；多重插補記 OPEN_QUESTIONS（U9） | schema 驗證通過（validator＋pytest config 測試）；example 設定可跑 | — |
| P4-02 ✅ | 交叉驗證 AUC（FR-13 前半）：`zs_roc()` 讀 cross_validation 區塊，分層 k 折、種子固定，袋外 AUC＋DeLong CI、各折表；auc 表加「估計方式」欄（樣本內／交叉驗證） | 種子相同→折分配相同（可重現測試）；袋外 AUC 與手動 k 折直算一致；lung 參考值；未啟用時輸出與現況完全相同 | P4-01 |
| P4-03 ✅ | 校準曲線（FR-13 後半）：袋外預測之十分位校準曲線圖＋校準截距／斜率／Brier 表 | 合成資料校準斜率≈1、截距≈0；已知資料 Brier 與手算一致；lung 參考值 | P4-02 |
| P4-04 ✅ | 長格式＋配對 Table 1（U5）：`pair_id` 設定；配對差值走規則集 C1–C4 paired 分支（Wilcoxon 符號秩／配對 t）；類別 McNemar（K 規則 paired）；缺配對者排除並警示；存活／Cox 偵測 id 重複→警示 | 配對合成資料與直接 wilcox.test(paired=TRUE)/mcnemar.test 一致；規則追蹤呈現配對差值性質；lung（非配對）行為不變；e2e 不回歸 | P4-01 |
| P4-05 ✅ | Shiny for R（FR-14）：`apps/shiny_r/app.R`——讀 data/clean，切換分組／變數即時重算 Table 1（含檢定與分布圖）＋KM 分組選擇；renv 加入 shiny | testServer 驗證切換分組後表格重算；app 物件建構無錯；README 操作說明 | P4-04 |
| P4-06 ✅ | Shiny for Python（FR-14）：`apps/shiny_py/app.py`——以 Rscript 呼叫同一套 R 函式（結果 JSON 暫存快取），UI 功能對齊 R 版；uv 加入 shiny | 橋接函式單元測試（呼叫→JSON→解析）；快取命中不重複執行；兩版同一輸入輸出一致（抽樣對照） | P4-05 |
| P4-07 ✅ | 收案：e2e 擴充（交叉驗證＋配對情境）、五資料集回歸跑通、README／module_contracts 更新、版號 0.3.0、push＋CI 綠；Shiny 視覺檢查列人工驗收清單 | pytest＋三套件 test_dir 全綠；五份 config 全跑通；文件齊；CI 綠 | 全部 |

## 建議順序

P4-01 → P4-02 → P4-03 → P4-04 → P4-05 → P4-06 → P4-07。
每任務完成跑 pytest＋三套件 test_dir＋必要時全管線，通過後 commit。

## 已知風險

- **renv/uv 新相依**：R shiny 及其相依樹入鎖定檔（記取 null 汙染教訓：record 後清 null＋重建 Requirements＋空 cache 重演）；CI 安裝時間增加。
- **NFR-06 無關但回歸風險**：階段 4 無關卡，但 zs_roc／zs_table_one 屬既有模組擴充（規格明列 P2 功能），所有既有測試必須原地通過；diff 逐檔記錄於收案報告。
- **testServer 環境**：R ≥4.6 的 testServer 可無瀏覽器執行；若不可用，退而測 server 函式（input/output list 注入）。
- **Python↔R 橋接編碼**：Rscript 輸出 JSON 需 UTF-8（run.py 已有 PYTHONUTF8=1 前例；R 端 jsonlite ensure_ascii=false＋escape 確認）。
- **配對 Table 1 的摘要呈現**：配對差值的中位數 [IQR]／平均±SD 以「差值」欄位呈現（規則 summary 隨檢定別），方法說明註明（2026-12-21 裁決 A 維持）。

## 階段 4 驗收紀錄（2026-12-21）

- FR-13：交叉驗證 AUC（分層 k 折、袋外、DeLong CI）＋校準曲線（十分位、截距／斜率、Brier）——roc 66 測試過，lung 參考值（袋外 0.5867 [0.5001, 0.6733]、斜率 0.3579）。
- FR-14：Shiny for R（testServer 無瀏覽器驗證）＋ Shiny for Python（Rscript 橋接＋快取，兩版一致抽樣）；**視覺檢查通過（2026-12-21 使用者目視確認兩版 OK）**。
- 長格式：配對 Table 1（pair_id）＋長格式 e2e（60 人×前後測步驟 1–2）；`model: []` 既有 bug 順修。
- 多重插補：2026-12-21 裁決 A——v2.0 維持完整個案分析，不納入（寫入 SA v0.6 §6／§10）。
- 裁決補記（2026-12-21）：配對 Table 1 摘要呈現裁決 A——各時點原始摘要＋前後差值列（後−前），差值摘要隨檢定別（寫入 SA v0.6 §5）。
- 相依維護：CRAN 三日換版致 xfun／RcppArmadillo 等 7 套件舊 binary 下架——全部升現行版並記錄「push 前空 cache 還原模擬」為標準流程；renv 168 套件、uv 加 shiny。
- 版號：zstatlab 0.3.0、zstatlab.roc 0.3.0。
- 人工驗收（2026-12-21）：Shiny 兩版目視檢查通過（使用者確認）——全案收案，無殘餘項目。
