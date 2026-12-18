# SPDX-License-Identifier: MIT
"""M3 型態判讀與整數正規化：數值編碼類別欄位的 levels 須與 R 讀回值一致。"""

import numpy as np
import pandas as pd

from zstatlab.profile import build_schema, infer_type, normalize_integral_floats


def test_infer_type_numeric_low_cardinality_is_categorical():
    # 含缺值的數值欄位在 pandas 是 float64（np.nan），與 read_data 實際行為一致
    s = pd.Series([0.0, 1.0, 2.0, 3.0, np.nan, 1.0])
    assert s.dtype == np.float64
    assert infer_type("ph.ecog", s) == "categorical"


def test_normalize_integral_floats_converts_to_int64():
    df = pd.DataFrame(
        {
            "code": pd.Series([0.0, 1.0, 2.0, np.nan, 1.0]),
            "dose": pd.Series([0.5, 1.5, 2.5, 1.0, 0.5]),
        }
    )
    out = normalize_integral_floats(df)
    assert str(out["code"].dtype) == "Int64"
    # 非整數值欄位維持 float
    assert str(out["dose"].dtype) == "float64"
    # 原輸入不被修改
    assert str(df["code"].dtype) == "float64"


def test_numeric_categorical_levels_match_csv_roundtrip():
    """整數編碼類別欄位：levels 與 CSV 字串化後的值必須一致（R 讀回對得上）。"""
    df = pd.DataFrame(
        {
            "grp": pd.Series([1.0, 0.0, 0.0, np.nan, 1.0, 0.0, 1.0]),
            "score": [10.5, 20.5, 30.5, 40.5, 50.5, 60.5, 70.5],
        }
    )
    out = normalize_integral_floats(df)
    schema = build_schema(out, {})
    assert schema["columns"]["grp"]["levels"] == ["0", "1"]
    csv_text = out.to_csv(index=False)
    # CSV 中 grp 值不可出現 "1.0" 寫法（R 會讀成數值 1 而對不上 "1.0" 層級）
    assert "1.0" not in csv_text
    assert "\n1,10.5" in csv_text
    assert schema["columns"]["score"]["type"] == "continuous"
