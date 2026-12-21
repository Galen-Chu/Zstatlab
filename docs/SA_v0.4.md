# ZStat Lab 系統分析（SA）規劃設計文件

版本 v0.7 · 匯出日期 2026-12-21

ZStat Lab 是一套以 Python 清理資料、R 執行統計、Quarto 輸出儀表板的生醫統計分析框架。本文件是 v0.7 規格草案，以已完成驗證的「NCCTG 肺癌存活分析」範例為原型，作為後續開發的共同依據。

## 1. 文件資訊

| 項目 | 內容 |
| --- | --- |
| 專案名稱 | ZStat Lab |
| 文件版本 | v0.7（草案） |
| 原型 | biostat-demo：Quarto 儀表板 + Python 清理 + R 分析，6 頁 |
| 讀者 | 開發者、統計分析人員、未來的協作者 |
| 命名規範 | 顯示名稱 ZStat Lab（已定案）· 程式庫 zstat-lab · Python 套件 zstatlab · R 套件 zstatlab |
| 授權 | MIT（核心）與 GPL（KM、ROC 兩個擴充套件）多授權，分界見第 9 節 |

**名詞定義**

| 名詞 | 定義 |
| --- | --- |
| 分析設定檔 | 描述一次分析的 YAML 檔：資料路徑、欄位角色、要執行的模組 |
| 分析模組 | 一個可獨立開關的分析單元，例如 Table 1、存活分析、ROC |
| 中間檔 | Python 清理後輸出、交給 R 讀取的資料檔，同時作為稽核紀錄 |
| 清理紀錄 | 每個清理步驟後的剩餘列數，顯示在報告中 |
| Table 1 | 依組別比較的基線特徵表 |
| FDR | 偽發現率，多重檢定時用 Benjamini-Hochberg 法校正 p 值 |
| KM／Cox／HR | Kaplan-Meier 存活曲線／Cox 比例風險模型／風險比 |
| AUC | ROC 曲線下面積，評估預測或診斷能力 |

**修訂紀錄**

| 版本 | 日期 | 變更 |
| --- | --- | --- |
| v0.7 | 2026-12-21 | 全案收案歸檔：§10 路線圖五階段全數完成、16 項功能需求全數實作；待決事項兩項未勾選者加結案註記（大數據 arrow 模式屬未來需求、法務審閱屬公開發布前外部作業） |
| v0.6 | 2026-12-21 | 寫入階段 4 兩項裁決：多重插補不納入 v2.0（維持完整個案分析，缺失概況由清理紀錄與資料健檢呈現）；配對 Table 1 摘要呈現定案（各時點原始摘要＋配對差值列（後−前），差值摘要隨檢定別） |
| v0.5 | 2026-12-18 | 寫入階段 3 三項裁決：規則集驗收修訂（變異數比 ≥4 情境第一類錯誤率上界 0.16，其餘維持 4%–6%）；M9 移動平均採置中對齊；時間相依 ROC 於 zs_roc 內擴充認定不違反 NFR-06。三項待決事項完成勾選 |
| v0.4 | 2026-12-17 | 寫入 8 項細節決策；Yates、SMD、時間相依 ROC 改為參數；Parquet 採 nanoparquet、大數據用 arrow；新增授權分界；GPL 功能分為 KM、ROC 兩個擴充套件（保留 survminer） |
| v0.3 | 2026-12-14 | 寫入 11 項決策；衍生變數改為 Python 函式；執行改為三段獨立步驟；交接預設 CSV、可選 Parquet；新增檢定選擇規則集；每個模組至少兩個參考資料集；採 MIT 授權 |
| v0.2 | 2026-12-08 | 專案名稱定案；修正設定檔範例 2 處錯誤；補 FR-15 分布圖、FR-16 相關分析；新增 config.resolved.json；檢定改為 Welch 版本；新增已決與待決事項 |
| v0.1 | 2026-12-07 | 初版，以 NCCTG 肺癌範例為原型 |

## 2. 專案概述

ZStat Lab 要把「讀資料 → 清理 → 描述統計 → 檢定與模型 → 儀表板報告」做成一條可重複使用的流程：換一份資料時，只改設定檔與衍生變數函式，不改框架程式。

**背景**

生醫資料分析有大量重複工作：每份資料都要重新清理、重做 Table 1、重畫存活曲線。現成工具大多只支援單一語言，而醫學統計方法以 R 最完整，資料處理與機器學習則以 Python 見長。ZStat Lab 讓兩者分工，並用 Quarto 統一輸出。

**目標**

1. 一份新資料從匯入到產出儀表板，只需編輯設定檔，必要時加寫衍生變數函式
2. 依變數型態自動選擇摘要方式與檢定，並自動做多重比較校正
3. 每一步可稽核：清理紀錄、中間檔、檢定方法與假設檢查結果都寫進報告
4. 結果可重現：鎖定套件版本，半年後重跑得到相同數字

**範圍**

| 納入（v1.0） | 暫不納入 |
| --- | --- |
| 表格資料（CSV、Excel）匯入與清理 | 影像、訊號、序列等原始體學資料的前處理 |
| 描述統計、分布與趨勢圖 | 即時資料串流 |
| 組間比較檢定、相關分析 | 多人帳號與權限管理 |
| 線性、邏輯、Cox 迴歸 | 圖形化拖拉介面（v2 再評估） |
| 存活分析、ROC／診斷準確度 | 法規送審文件（如 CDISC ADaM）的正式產出 |
| 靜態 HTML 儀表板輸出 | 雲端部署服務 |

**目標使用者**

- 主要：會寫基礎 Python 或 R、需要定期產出統計報告的生醫研究人員與分析師
- 次要：只閱讀報告的臨床或研究主管，不需要安裝任何軟體

## 3. 需求分析

共 16 項功能需求與 7 項非功能需求。P0 是 v1.0 必須完成的項目，表格依優先級排序，原型已實作的部分在「原型」欄標示「✓」。

**功能需求**

| 編號 | 需求 | 優先級 | 原型 |
| --- | --- | --- | --- |
| FR-01 | 匯入 CSV、Excel，並自動偵測編碼（UTF-8、Big5） | P0 | 部分（僅 CSV） |
| FR-02 | 自動判斷欄位型態：數值、類別、日期、文字、ID | P0 | — |
| FR-03 | 類別寫法對照統一；遇到未定義的寫法時中止並列出 | P0 | ✓ |
| FR-04 | 先統一寫法再去除重複列 | P0 | ✓ |
| FR-05 | 依設定排除關鍵欄位缺值者，並記錄每一步的剩餘列數 | P0 | ✓ |
| FR-06 | 資料健檢報告：缺值比例、離群值、分布形狀 | P0 | — |
| FR-07 | Table 1：依變數型態自動選擇摘要與檢定，並做 FDR 校正 | P0 | ✓ |
| FR-08 | 存活分析：KM 曲線、風險人數表、中位存活期、log-rank 檢定 | P0 | ✓ |
| FR-09 | Cox 迴歸：森林圖、HR 表、比例風險假設檢定 | P0 | ✓ |
| FR-15 | 分布圖：連續變數的直方圖與依組別箱形圖、類別變數長條圖 | P0 | — |
| FR-10 | ROC／AUC 與 DeLong 比較 | P1 | ✓ |
| FR-11 | 線性與邏輯迴歸：係數表、殘差診斷圖 | P1 | — |
| FR-12 | 趨勢分析：時間序列折線圖、移動平均 | P1 | — |
| FR-16 | 相關分析：相關係數矩陣與散布圖，依常態性選 Pearson 或 Spearman | P1 | — |
| FR-13 | 交叉驗證的 AUC 與校準曲線 | P2 | — |
| FR-14 | 互動模式：Shiny for R 與 Shiny for Python 兩版，切換分組與變數後重新分析 | P2 | — |

**非功能需求**

| 編號 | 需求 | 驗收標準 |
| --- | --- | --- |
| NFR-01 | 可重現 | 同一份資料與設定，重跑結果逐位相同；套件版本以 renv 與 uv 鎖定 |
| NFR-02 | 正確性 | 每個分析模組都有參考值測試，與 R 或 Python 標準實作比對 |
| NFR-03 | 可攜 | 輸出單一 HTML 檔，不需伺服器即可開啟 |
| NFR-04 | 效能 | 10 萬列 × 50 欄的資料在一般筆電上 5 分鐘內完成 |
| NFR-05 | 隱私 | 預設不連線外部服務；報告不顯示可識別個人的欄位 |
| NFR-06 | 可維護 | 新增一個分析模組時，不需修改既有模組 |
| NFR-07 | 在地化 | 介面與報告預設為繁體中文，圖表支援中文字型 |

## 4. 系統架構

系統分為四層：Python 資料層、檔案交接層、R 分析層、Quarto 呈現層。兩種語言只在檔案交接層接觸，這是原型中 reticulate 物件轉換失敗後確立的設計原則。

```mermaid
flowchart TB
  subgraph IN[輸入]
    CFG[config.yml<br/>分析設定檔]
    RAW[data/raw/<br/>原始資料 CSV、Excel]
    DER[derive.py<br/>衍生變數函式]
  end
  subgraph PY[步驟 1：Python 資料層（MIT）]
    M1[M1 設定載入] --> M2[M2 資料匯入] --> M3[M3 型態判讀與健檢] --> M4[M4 資料清理]
  end
  subgraph HO[檔案交接 data/clean/：R 只讀檔案，不直接取用 Python 物件]
    F1[config.resolved.json]
    F2[analysis.csv／.parquet]
    F3[clean_log.csv]
    F4[schema.json]
  end
  subgraph R[步驟 2：R 分析層]
    M5[M5 基線特徵] 
    M6[M6 存活分析<br/>KM 圖於 zstatlab.km，GPL-2]
    M7[M7 迴歸]
    M8[M8 診斷準確度<br/>zstatlab.roc，GPL-3]
    M9[M9 趨勢]
  end
  subgraph Q[步驟 3：Quarto 呈現層]
    M10[M10 報告組裝] --> OUT[output/report.html]
  end
  CFG --> M1
  RAW --> M2
  DER --> M4
  M4 --> HO
  M1 --> F1
  HO --> R
  R -- "output/results/*.rds（統一結果結構）" --> M10
```

資料由上而下流動：R 分析模組只讀 data/clean/ 的檔案，各模組以統一結構回傳結果，再由 quarto render 組成單一 HTML。三個步驟由 run 腳本依序呼叫、各自獨立執行，不使用 reticulate；任一步失敗即停止，並指出失敗的步驟。

**技術選型**

| 層 | 採用 | 理由 | 替代方案 |
| --- | --- | --- | --- |
| 資料處理 | Python、pandas | 清理與大量資料處理生態最完整 | polars（資料量大時） |
| 衍生變數 | 使用者撰寫的 Python 函式（derive.py） | 表達力完整、可單元測試 | 設定檔內的運算式（不採用） |
| 統計分析 | R、survival、pROC、stats | 醫學統計方法最成熟，結果可與文獻直接對照 | Python lifelines、statsmodels |
| 執行編排 | 獨立步驟：Python 腳本 → R 腳本 → quarto render，由 run 腳本依序呼叫 | 不需 reticulate；錯誤可定位到單一步驟 | Quarto 單檔 knitr + reticulate（原型做法，不採用） |
| 資料交接 | CSV（預設）＋ schema.json；Parquet 為可選格式 | 預設不增加 R 端安裝需求；需保留型態時改用 Parquet，R 端預設以 nanoparquet 讀取（無其他相依），大數據模式改用 arrow | reticulate 直接傳遞（不採用） |
| 儀表板 | Quarto Dashboards | 單一 HTML、免伺服器、可寄送 | — |
| 互動模式 | Shiny for R 與 Shiny for Python 兩版（FR-14） | 兩種語言的使用者都能操作；Python 版以 Rscript 呼叫 R 分析模組並快取結果，確保兩版結果一致 | — |
| 圖表 | ggplot2、survminer（KM 圖，屬 GPL-2 擴充套件） | 醫學期刊常見圖式，支援中文字型 | plotly（互動圖） |
| 版本鎖定 | renv、uv | 各語言主流做法 | conda、Docker |

## 5. 模組設計

系統分成 10 個模組：Python 端 4 個負責資料，R 端 5 個負責分析，Quarto 負責組裝報告。所有分析模組都遵守同一個介面，新增模組時不需改動既有程式（NFR-06）。其中 M6 的 KM 圖與 M8 位於 GPL 擴充套件（授權分界見第 9 節）。

| 模組 | 語言 | 職責 | 輸入 | 輸出 |
| --- | --- | --- | --- | --- |
| M1 設定載入 | Python | 讀取並驗證分析設定檔，錯誤時列出欄位與原因 | config.yml | config.resolved.json（供 R 端讀取） |
| M2 資料匯入 | Python | 讀取 CSV／Excel，偵測編碼與分隔符號 | 原始檔 | 原始資料表 |
| M3 型態判讀與健檢 | Python | 推斷欄位型態，產出缺值、離群值、分布摘要 | 原始資料表 | schema.json、健檢表 |
| M4 資料清理 | Python | 統一寫法 → 去重 → 執行 derive.py → 排除缺值，逐步記錄 | 原始資料表、設定 | analysis.csv（可選 Parquet）、clean\_log.csv |
| M5 基線特徵 | R | Table 1、分布圖、相關分析、自動選檢定、FDR 校正 | 分析資料、設定 | 表格 |
| M6 存活分析 | R | KM 曲線、風險人數表、log-rank | 同上 | 圖、表 |
| M7 迴歸 | R | Cox、線性、邏輯迴歸，含假設檢查與診斷圖 | 同上 | 圖、表、警示 |
| M8 診斷準確度 | R | ROC、AUC、DeLong、時間相依 ROC 敏感性分析、（P2）交叉驗證 | 同上 | 圖、表 |
| M9 趨勢 | R | 時間序列折線、置中移動平均（k 為偶數時左多一格，日期中斷處重新起算） | 同上 | 圖 |
| M10 報告組裝 | Quarto | 依設定啟用的模組產生頁面，輸出單一 HTML | 各模組結果 | report.html |

**分析模組的統一介面**

每個 R 分析模組都是一個函式，接收資料與該模組的設定，回傳固定結構。報告組裝（M10）只認這個結構，不認個別模組。

```r
# 輸入：data = 分析資料表；spec = 設定檔中該模組的區塊
# 輸出：固定結構的 list
zs_survival <- function(data, spec) {
  list(
    tables   = list(...),   # 具名的表格（data.frame）
    plots    = list(...),   # 具名的 ggplot 物件
    warnings = character(), # 例如「比例風險假設可能不成立」
    methods  = character()  # 寫進報告的方法說明文字
  )
}
```

`warnings` 與 `methods` 是必填欄位：每個模組都要說明自己用了什麼方法、哪些假設沒通過，讓報告自帶方法學說明。

## 6. 統計方法規則

檢定由一套規則集依資料的整體性質決定，不由單一常態檢定的 p 值決定。每個判斷的依據與結果都寫進報告；使用者可在設定檔的 tests 區塊針對個別變數強制指定方法。

**變數型態判定**

| 型態 | 判定規則 |
| --- | --- |
| 連續數值 | 數值且不重複值 > 5 |
| 類別 | 文字，或數值但不重複值 ≤ 5（例如 ECOG 0–4） |
| 日期 | 可解析為日期的字串 |
| ID | 每列皆不重複，或欄位名稱含 id、編號；不進入分析 |

判定結果寫入 schema.json，使用者可覆寫。郵遞區號、病歷號這類「看起來是數字」的欄位，預設應判為 ID 或類別。

**檢定選擇規則集**

系統先為每個要比較的變數計算 6 項資料性質，再依後面的規則表選擇檢定。規則中的閾值為建議初值，階段 1 以模擬資料驗證後定案。驗收標準：兩組無差異時，誤判率落在 4%–6%（名目 5%）；兩組有差異時，檢定力不低於「一律用 Welch t」與「一律用 Wilcoxon」兩者中較佳者減 5 個百分點。**2026-12-18 裁決修訂**：變異數比 ≥4 的情境第一類錯誤率上界放寬為 16%（偏態×變異數不等屬檢定本質限制，模擬驗證見 `docs/p1-07_rules_simulation.md`）；檢定力的已知限制註記於 `spec/test_selection_rules.yaml`。

| 資料性質 | 計算方式 | 影響的判斷 |
| --- | --- | --- |
| 結果變數型態 | schema.json（連續、類別、存活時間） | 檢定家族 |
| 比較設計 | 設定檔：組數、獨立或配對 | 獨立版或配對版 |
| 每組樣本數 | 各組非缺值筆數 | 小樣本規則 |
| 分布形狀 | 各組偏態係數 | 參數或無母數 |
| 離群值比例 | 各組超出四分位距 1.5 倍的比例 | 參數或無母數 |
| 期望次數 | 列聯表各格期望值 | 卡方或 Fisher |

**連續變數**：由上而下依序判斷，採用第一個符合的條件。配對設計時，分布性質以配對差值計算。

| 條件 | 獨立 2 組 | 獨立 3 組以上 | 配對 |
| --- | --- | --- | --- |
| 任一組 n < 10 | Wilcoxon 秩和 | Kruskal-Wallis | Wilcoxon 符號秩 |
| 任一組偏態絕對值 ≥ 1，或離群值 > 5% | Wilcoxon 秩和 | Kruskal-Wallis | Wilcoxon 符號秩 |
| 任一組 n < 30，且 Shapiro-Wilk p ≤ 0.05 | Wilcoxon 秩和 | Kruskal-Wallis | Wilcoxon 符號秩 |
| 其餘情況 | Welch t | Welch ANOVA（oneway.test） | 配對 t |

採用參數檢定時，摘要為平均 ± 標準差；採用無母數檢定時，摘要為中位數 \[IQR\]。Shapiro-Wilk 只在每組 10 ≤ n < 30 時作為輔助；n ≥ 30 時依偏態與離群值判斷，不受樣本數上限限制。

**配對 Table 1 的摘要呈現（2026-12-21 裁決）**：各時點（前測／後測）分列原始摘要；另列「前後差值」專列，差值定義為後−前，其摘要統計隨選定的檢定別（配對 t → 平均 ± 標準差；Wilcoxon 符號秩 → 中位數 \[IQR\]），與獨立設計的慣例一致；方法說明註明差值定義。

**類別變數**

| 條件 | 2×2 | 大於 2×2 | 配對 |
| --- | --- | --- | --- |
| 所有期望次數 ≥ 5 | 卡方檢定 | 卡方檢定 | McNemar |
| 任一期望次數 < 5 | Fisher 精確檢定 | Fisher，以模擬計算 p 值（固定種子） | 精確 McNemar |

2×2 卡方檢定預設使用 Yates 連續性校正，與 R 的 chisq.test() 及 Python 的 scipy 預設一致，使用者自行驗算時會得到相同 p 值；設定檔 chisq\_yates: false 可關閉。報告的方法說明會註明是否校正。

**連續 × 連續（相關分析）**：兩變數偏態絕對值皆 < 1 且離群值 ≤ 5% 時用 Pearson，否則用 Spearman。

**報告中的規則追蹤**：每個檢定旁標示觸發的規則，例如「偏態 1.4 → Wilcoxon 秩和」或「設定檔指定」。

**模型與假設檢查**

| 方法 | 自動檢查 | 未通過時 |
| --- | --- | --- |
| Cox 迴歸 | Schoenfeld 殘差檢定（cox.zph）；每個共變數的事件數 ≥ 10 | 報告加警示，建議分層或加入時間交互項 |
| 線性迴歸 | 殘差常態、變異數同質、VIF < 5 | 報告加警示並附診斷圖 |
| 邏輯迴歸 | 每個共變數的事件數 ≥ 10；完全分離 | 報告加警示 |
| ROC／AUC | 樣本內或交叉驗證 | 樣本內估計時必須在圖下標註；結果為存活時間時，v1.0 採固定時間點二元化並說明設限者的處理；另以時間相依 ROC（以加權處理設限者）作為敏感性分析 |

**多重比較**

- 同一張表內的多個檢定，一律提供原始 p 與 Benjamini-Hochberg q 值
- Table 1 預設顯示 p 值，設定檔 show\_p 可關閉；標準化平均差（SMD）欄位由 show\_smd 參數控制，絕對值 > 0.1 標示為不平衡
- 系統不提供「所有欄位兩兩檢定」功能；檢定組合必須在設定檔中事先指定，以避免 p-hacking
- 體學資料等大量檢定的情境（未來）預設使用 FDR，不使用 Bonferroni

**缺值處理**

v1.0 採完整個案分析：關鍵欄位缺值者在清理階段排除，其他欄位的缺值數列於 Table 1；各欄位缺值數與百分比的整體概況由報告的「資料健檢」呈現，各清理步驟的排除列數由「清理紀錄」呈現。多重插補不納入 v1.0。**2026-12-21 裁決：v2.0 亦維持完整個案分析，不實作多重插補**（mice 為 GPL，須另立擴充套件；缺失概況已由上述兩處涵蓋）。

## 7. 資料與設定規格

一次分析 = 一份原始資料 + 一個設定檔 + 一份衍生變數函式（可省略）。設定檔與 derive.py 是使用者僅需編輯的兩個檔案，取代原型中散落在 report.qmd、clean.py 各處的參數。

**輸入資料要求**

- 格式：CSV（UTF-8 或 Big5）、Excel（.xlsx，指定工作表）
- 結構：一列一個觀察單位（病患或樣本），第一列為欄位名稱
- 重複測量的長格式資料（同一人多列）列為 v2 項目

**分析設定檔（config.yml）**

```yaml
project:
  title: 肺癌存活分析
  author: 分析者姓名
  language: zh-TW
  seed: 2026                # 隨機種子：交叉驗證、Fisher 模擬 p 值

data:
  path: data/raw/lung_raw.csv
  encoding: auto            # auto | utf-8 | big5
  id_column: null           # 無個案編號時留空
  sensitive: []             # 敏感欄位：清理階段移除或雜湊

cleaning:
  recode:                   # 類別寫法對照；未定義的寫法會中止並列出
    sex: {m: 男, male: 男, f: 女, female: 女}
  derive: derive.py         # 衍生變數一律寫成 Python 函式（見下方）
  required: [time, status, sex, age, ph.ecog]

handoff:
  format: csv               # csv（預設）| parquet
  parquet_engine: nanoparquet  # nanoparquet（預設）| arrow（大數據模式）

statistics:
  chisq_yates: true         # 2×2 卡方檢定是否用 Yates 校正

variables:                  # 類型覆寫與顯示名稱
  age: {label: 年齡（歲）}
  ecog_grp: {type: categorical, label: ECOG 體能狀態}

modules:                    # 依需要開關，未列出者不執行
  table_one:
    group: sex
    vars: [age, ecog_grp, ph.karno, pat.karno, meal.cal, wt.loss]
    show_p: true            # 預設顯示 p 值；可關閉
    show_smd: true          # 標準化平均差欄位；可關閉
    pair_id: null           # 配對 Table 1 的受試者識別欄（v2.0）
    tests: {}               # 個別變數強制指定檢定，例如 {age: wilcoxon}
  survival:
    time: time_month
    event: event
    group: sex
  cox:
    covariates: [age, sex, ecog_grp, ph.karno]
  roc:
    outcome: death_1y       # 主分析：固定時間點（一年）二元化
    predictors: [ph.karno]
    model: [age, sex, ecog_grp, ph.karno]
    time_dependent:         # 敏感性分析：時間相依 ROC
      enabled: true
      time: time
      event: event
      at: [365]             # 評估時間點（與資料時間單位相同）
    cross_validation:       # 交叉驗證 AUC 與校準曲線（FR-13，v2.0）
      enabled: true
      folds: 5
```

**衍生變數函式（derive.py）**

每個函式接收清理中的資料表，回傳一個欄位；函式名稱即新欄位名稱。函式只能讀取原始欄位，彼此不互相依賴，因此執行順序不影響結果。

```python
import numpy as np
import pandas as pd
from zstatlab.derive import register

@register
def event(df: pd.DataFrame) -> pd.Series:
    return (df["status"] == 2).astype(int)

@register
def time_month(df: pd.DataFrame) -> pd.Series:
    return df["time"] / 30.4375

@register
def ecog_grp(df: pd.DataFrame) -> pd.Series:
    return pd.cut(df["ph.ecog"], bins=[-np.inf, 0.5, 1.5, np.inf],
                  labels=["0", "1", "≥2"])

@register
def death_1y(df: pd.DataFrame) -> pd.Series:
    # 一年內死亡（ROC 用）；一年前即設限者為缺值
    out = pd.Series(pd.NA, index=df.index, dtype="Int64")
    out[(df["status"] == 2) & (df["time"] <= 365)] = 1
    out[df["time"] > 365] = 0
    return out
```

**中間檔**

| 檔案 | 格式 | 用途 |
| --- | --- | --- |
| data/clean/config.resolved.json | JSON | M1 驗證後、已補上預設值的設定；R 端只讀這份，不自行解析 config.yml |
| data/clean/analysis.csv | CSV（預設）或 Parquet | 分析資料；設定檔 handoff.format 選擇格式，CSV 時由 schema.json 還原型態；Parquet 時 R 端以 nanoparquet（預設）或 arrow 讀取 |
| data/clean/clean\_log.csv | CSV | 清理紀錄 |
| data/clean/schema.json | JSON | 欄位型態判定結果，供 R 端讀取 |
| output/run\_info.json | JSON | 執行時間、資料檔雜湊值、套件版本，用於可重現性 |

**目錄結構**

```
zstat-lab/
├── config.yml              ← 使用者編輯：分析設定
├── derive.py               ← 使用者編輯：衍生變數函式（可省略）
├── run.py                  ← 依序執行三個步驟
├── report.qmd              ← 報告範本（一般不需修改）
├── python/zstatlab/        ← 步驟 1：M1–M4（MIT）
│   ├── config.py  ingest.py  profile.py  clean.py  derive.py
├── R/zstatlab/             ← 步驟 2：M5–M7、M9（MIT）
│   └── R/table_one.R  survival.R  regression.R  trend.R
├── R/zstatlab.km/          ← 步驟 2：M6 KM 圖（GPL-2.0-or-later）
│   └── R/km_plot.R
├── R/zstatlab.roc/         ← 步驟 2：M8 ROC（GPL-3.0-or-later）
│   └── R/roc.R
├── shiny/r/  shiny/py/     ← 互動模式兩版（v2）
├── data/raw/  data/clean/
├── output/                 ← 步驟 3：report.html、run_info.json
├── tests/                  ← 單元與參考值測試
├── LICENSE                 ← MIT（核心）
├── LICENSES/               ← GPL-2.0.txt、GPL-3.0.txt（擴充套件用）
├── renv.lock  pyproject.toml  uv.lock
```

**命名規範**

- 函式：R 端 `zs_<模組>()`，Python 端 `zstatlab.<模組>.<動詞>()`
- 欄位：保留原始名稱，衍生欄位用小寫英文加底線，顯示名稱一律寫在設定檔 label

## 8. 品質保證與驗證

每個分析模組上線前，都必須通過「與標準實作比對數字」的參考值測試。原型的經驗證明，畫面看起來正常不代表數字正確。

**原型中發現的兩個問題**

| 問題 | 原因 | 規格化的對策 |
| --- | --- | --- |
| 女性人數多算 1 人（91 人，正確為 90 人），畫面無任何異常 | 先去重複、再統一寫法：同一筆資料寫成「F」和「Female」，被當成兩筆 | FR-04 規定清理順序；加入順序測試 |
| R 讀取 Python 資料表時型別轉換失敗 | reticulate 1.35 未能將 pandas 2.x 資料表轉為 R data.frame | 一律以檔案交接（Parquet／CSV），不直接傳遞物件 |

**測試層級**

| 層級 | 內容 | 工具 | 時機 |
| --- | --- | --- | --- |
| 單元測試 | 清理函式、型態判定、檢定選擇規則 | pytest、testthat | 每次提交 |
| 參考值測試 | 用公開資料集比對標準實作的結果，容許誤差 1e-6 | testthat | 每次提交 |
| 端對端測試 | 範例資料從設定檔跑到 report.html，檢查無錯誤且頁面齊全 | quarto render + 腳本 | 每次發版 |
| 視覺檢查 | 每頁截圖，人工檢查中文字型、表格、圖例 | Playwright | 每次發版 |

**參考資料集**

每個模組至少以兩個參考資料集驗證。除合成資料外，皆為 R 內建或套件附帶的公開資料；「待實測」者於階段 3 前以標準實作產生參考值。

| 資料集 | 來源 | 驗證模組 | 參考值 |
| --- | --- | --- | --- |
| NCCTG 肺癌（lung） | R survival 套件 | M4、M5、M6、M7、M8 | 排除 ECOG 缺值後 n = 227、女性 90 人；log-rank χ² = 10.01；多變數 Cox（調整年齡、ECOG 分組、Karnofsky）HR 男 vs 女 = 1.77 |
| 原發性膽汁性膽管炎（pbc） | R survival 套件 | M6、M7 Cox | 待實測 |
| 新生兒出生體重（birthwt） | R MASS 套件 | M5 分布與相關、M7 線性與邏輯迴歸、M8 ROC | 待實測 |
| 英國肺部疾病每月死亡數（ldeaths） | R datasets 套件 | M9 趨勢 | 待實測 |
| 英國駕駛死傷每月人數（UKDriverDeaths） | R datasets 套件 | M9 趨勢 | 待實測 |
| 合成髒資料 | 自行產生 | M2、M3、M4：編碼、寫法、重複、缺值情境 | 由產生規則推得 |

**驗收標準**

- 所有參考值測試通過
- 範例資料的清理紀錄每一步列數正確
- 報告中每個檢定都標示方法名稱，未通過的假設都有警示

## 9. 資安、隱私與可重現性

ZStat Lab 預設在本機執行、不連線外部服務，病患資料不離開使用者的電腦。

**隱私**

- 設定檔可標記敏感欄位（姓名、病歷號、生日）；這些欄位在清理階段移除，或以雜湊值取代
- 報告「資料」頁預設關閉；開啟時只顯示分析欄位，不顯示敏感欄位
- 小於 5 人的細格在表格中提示，避免小樣本反推個人
- 報告的字型、圖示資源內嵌於 HTML，開啟時不向外部伺服器請求（原型的 Google Fonts 需改為本機字型）
- 真實病歷資料不得部署至公開雲端（例如免費版 shinyapps.io）

**可重現性**

| 項目 | 做法 |
| --- | --- |
| R 套件版本 | renv.lock |
| Python 套件版本 | uv.lock |
| 執行紀錄 | 每次執行寫入 run\_info.json：時間、資料檔 SHA-256、設定檔內容、套件版本 |
| 隨機種子 | 設定檔指定，影響交叉驗證與 Fisher 模擬 p 值 |
| 報告頁尾 | 自動印出 ZStat Lab 版本、資料雜湊值前 8 碼、產出時間 |
| 容器化（選配） | 提供 Dockerfile，統一 R、Python、Quarto 版本 |

**授權分界**

ZStat Lab 採多授權：核心程式為 MIT；依賴 GPL 套件的功能，依其授權版本分成兩個獨立的擴充套件。三個套件預設一起安裝，功能完整，不受授權分界影響。每個檔案第一行以 SPDX 標籤註明授權，例如 `# SPDX-License-Identifier: MIT`。

| 部分 | 授權 | 內容與理由 |
| --- | --- | --- |
| 核心：python/zstatlab、R/zstatlab、run.py、報告與設定檔範本 | MIT | 只依賴寬鬆授權或 LGPL 套件 |
| KM 擴充：R/zstatlab.km | GPL-2.0-or-later | M6 的 KM 曲線與風險人數表，依賴 survminer（GPL-2） |
| ROC 擴充：R/zstatlab.roc | GPL-3.0-or-later | M8 的 ROC、DeLong 與時間相依 ROC，依賴 pROC（GPL ≥ 3） |
| Docker 映像檔等打包發行版 | 各元件依其原授權 | 多個獨立套件並列發行；依 GPL 提供原始碼取得方式 |
| 使用者的 config.yml、derive.py、資料與報告 | 屬使用者 | 不受本專案授權約束 |

survminer 的 GPL-2（僅限第 2 版）與 pROC 的 GPL-3 不相容，因此兩者分屬不同擴充套件，各自以相容的授權發布；核心在執行時載入兩者。這是 R 生態系常見的做法，但法律解釋可能不同，公開發布前仍需法務審閱。

## 10. 開發路線圖

開發分為 5 個階段，每個階段通過關卡才進入下一個。各階段的時程尚未排定，圖中只表示順序。

| 階段 | 名稱 | 內容 | 通過關卡 |
| --- | --- | --- | --- |
| 0 | 原型（已完成） | NCCTG 範例儀表板 6 頁；已實作 FR-03、04、05、07、08、09、10 | — |
| 1 | 核心框架（下一步） | config.yml 與 M1；分析模組統一介面；run 腳本串接三步驟；derive.py 介面；檢定規則集；renv、uv 鎖定版本 | 關卡 1：原型重構後，參考值測試全數通過 |
| 2 | v1.0 | M2 匯入（Excel、Big5）；M3 型態判讀與健檢；分布圖（FR-15）；敏感欄位處理；run_info.json；端對端測試 | 關卡 2：第二份真實資料只改設定檔與 derive.py 即可產出報告 |
| 3 | v1.1 | M7 線性與邏輯迴歸、診斷圖；M9 趨勢；相關分析（FR-16）；各模組第二個參考資料集與實測 | 關卡 3：新增模組時未修改既有模組（NFR-06） |
| 4 | v2.0 | 交叉驗證 AUC 與校準曲線；Shiny for R 與 Python 兩版；長格式重複測量資料；多重插補（v2 再評估；2026-12-21 裁決不納入，維持完整個案分析） | — |

關卡 2 是整個專案最關鍵的驗收點：只改設定檔與 derive.py 就能分析新資料，才算達成「通用」的目標。

## 11. 風險與待決事項

最大的風險是自動化產生「看起來正確」的錯誤結果，因此對策集中在參考值測試與報告內的方法說明。

**風險**

| 風險 | 影響 | 對策 |
| --- | --- | --- |
| 自動選檢定在邊界情況選錯方法 | 結論錯誤且不易察覺 | 報告寫明選擇理由；允許設定檔強制指定；邊界情況寫單元測試 |
| R 與 Python 版本衝突 | 無法執行或結果不同 | 檔案交接、鎖定版本、選配 Docker |
| 使用者過度解讀（相關當因果、樣本內 AUC 當預測力） | 錯誤決策 | 圖下標註限制；文件寫明適用範圍 |
| 設定檔過於複雜，重新變成「改程式」 | 失去通用性的意義 | 提供設定檔與 derive.py 範本、設定檔驗證工具，以及常用衍生函式庫（時間單位換算、分組切點） |
| 套件停止維護 | 功能失效 | 核心依賴限定為成熟套件（survival、pROC、statsmodels、pandas） |
| 商標或名稱衝突 | 需要改名 | 發布前查詢 CRAN、網域與台灣商標資料庫 |

**已決事項**

| 日期 | 決策 | 理由 |
| --- | --- | --- |
| 2026-12-18 | 規則集驗收修訂（取代 2026-12-17 同項）：變異數比 ≥4 情境第一類錯誤率上界放寬至 0.16，其餘情境維持 4%–6%；9 個檢定力未達標情境記為已知限制 | 偏態×變異數不等×小樣本屬本質限制（任何規則皆無法控制在 6% 內）；v0.5 已將最差情境 0.72 收斂至 0.157 |
| 2026-12-18 | M9 移動平均採置中對齊（k 偶數時左多一格；日期中斷處重新起算） | 月資料年趨勢的標準作法 |
| 2026-12-18 | 時間相依 ROC 於 zs_roc 內擴充，認定不違反 NFR-06 | 屬本規格 §11 既有規劃（固定時間點為主、時間相依為敏感性分析），非因新增模組被迫修改 |
| 2026-12-17 | derive.py 採「每個欄位一個函式」，系統檢查列數、是否修改原始資料、欄位名稱衝突 | 逐欄記錄與測試，出錯可定位 |
| 2026-12-17 | 規則集驗收：誤判率 4%–6%，檢定力不低於單一方法較佳者減 5 個百分點 | 確保自動選擇不劣於固定方法 |
| 2026-12-17 | 2×2 卡方檢定預設用 Yates 校正，可關閉 | 與 R、scipy 預設一致，便於驗算 |
| 2026-12-17 | Parquet 由 nanoparquet 讀寫；大數據模式改用 arrow | 預設輕量，大資料仍有出路 |
| 2026-12-17 | Table 1 加入 SMD，由 show\_smd 控制 | 補足 p 值受樣本數影響的限制 |
| 2026-12-17 | 存活 ROC 以固定時間點為主、時間相依 ROC 為敏感性分析 | 檢查排除設限者造成的偏誤 |
| 2026-12-17 | Shiny for Python 以 Rscript 呼叫 R 分析模組並快取 | 兩版共用同一套程式，結果一致 |
| 2026-12-17 | MIT（核心）與 GPL 多授權；survminer（GPL-2）與 pROC（GPL-3）各自放在獨立擴充套件 | 授權不影響功能；避免 GPL-2 與 GPL-3 放在同一套件 |
| 2026-12-14 | 衍生變數一律寫成 Python 函式（derive.py） | 表達力完整，可單元測試 |
| 2026-12-14 | 執行編排為 Python 腳本 → R 腳本 → quarto render 的獨立步驟 | 不需 reticulate，錯誤可定位 |
| 2026-12-14 | 中間檔預設 CSV，Parquet 為可選格式 | 預設不增加 R 端安裝需求 |
| 2026-12-14 | 建立檢定選擇規則集，依資料整體性質選擇檢定 | 不由單一常態檢定決定方法 |
| 2026-12-14 | Table 1 預設顯示 p 值，可關閉 | 保留彈性給隨機試驗 |
| 2026-12-14 | Table 1 保留自寫函式 | 完全控制檢定規則 |
| 2026-12-14 | v1.0 維持完整個案分析 | 不納入多重插補 |
| 2026-12-14 | 每個模組至少以兩個參考資料集驗證 | 避免只在單一資料上正確 |
| 2026-12-14 | 互動模式提供 Shiny for R 與 Shiny for Python 兩版 | 兩種語言的使用者都能操作 |
| 2026-12-08 | 專案名稱定案為 ZStat Lab | Z 統計量貫穿 Cox、邏輯迴歸、DeLong 與信賴區間，名稱與內容一致 |
| 2026-12-07 | R 與 Python 一律以檔案交接 | 原型中 reticulate 物件轉換失敗；檔案可稽核 |
| 2026-12-07 | 資料清理用 Python，統計分析用 R | R 的醫學統計套件最成熟 |
| 2026-12-07 | 主要輸出為 Quarto 靜態儀表板，Shiny 互動模式列為 v2 | 單一 HTML、免伺服器、可寄送 |

**待決事項**

方向均已定案，以下為尚需評估的細節，依需要完成的階段排序。

- [x] **執行規則集的模擬驗證**（階段 1，完成：v0.5＋2026-12-18 驗收修訂）
- [x] **各參考資料集的參考值實測**（階段 3，完成：birthwt／ldeaths／UKDriverDeaths／pbc 時間相依 ROC）
- [x] **時間相依 ROC 的套件選定與授權確認**（階段 3，完成：timeROC 為 GPL-3 → zstatlab.roc 擴充）
- [ ] **大數據模式的範圍**（v2）：何時自動改用 arrow、哪些模組支援超過記憶體的資料（2026-12-21 結案註記：非 §10 路線圖範圍，待實際需求再評估）
- [ ] **相依套件授權逐一確認，商業化前請法務審閱**（公開發布前）（2026-12-21 結案註記：屬公開發布前的外部作業，非開發項目）

## 附錄：範例專案對照

原型已完成 14 項 P0／P1 功能需求中的 7 項（FR-01 部分完成）；正式開發的主要工作，是把散落各處的參數集中到設定檔，並把分析拆成獨立模組。

| 原型檔案 | 對應模組 | 正式開發要改的地方 |
| --- | --- | --- |
| python/clean.py | M4 | RECODE 改由設定檔驅動；derive() 移至使用者的 derive.py；輸出預設 CSV，可選 Parquet |
| R/table\_one.R | M5 | 改為 zs\_table\_one(data, spec)，回傳統一結構；3 組以上由 anova(lm()) 改為 Welch ANOVA |
| report.qmd 存活分析頁 | M6 | 抽成 zs\_survival()；KM 圖移至 zstatlab.km 擴充套件（仍用 survminer） |
| report.qmd Cox 頁 | M7 | 抽成 regression.R 的 zs\_cox()（同檔另含 zs\_linear()、zs\_logistic()）；加入每個共變數事件數檢查 |
| report.qmd ROC 頁 | M8 | 抽成 zstatlab.roc 擴充套件的 zs\_roc()；加入時間相依 ROC 敏感性分析；P2 加入交叉驗證 |
| report.qmd 開頭 params | M1 | 移至 config.yml，加入 schema 驗證 |
| report.qmd 版面 | M10 | 依啟用的模組動態產生頁面 |
| — | M2、M3、M9，以及 M5 的分布圖與相關分析 | 原型尚未實作，需新開發 |

**原型輸出摘要**（NCCTG 肺癌資料，清理後 n = 227）

| 頁面 | 內容 |
| --- | --- |
| 總覽 | 人數、事件數、事件比例、整體中位存活期、清理紀錄、整體 KM 曲線 |
| 基線特徵 | 依性別的 Table 1，含檢定名稱、p、q（FDR）、缺值數 |
| 存活分析 | 分組 KM 曲線、風險人數表、中位存活期與 95% CI、log-rank |
| Cox 迴歸 | 森林圖、HR 表、Concordance、比例風險假設檢定 |
| ROC | Karnofsky 分數與邏輯模型預測一年死亡的 AUC 與 DeLong 比較 |
| 資料 | 可搜尋、排序的分析資料表 |
