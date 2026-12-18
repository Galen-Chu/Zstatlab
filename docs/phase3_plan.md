# 階段 3（v1.1）開發計畫

依 SA 第 10 節路線圖，階段 3 範圍：M7 線性與邏輯迴歸＋診斷圖（FR-11）、M9 趨勢（FR-12）、
相關分析（FR-16）、時間相依 ROC 敏感性分析（SA §11 已決：v1.0 固定時間點為主、時間相依為敏感性分析；
套件選定列於待決清單「階段 3」項）、各模組第二個參考資料集與實測。
通過關卡：**新增模組時未修改既有模組（NFR-06）**。

範圍判定：

- 三個新模組（correlation、regression、trend）的 schema 已於階段 1 定義完成（`spec/config.schema.json`），
  Python 端（M1–M4）不需任何修改——本階段以 R 端與報告為主。
- 時間相依 ROC 是對既有 `zs_roc()` 依 SA v0.4 已決事項的「規劃內擴充」（取代現有的
  「時間相依 ROC 將於階段 3 實作」警示），不屬 NFR-06 禁止的「因新增模組而修改既有模組」；
  此判定記錄於本計畫，關卡 3 檢核時逐項列出。

## 實作預設（規格未細述處，先記錄再實作；分析性選擇同步記入 OPEN_QUESTIONS.md）

| # | 主題 | 預設作法 | 依據 |
| --- | --- | --- | --- |
| T1 | 移動平均對齊 | **置中**移動平均（月資料的年趨勢標準作法）；視窗 k 由設定檔 `moving_average`（≥2，預設 3），k 為偶數時左多取一格；日期中斷處不跨越計算 | SA 僅寫「移動平均」；選項與建議記 OPEN_QUESTIONS |
| T2 | 相關係數 CI | Pearson 附 95% CI（Fisher z，`cor.test` 內建）；Spearman 的 CI 無封閉解，欄位留空並在方法說明註明 | `cor.test` 行為 |
| T3 | 缺值處理（相關） | 配對完整觀測（pairwise complete），每對的 n 寫進表 | 常規 |
| T4 | 殘差常態／同質檢定 | Shapiro-Wilk（α 由規則集 `shapiro_alpha`）＋ Breusch-Pagan 手算（殘差平方迴歸之 n·R²，χ² 自由度＝共變數數；不引入 lmtest） | 核心 MIT 不可加 GPL 相依；SA「殘差常態、變異數同質」 |
| T5 | VIF | 以共變數間輔助線性迴歸 R² 手算 1/(1−R²)；門檻 5（SA 文字） | 不引入 car（GPL） |
| T6 | 邏輯迴歸完全分離 | 啟發式：任一 \|係數\| ≥ 10 且 SE ≥ 5，或擬合機率全 > 0.99／全 < 0.01 → 警示「可能完全分離」；方法說明註明為啟發式 | SA 僅要求「完全分離→警示」 |
| T7 | EPV | 事件數／係數數 < 10 → 警示（比照 zs_cox 現行作法） | SA 文字 |
| T8 | 診斷圖 | 線性：殘差vs擬合、常態Q-Q、Scale-Location 三圖；邏輯：Deviance殘差vs擬合機率、Deviance殘差Q-Q 兩圖 | `plot.lm` 慣例 |
| T9 | 時間相依 ROC 套件 | `timeROC`（GPL-3）→ 僅進 `zstatlab.roc`；IPCW 加權處理設限者 | SA 待決清單「依其授權決定放在核心或 GPL 擴充」 |

## 任務清單

| 任務 | 內容 | 完成標準 | 相依 |
| --- | --- | --- | --- |
| P3-01 ✅ | 相關分析 `zs_correlation()`（新檔 R/zstatlab/R/correlation.R）：`vars` 兩兩配對，`zs_select_correlation` 選 Pearson/Spearman（R1/R2，門檻由規則集讀取），`cor.test` 計 r/rho、95% CI（T2）、p、BH q；長表（含「檢定」「規則」兩欄與每對 n）＋下三角係數矩陣表＋散布圖（ggplot2）；run.R 註冊＋report.qmd 頁面 | 合成常態資料→Pearson、對數常態→Spearman、規則追蹤、BH q、配對刪除 n 之測試；lung 五個連續變數實測參考值入 `reference_values.yaml`；既有測試全綠 | — |
| P3-02 ✅ | 線性迴歸 `zs_linear()`（regression.R 新增函式，不動 zs_cox）：係數表（B、SE、95% CI、p）、模型摘要（n、R²、adj R²）、T4/T5 假設檢查與警示、T8 診斷圖三張；run.R 註冊 regression（type=linear）＋報告頁 | 合成資料與 `lm()` 直算交叉（係數、CI、R²）；共線合成資料 VIF 手算與定義式一致且觸發警示；異質變異數合成資料觸發 BP 警示；lung（ph.karno ~ age + sex + ecog_grp）參考值 | — |
| P3-03 ✅ | 邏輯迴歸 `zs_logistic()`：glm(binomial)，係數表（B、SE、OR、OR 95% CI、p）、EPV（T7）、完全分離警示（T6）、T8 診斷圖兩張；run.R 分支 type=logistic＋報告頁 | 與 `glm()` 直算交叉（OR、CI、p）；完美分離合成資料觸發警示；EPV 不足情境警示；lung（death_1y ~ age + sex + ph.karno）參考值 | P3-02 |
| P3-04 ✅ | 趨勢 `zs_trend()`（新檔 R/zstatlab/R/trend.R）：日期解析與排序、時間序列折線＋置中移動平均（T1，k 由設定檔）、`group` 可選分組、序列表（date、value、MA）；run.R 註冊＋報告頁 | 合成月資料 MA 值與手算一致（奇數與偶數 k、頭尾 NA、日期中斷不跨越）；分組合成資料各組獨立；缺日期欄錯誤訊息繁中；ldeaths 參考值（首年末端 MA） | — |
| P3-05 ✅ | 時間相依 ROC：`zstatlab.roc` 新增 timeROC 相依（T9），`zs_roc()` 讀 `time_dependent` 區塊（enabled/time/event/at），輸出 tdAUC 表（時間點、AUC、SE、95% CI）與 AUC 隨時間圖；移除「階段 3 實作」警示 | renv 鎖定檔更新；與 `timeROC::timeROC()` 直算交叉（lung at 365，容差另註）；未啟用時行為與現況完全相同；核心 DESCRIPTION 無 timeROC | — |
| P3-06 ✅ | 第二參考資料集實測：birthwt（MASS→CSV 夾具，M5 分布與相關、M7 線性＋邏輯、M8 ROC）；ldeaths、UKDriverDeaths（datasets→CSV 夾具，M9）；pbc 跑時間相依 ROC；各配 config-*.yml（＋必要 derive）與 `reference_values.yaml` 數字 | 每份只改設定檔＋derive.py 產出報告（關卡 2 準則延伸）；數字與直接 R 呼叫一致；資料來源與授權註記（MASS、datasets 僅測試引用，CSV 為資料事實） | P3-01~05 |
| P3-07 ✅ | 關卡 3：NFR-06 檢核＋收尾 | `git diff` 證明 tableone.R、survival.R、rules.R、km.R、roc.R（除 T9 規劃內擴充）與 Python 端全部未改；全資料集端對端跑通（run.py 三步驟）；pytest＋三套件 test_dir 全綠；版號更新；push＋CI 綠 | P3-01~06 |

## 建議順序

P3-01（最輕、規則已就緒）→ P3-02 → P3-03 → P3-04 → P3-05 → P3-06 → P3-07。
每個任務完成即跑 `pytest`＋三套件 `test_dir`＋必要時全管線，通過後 commit。

## 已知風險

- **NFR-06 違約風險**：run.R 註冊與 report.qmd 加頁屬 M10 组裝的既有擴充點，不視為修改分析模組；
  檢核時以 git diff 逐檔列出佐證。report.qmd 共用 helper 若需新函式，只加不改舊。
- **timeROC 進 renv**：鎖定檔需重 snapshot（先前 implicit 掃到 prototype/ 的教訓：以 `.renvignore` 排除後局部 record）。
- **MASS 於 CI**：windows-latest 預裝 R 含 recommended 套件，且 CI 的 `.libPaths` 附加 renv 函式庫，
  MASS 應可見；若不可見再將其列入 renv。
- **birthwt 整數編碼類別**：race 1/2/3 會走 normalize_integral_floats→schema levels 路徑（肺 pbc 已驗證），
  預設無新風險；邏輯迴歽係數名（race_2、race_3）需與參考值命名對照（沿用 sex_male 慣例）。
- **時間相依 ROC 參考值**：timeROC 版本差異可能改變末位數，容差比炤 DeLong 先例（必要時 1e-2 並註明版本）。

## 關卡 3 驗收紀錄（2026-12-18，9f30aaf → HEAD）

**NFR-06 檢核（git diff 9f30aaf..HEAD）**：

- 未修改（diff 為 0 行）：`tableone.R`、`survival.R`、`rules.R`、`handoff.R`、`R/zstatlab.km/` 全部、`python/zstatlab/` 全部。
- `regression.R`：無任何刪除行——`zs_cox()` 原文未動，僅新增 `zs_linear()`／`zs_logistic()` 與內部輔助函式。
- `R/zstatlab.roc/R/roc.R`：唯一修改的既有模組——時間相依 ROC 為 SA §11 已決事項規劃內的擴充
  （舊碼警示與 schema `time_dependent` 區塊俱在），判定不違反 NFR-06，已記 OPEN_QUESTIONS。
- `run.R`／`report.qmd`／`NAMESPACE`：M10 組裝的既有擴充點（模組註冊、頁面、匯出）。

**端對端**：五份設定檔（lung、pbc、birthwt、ldeaths、ukdriver）三步驟全跑通、report.html 產出；
e2e（pytest）以合成髒資料覆蓋五模組（table_one、correlation、survival、regression、trend）步驟 1–2。

**測試**（lung 狀態）：core 338 pass／7 skip、km 6 pass、roc 34 pass、pytest 60 pass；
birthwt／pbc／ukdriver 狀態另以資料集互斥守衛驗證（240–250 pass）。

**版本**：zstatlab 0.2.0、zstatlab.roc 0.2.0（renv 鎖定檔 124→160 套件，timeROC 相依閉包）。
