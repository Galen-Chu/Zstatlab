# SPDX-License-Identifier: MIT
# ZStat Lab 專案說明（v2.0）

# ZStat Lab

生醫統計分析框架：**Python 清理資料 → R 執行統計 → Quarto 輸出單一 HTML 儀表板**。
三段以檔案交接、獨立執行，任一步失敗即停止並回報是哪一步。規格唯一依據：`docs/SA_v0.4.md`（內容版次 v0.7）。

```
python -m zstatlab.pipeline --config config.yml   # 步驟 1：清理與交接檔
Rscript -e 'zstatlab::zs_run("data/clean")'       # 步驟 2：統計分析
quarto render report.qmd                          # 步驟 3：報告（單一 HTML）
# 或一氣呵成：uv run python run.py --config config.yml（結束碼 0–4）
```

## 現況（2026-12-21）

| 階段 | 範圍 | 狀態 |
| --- | --- | --- |
| 1（v0.x） | M1–M10 骨架、規則集與模擬驗證、lung 參考值、run.py、CI | ✅ 關卡 1 通過 |
| 2（v1.0） | Excel／Big5 匯入、健檢表、分布圖、敏感欄位、端對端測試 | ✅ 關卡 2 通過（pbc 只改設定檔＋derive.py） |
| 3（v1.1） | 線性／邏輯迴歸、趨勢、相關分析、時間相依 ROC、第二參考資料集 | ✅ 關卡 3 通過（NFR-06：既有模組零改動） |
| 4（v2.0） | 交叉驗證 AUC＋校準曲線（FR-13）、Shiny 兩版互動模式（FR-14）、長格式配對 Table 1 | ✅ 2026-12-21（多重插補經 2026-12-21 裁決不納入，維持完整個案分析；SA v0.6） |

測試：pytest 65＋R testthat（core 368／km 6／roc 66，依資料集互斥跳過）；GitHub Actions CI 綠。

**全案收案（2026-12-21）**：SA §10 路線圖五階段全數完成、16 項功能需求全數實作；OPEN_QUESTIONS 全數裁決或結案。待決事項僅剩兩項未來需求（大數據 arrow 模式、商業化前法務審閱），非路線圖範圍。Shiny 兩版目視檢查已通過（2026-12-21），無殘餘項目。

## 成品預覽

**[線上 Demo（GitHub Pages）](https://galen-chu.github.io/Zstatlab/)**——NCCTG 肺癌資料集（n=227）完整分析的單檔 HTML 儀表板。字型與資源全部內嵌，離線可開。

![分析報告儀表板（總覽、清理紀錄與各分析模組）](docs/images/report-dashboard.png)

Shiny 互動模式（FR-14）——切換分組與變數即時重算 Table 1／分布圖／KM 曲線：

![Shiny 互動分析：側欄選分組與變數，Table 1 附 p 值、BH q、檢定規則追蹤與 SMD](docs/images/shiny-r.png)

## 套件與授權

| 套件 | 授權 | 內容 |
| --- | --- | --- |
| `R/zstatlab` | MIT | 核心：Table 1（含配對）、相關分析、存活、Cox、線性／邏輯迴歸、趨勢、執行器 `zs_run()` |
| `R/zstatlab.km` | GPL-2.0-or-later | KM 曲線（survminer） |
| `R/zstatlab.roc` | GPL-3.0-or-later | ROC／AUC／DeLong（pROC）、時間相依 ROC（timeROC）、交叉驗證 AUC＋校準 |

授權分界：核心不引用 survminer／pROC；兩擴充套件互不依賴。Python 端以 uv 管理（`pyproject.toml`），R 端以 renv 鎖定（`renv.lock`，168 套件；push 前以空 cache 還原模擬驗證）。

## 分析模組

- **Table 1**（M5）：依規則集（`spec/test_selection_rules.yaml` v0.5，C1→C2V→C2→C3→C4／K1-K2／R1-R2）自動選檢定，附規則追蹤、p 與 BH q、SMD、分布圖
- **相關分析**（FR-16）：Pearson／Spearman 依 R1/R2 選擇，配對完整觀測，下三角矩陣＋散布圖
- **存活**（M6）：KM、風險人數表、log-rank；**Cox**（M7）：HR 森林圖、cox.zph、EPV
- **迴歸**（FR-11）：線性（殘差常態／Breusch-Pagan／VIF 假設檢查＋三張診斷圖）、邏輯（OR、EPV、完全分離偵測）
- **ROC**（M8）：固定時間點 AUC＋DeLong 比較；時間相依 ROC 敏感性分析（cumulative/dynamic、IPCW）；**交叉驗證 AUC＋十分位校準曲線**（FR-13，分層 k 折、袋外預測）
- **配對 Table 1**（長格式重複測量）：`pair_id`＋前後二分組，配對差值走規則集配對分支、二分類別走 McNemar
- **趨勢**（FR-12）：時間序列折線＋置中移動平均（日期中斷處重新起算）

## 參考資料集（`prototype/data/raw/`）

| 設定檔 | 資料集 | 驗證 |
| --- | --- | --- |
| `config.yml` | NCCTG 肺癌（survival::lung，n=227） | 全模組＋參考值 |
| `config-pbc.yml` | 原發性膽汁性膽管炎（pbc，312 人 RCT） | 存活／Cox／時間相依 ROC |
| `config-birthwt.yml` | 新生兒出生體重（MASS::birthwt，去重後 184） | Table 1／相關／迴歸／ROC |
| `config-ldeaths.yml`、`config-ukdriver.yml` | 英國月死亡／駕駛死傷（datasets） | 趨勢（k=3／12） |

參考值見 `spec/reference_values.yaml`，與直接 R 呼叫交叉驗證。

## 快速開始

```bash
uv sync                                   # Python 相依
Rscript -e 'renv::restore()'              # R 相依（鎖定 168 套件）
uv run python run.py --config config.yml  # 產出 output/report.html
uv run pytest -q                          # Python 測試（含端對端步驟 1–2）
Rscript scripts/install_r.R               # 安裝三個本地 R 套件
Rscript scripts/test_r.R                  # R 測試（三套件）
```

資料集參考值測試只驗「目前 `data/clean`」所屬的資料集，其餘略過。要全數驗過，需對 `config-birthwt.yml`、`config-pbc.yml`、`config.yml` 各跑一次 `run.py --to-step 2` 再跑 `scripts/test_r.R`（CI 即如此輪流）。

## 互動模式（FR-14，需先產出 data/clean）

```bash
Rscript -e 'shiny::runApp("apps/shiny_r")'        # Shiny for R
uv run shiny run apps/shiny_py/app.py             # Shiny for Python（Rscript 呼叫 R＋快取）
```

## 文件

- `docs/SA_v0.4.md`：系統規格（§10 路線圖、§11 已決事項）
- `docs/phase1`–`phase4_plan.md`：各階段任務分解、完成標準與驗收紀錄
- `spec/`：機器可讀規格（config schema、規則集、模組介面、參考值）
- `AGENTS.md`：開發 Agent 工作守則；`OPEN_QUESTIONS.md`：規格未定義事項與裁決紀錄

本程式庫源自 2026-12-17 定稿的開發套件（dev kit v0.4，見 git 歷史），正式實作自階段 1 起於本 repo 進行。
