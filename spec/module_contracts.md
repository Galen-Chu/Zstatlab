# 模組介面與交接檔規格

本檔補充 `docs/SA_v0.4.md` 第 5、7 節，定義實作時需要的精確介面。與 SA 衝突時以 SA 為準，並記入 `OPEN_QUESTIONS.md`。

## 1. 執行流程（run.py）

```
python run.py [--config config.yml] [--from-step {1,2,3}] [--to-step {1,2,3}]
```

| 步驟 | 指令 | 輸入 | 輸出 |
| --- | --- | --- | --- |
| 1 Python | `python -m zstatlab.pipeline --config <path>` | config.yml、derive.py、原始資料 | `data/clean/` 下 4 個交接檔 |
| 2 R | `Rscript -e 'zstatlab::zs_run("data/clean")'` | `data/clean/` | `output/results/<模組>.rds`、`output/results/index.json` |
| 3 Quarto | `quarto render report.qmd --output-dir output` | `output/results/` | `output/report.html` |

- 三個步驟以子程序執行，彼此不共用記憶體。
- 結束碼：`0` 成功、`1` 設定檔錯誤、`2` 資料匯入或清理錯誤、`3` R 分析錯誤、`4` 報告產出錯誤。
- 任一步失敗時，以繁體中文印出「步驟 N 失敗」、原因與建議處理方式，並停止後續步驟。
- 全部完成後寫出 `output/run_info.json`（見第 4 節）。

## 2. Python 端

### 2.1 設定載入（M1）

```python
zstatlab.config.load(path: str) -> dict          # 讀取 YAML、套用預設值、以 spec/config.schema.json 驗證
zstatlab.config.write_resolved(cfg: dict, out_dir: str) -> str   # 寫出 config.resolved.json
```

- 驗證失敗時拋出 `ConfigError`，訊息列出每個錯誤的欄位路徑（例如 `modules.cox.covariates[2]`）與原因。
- 預設值以 `config.schema.json` 中的 `default` 為準。

### 2.2 衍生變數登記（derive.py）

```python
from zstatlab.derive import register

@register
def <新欄位名稱>(df: pd.DataFrame) -> pd.Series: ...
```

系統執行每個登記的函式後檢查以下 5 點，任一不符即拋出 `DeriveError`，訊息包含函式名稱：

1. 回傳值是 `pd.Series`（或可轉為 Series 的一維陣列）
2. 長度與輸入資料列數相同，索引一致
3. 未修改輸入的 `df`（以執行前後的雜湊值比對）
4. 函式名稱不與既有欄位重複
5. 函式只讀取非衍生欄位（函式彼此不依賴，執行順序不影響結果）

每個衍生欄位在清理紀錄中各記一列，例如「衍生 event」。

### 2.3 資料清理（M4）

```python
zstatlab.clean.run(df: pd.DataFrame, cfg: dict) -> tuple[pd.DataFrame, pd.DataFrame]
```

順序固定：統一寫法（`cleaning.recode`，比對前先去頭尾空白、轉小寫）→ 移除完全重複的列 → 執行 derive.py → 移除敏感欄位或雜湊（`data.sensitive`）→ 排除 `cleaning.required` 欄位有缺值的列。

## 3. 交接檔（data/clean/）

| 檔案 | 格式 |
| --- | --- |
| `config.resolved.json` | config.yml 套用預設值後的完整內容，另加 `"_meta": {"zstatlab_version": "...", "resolved_at": "ISO 8601"}` |
| `analysis.csv` 或 `analysis.parquet` | 分析資料。CSV：UTF-8、無索引欄、缺值為空字串、日期為 ISO 8601 |
| `schema.json` | 見下方 |
| `clean_log.csv` | 兩欄：`step`（步驟說明，繁體中文）、`rows`（該步驟後的列數） |
| `health_check.csv` | 健檢表（FR-06，2026-12-18 D4 決議新增）：`column, type, missing, missing_pct, outliers, outlier_pct, skewness`；離群值（IQR 1.5 倍，倍數由規則集 `outlier_iqr_k` 讀取）與偏態（type 2）僅連續變數計算，其餘型態留空。zs_run 將其併入 index.json 供報告總覽頁顯示 |

`schema.json`：

```json
{
  "row_count": 227,
  "columns": {
    "age":      {"type": "continuous",  "label": "年齡（歲）", "source": "raw"},
    "sex":      {"type": "categorical", "label": "sex", "levels": ["女", "男"], "source": "raw"},
    "ecog_grp": {"type": "categorical", "label": "ECOG 體能狀態", "levels": ["0", "1", "≥2"], "source": "derived"},
    "inst":     {"type": "id", "label": "inst", "source": "raw"}
  }
}
```

- `type` 只能是 `continuous`、`categorical`、`date`、`text`、`id`。
- 類別欄位必須有 `levels`，順序即報告中的顯示順序；R 端依此建立 factor。
- 判定規則見 SA 第 6 節「變數型態判定」；`variables.<欄位>.type` 可覆寫。

## 4. 輸出

### 4.1 R 分析模組

```r
zs_<模組>(data, spec) -> list(tables, plots, warnings, methods)
```

| 欄位 | 型態 | 說明 |
| --- | --- | --- |
| `tables` | 具名 list，元素為 data.frame | 報告中的表格；檢定結果表需有「檢定」與「規則」兩欄 |
| `plots` | 具名 list，元素為 ggplot 物件 | 報告中的圖 |
| `warnings` | character | 未通過的假設檢查等警示；沒有時為 `character(0)` |
| `methods` | character | 寫進報告的方法說明 |

- `spec` 是 `config.resolved.json` 中該模組的區塊，另由 `zs_run()` 合併 `statistics` 與 `project.seed`。
- 擴充套件未安裝時，`zs_run()` 略過該功能，並在 `warnings` 註明「未安裝 zstatlab.roc，ROC 分析已停用」。
- 各模組結果存為 `output/results/<模組>.rds`；`output/results/index.json` 列出已執行的模組與順序，供 report.qmd 產生頁面。
- `zs_run()` 的模組順序：table_one → correlation → survival → cox → regression → roc → trend。

**模組與輸出清單**（tables／plots 的鍵；v1.1）：

| 模組 | 函式 | tables | plots |
| --- | --- | --- | --- |
| table_one | `zs_table_one()` | `table_one`（pair_id 時含前測／後測／差值列） | 各變數直方圖／箱形圖／長條圖成對 |
| correlation | `zs_correlation()` | `correlation`（長表）、`matrix`（下三角） | `<var1>__x__<var2>` 散布圖 |
| survival | `zs_survival()` | `median_survival`、`logrank` | `km_overall`、`km_grouped`（zstatlab.km） |
| cox | `zs_cox()` | `hr`、`model_summary`、`zph` | `forest` |
| regression（linear） | `zs_linear()` | `coefficients`、`model_summary`、`assumption_checks`、`vif` | `residuals_fitted`、`qq`、`scale_location` |
| regression（logistic） | `zs_logistic()` | `coefficients`、`model_summary` | `deviance_fitted`、`qq` |
| roc | `zstatlab.roc::zs_roc()` | `auc`（含估計方式欄）、`td_auc`（時間相依啟用）、`cv_folds`、`calibration`、`calibration_summary`（交叉驗證啟用） | `roc`、`td_auc`、`calibration` |
| trend | `zs_trend()` | `series`、`summary` | `trend` |


### 4.2 run_info.json

```json
{
  "zstatlab_version": "0.1.0",
  "started_at": "2026-12-17T15:00:00+08:00",
  "finished_at": "2026-12-17T15:00:42+08:00",
  "data_sha256": "…",
  "config": { "…": "config.resolved.json 的內容" },
  "seed": 2026,
  "versions": {"python": "3.12.x", "R": "4.4.x", "quarto": "1.x", "packages": {"pandas": "…", "survival": "…"}},
  "steps": [{"step": 1, "status": "ok", "seconds": 3.1}]
}
```

報告頁尾印出：ZStat Lab 版本、`data_sha256` 前 8 碼、產出時間。
