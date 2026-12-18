# 生醫統計儀表板範例（Python + R + Quarto）

用一份 Quarto 文件串起兩種語言：**Python 負責資料清理，R 負責統計分析**，最後輸出成單一 HTML 儀表板。
範例資料是 R `survival` 套件內建的 NCCTG 晚期肺癌資料（`lung`），並刻意加入了雜亂寫法與重複列，模擬真實資料。

## 資料夾結構

```
report.qmd            ← 主報告（儀表板版面、參數、分析流程）
python/clean.py       ← Python：讀檔、統一寫法、去重、衍生變數、排除缺值，並留下清理紀錄
R/table_one.R         ← R：通用 Table 1 函式（依變數型態自動選檢定 + FDR 校正）
data/raw/             ← 原始資料
data/clean/           ← Python 清理後的中間檔（R 從這裡讀取，可供稽核）
report.html           ← 輸出的儀表板（單一檔案，可直接寄送）
```

## 儀表板內容

| 頁面 | 內容 | 主要方法 |
|---|---|---|
| 總覽 | 人數、事件數、中位存活期、清理紀錄、整體 KM 曲線 | Kaplan-Meier |
| 基線特徵 | 依組別比較的 Table 1 | 常態 → t 檢定／ANOVA；非常態 → Wilcoxon／Kruskal-Wallis；類別 → 卡方／Fisher；BH-FDR 校正 |
| 存活分析 | 分組 KM 曲線、風險人數表、中位存活期 | log-rank 檢定 |
| Cox 迴歸 | 森林圖、HR 表、比例風險假設檢定 | Cox 比例風險模型、Schoenfeld 殘差（cox.zph） |
| ROC | 單一指標 vs 多變數模型預測一年死亡 | pROC、DeLong 檢定 |
| 資料 | 可搜尋、排序的分析資料表 | DT |

## 安裝

1. **Quarto**：<https://quarto.org/docs/get-started/>
2. **R 套件**
   ```r
   install.packages(c("survival", "survminer", "pROC", "ggplot2", "knitr",
                      "kableExtra", "DT", "reticulate", "rmarkdown"))
   ```
3. **Python 套件**：`pip install -r requirements.txt`
4. 讓 R 找到正確的 Python（擇一）：
   - 在專案資料夾建立 `.Renviron`，寫入 `RETICULATE_PYTHON=/你的/python/路徑`
   - 或在 R 中執行 `reticulate::use_python("/你的/python/路徑")`

## 執行

```bash
quarto render report.qmd
```

在 RStudio 或 Positron 中打開 `report.qmd`，按 **Render** 也可以。

## 換成自己的資料

1. 把 CSV 放進 `data/raw/`
2. 修改 `report.qmd` 開頭的 `params`：資料路徑、分組欄位、時間與事件欄位、Cox 共變數、不可缺值的欄位
3. 修改 `python/clean.py` 的 `RECODE`（類別寫法對照）與 `derive()`（衍生變數）
4. 修改 `report.qmd` 中 `labels` 的變數顯示名稱，以及 Table 1 要列出的變數

`RECODE` 遇到沒定義過的寫法時會直接報錯，而不是默默變成缺值。這是刻意的設計，可以避免資料無聲遺失。

## 設計說明

- **Python 與 R 用檔案交接**：比用 reticulate 直接轉換物件穩定（不同版本的 pandas 和 reticulate 之間常有型別轉換問題），也留下可稽核的中間檔。
- **先統一寫法再去重**：同一筆資料若寫成 `F` 與 `Female`，先去重會漏抓。
- **AUC 為樣本內估計**：正式研究應加上交叉驗證或外部驗證。
- **可重現性**：正式專案建議用 `renv`（R）與 `uv` 或 `conda`（Python）鎖定套件版本。
- **病患資料**：真實病歷請先去識別化，不要部署到公開雲端。

## 已驗證

清理後的資料與 R 原始 `lung` 資料（排除 ECOG 缺值）比對一致：n = 227、女性 90 人，log-rank χ² = 10.01，Cox HR 完全相同。
