# SPDX-License-Identifier: MIT
"""M3 型態判讀與健檢：schema.json 的型態判定＋缺值／離群值／偏態健檢表。

判定規則（SA 第 6 節「變數型態判定」）：
- 連續數值：數值且不重複值 > 5
- 類別：文字，或數值但不重複值 ≤ 5
- 日期：可解析為日期的字串
- ID：每列皆不重複，或欄位名稱含 id／編號；不進入分析
- variables.<欄位>.type 可覆寫（config.schema.json）
"""
from __future__ import annotations

import math
import re

import pandas as pd

# 名稱提示：id／編號需有分隔邊界，避免誤中 karno（no$）、width（id）這類字尾
ID_NAME_HINT = re.compile(r"(?:^|[._\s\-])id(?:$|[._\s\-])|編號|(?:^|[._\s\-])no$",
                          re.IGNORECASE)


def infer_type(col: str, s: pd.Series) -> str:
    """推斷單一欄位的型態（規則先後＝SA 表列順序，名稱提示最強）。"""
    non_null = s.dropna()
    if len(non_null) == 0:
        return "text"
    # 名稱含 id／編號：不進入分析（郵遞區號、病歷號這類欄位的預設歸宿）
    if ID_NAME_HINT.search(col):
        return "id"
    if pd.api.types.is_bool_dtype(non_null):
        return "categorical"
    if pd.api.types.is_numeric_dtype(non_null):
        return "continuous" if non_null.nunique() > 5 else "categorical"
    # object 欄位但值全是數值（如衍生函式回傳 int＋pd.NA）：走數值判定，
    # 避免被日期解析誤判（to_datetime 會把 0/1 當成 Excel 序號）
    if not non_null.map(lambda v: isinstance(v, str)).any():
        conv = pd.to_numeric(non_null, errors="coerce")
        if len(conv) and conv.notna().all():
            return "continuous" if conv.nunique() > 5 else "categorical"
    # 字串欄位：可解析日期 → date；其餘非唯一 → categorical
    try:
        parsed = pd.to_datetime(non_null, format="mixed", errors="coerce")
    except (ValueError, TypeError):
        parsed = pd.to_datetime(non_null, errors="coerce")
    if parsed.notna().mean() > 0.9:
        return "date"
    if non_null.is_unique:
        return "id"
    return "categorical"


def normalize_integral_floats(df: pd.DataFrame) -> pd.DataFrame:
    """float 欄位若非空值全為整數，轉為可空整數型態。

    pandas 讀含缺值的整數編碼欄位（如 ph.ecog 的 0–3）會得到 float64；
    若照原樣寫出，schema levels 與 CSV 值都會是 "0.0"、"1.0"，R 讀回後
    變成數值 0 而對不上字串層級，導致整欄轉缺值。統一轉整數使兩側一致。
    """
    out = df.copy()
    for col in out.columns:
        s = out[col]
        if pd.api.types.is_float_dtype(s):
            nn = s.dropna()
            if len(nn) and bool((nn == nn.round()).all()):
                out[col] = s.astype("Int64")
    return out


def build_schema(df: pd.DataFrame, overrides: dict | None = None) -> dict:
    """產出 schema.json 內容（row_count＋各欄位 type／label／levels／source）。

    overrides：config 的 variables 區塊（type／label／levels 覆寫）。
    levels 僅類別欄位提供（排序後的觀察值），順序即報告顯示順序。
    """
    overrides = overrides or {}
    columns: dict = {}
    for col in df.columns:
        s = df[col]
        ov = overrides.get(col, {})
        col_type = ov.get("type") or infer_type(col, s)
        entry: dict = {
            "type": col_type,
            "label": ov.get("label", col),
            "source": "raw",
        }
        if col_type == "categorical":
            if "levels" in ov:
                entry["levels"] = list(ov["levels"])
            else:
                non_null = s.dropna()
                if pd.api.types.is_numeric_dtype(non_null):
                    levels = sorted(non_null.unique().tolist())
                    # 整數值用整數字串（R 讀回 as.character(0)="0"，非 "0.0"）
                    entry["levels"] = [
                        str(int(v)) if float(v).is_integer() else str(v) for v in levels
                    ]
                else:
                    entry["levels"] = sorted(non_null.astype(str).unique().tolist())
        columns[col] = entry
    return {"row_count": len(df), "columns": columns}


def type2_skewness(s: pd.Series) -> float:
    """type-2 偏態（與 R 端 zs_skewness／e1071 type=2 相同公式）。"""
    x = pd.to_numeric(s, errors="coerce").dropna().to_numpy(dtype="float64")
    n = x.size
    if n < 3:
        return 0.0
    mu = x.mean()
    m2 = ((x - mu) ** 2).mean()
    m3 = ((x - mu) ** 3).mean()
    if m2 <= 0 or not math.isfinite(m3):
        return 0.0
    g1 = m3 / m2 ** 1.5
    return float(g1 * math.sqrt(n * (n - 1)) / (n - 2))


def iqr_outlier_count(s: pd.Series, k: float) -> int:
    """超出四分位距 k 倍的觀察值個數（k 由規則集 outlier_iqr_k 提供）。"""
    x = pd.to_numeric(s, errors="coerce").dropna()
    if len(x) < 4:
        return 0
    q1, q3 = x.quantile([0.25, 0.75])
    iqr = q3 - q1
    if iqr <= 0:
        return 0
    lo, hi = q1 - k * iqr, q3 + k * iqr
    return int(((x < lo) | (x > hi)).sum())


def build_health_check(df: pd.DataFrame, schema: dict, outlier_k: float) -> pd.DataFrame:
    """產出健檢表（FR-06）：每欄位一列——缺值、離群值、偏態。

    離群值與偏態僅連續變數計算（k 由 spec/test_selection_rules.yaml 讀取，
    不寫死）；類別／日期／ID／文字僅統計缺值。
    """
    rows = []
    n = len(df)
    for col, meta in schema["columns"].items():
        s = df[col] if col in df.columns else pd.Series(dtype="object")
        n_missing = int(s.isna().sum())
        is_cont = meta.get("type") == "continuous"
        outliers = iqr_outlier_count(s, outlier_k) if is_cont else None
        skew = type2_skewness(s) if is_cont else None
        n_valid = n - n_missing
        rows.append({
            "column": col,
            "type": meta.get("type", ""),
            "missing": n_missing,
            "missing_pct": round(100 * n_missing / n, 1) if n else 0.0,
            "outliers": outliers if is_cont else "",
            "outlier_pct": round(100 * outliers / n_valid, 1)
            if is_cont and n_valid else ("" if not is_cont else 0.0),
            "skewness": round(skew, 3) if is_cont else "",
        })
    return pd.DataFrame(rows)
