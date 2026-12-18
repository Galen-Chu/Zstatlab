# SPDX-License-Identifier: MIT
"""M3 型態判讀（階段 1 範圍：產出 schema.json 的型態判定；完整健檢於階段 2）。

判定規則（SA 第 6 節「變數型態判定」）：
- 連續數值：數值且不重複值 > 5
- 類別：文字，或數值但不重複值 ≤ 5
- 日期：可解析為日期的字串
- ID：每列皆不重複，或欄位名稱含 id／編號；不進入分析
- variables.<欄位>.type 可覆寫（config.schema.json）
"""
from __future__ import annotations

import re

import pandas as pd

ID_NAME_HINT = re.compile(r"(id|編號|no$|_no)", re.IGNORECASE)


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
                else:
                    levels = sorted(non_null.astype(str).unique().tolist())
                entry["levels"] = [str(v) for v in levels]
        columns[col] = entry
    return {"row_count": len(df), "columns": columns}
