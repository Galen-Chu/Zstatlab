# SPDX-License-Identifier: MIT
"""M3 型態判讀、整數正規化與健檢（P2-03）。"""

import numpy as np
import pandas as pd
import pytest

from zstatlab.profile import (
    build_health_check,
    build_schema,
    infer_type,
    iqr_outlier_count,
    normalize_integral_floats,
    type2_skewness,
)


def test_type2_skewness_matches_scipy_reference():
    # scipy.stats.skew(x, bias=False)＝type 2（R e1071 同）
    assert type2_skewness(pd.Series([1, 2, 3, 4, 100])) == pytest.approx(
        2.232395911636458, abs=1e-12)
    assert type2_skewness(pd.Series(range(1, 11))) == pytest.approx(0, abs=1e-12)
    assert type2_skewness(pd.Series([10, 10, 10, 12, 13, 14, 15, 20, 30, 60])) == \
        pytest.approx(2.4000059854417843, abs=1e-12)
    assert type2_skewness(pd.Series([1.0, np.nan, 3.0])) == 0.0  # n<3


def test_iqr_outlier_count():
    s = pd.Series([1, 2, 3, 4, 5, 6, 7, 8, 100])  # Q1=3,Q3=7,IQR=4 → 上界 13 → 1 個
    assert iqr_outlier_count(s, k=1.5) == 1
    assert iqr_outlier_count(s, k=100) == 0
    assert iqr_outlier_count(pd.Series([1.0, 2.0]), k=1.5) == 0  # n<4


def test_build_health_check_structure_and_values():
    df = pd.DataFrame({
        "cont": [1.0, 2, 3, 4, 5, 6, 7, 8, 9, 10, 100, np.nan],
        "cat": pd.Series(["a", "a", "b", "b"] * 3, dtype=object),
    })
    schema = build_schema(df, {})
    hc = build_health_check(df, schema, outlier_k=1.5)
    row = dict(zip(hc["column"], hc.to_dict("records")))
    assert row["cont"]["missing"] == 1
    assert row["cont"]["missing_pct"] == pytest.approx(100 / 12, abs=0.1)
    assert row["cont"]["outliers"] == 1  # 100
    assert row["cont"]["skewness"] == pytest.approx(
        type2_skewness(df["cont"]), abs=1e-3)
    # 類別：只有缺值統計，離群值/偏態為空
    assert row["cat"]["missing"] == 0
    assert row["cat"]["outliers"] == "" or pd.isna(row["cat"]["outliers"])


def test_infer_type_numeric_low_cardinality_is_categorical():
    # 含缺值的數值欄位在 pandas 是 float64（np.nan），與 read_data 實際行為一致
    s = pd.Series([0.0, 1.0, 2.0, 3.0, np.nan, 1.0])
    assert s.dtype == np.float64
    assert infer_type("ph.ecog", s) == "categorical"


def test_infer_type_id_hint_requires_boundary():
    # 回歸：no$ 曾誤中 karno（ph.karno／pat.karno 被判 id，P2-03 健檢發現）
    vals = list(range(30, 100, 10))  # 7 個不重複值 → 連續
    s = pd.Series(vals + [np.nan])
    assert infer_type("ph.karno", s) == "continuous"
    assert infer_type("pat.karno", s) == "continuous"
    # 正向案例：id／patient_id／case_no／編號 欄
    for name in ("id", "patient_id", "case_no", "病歷編號"):
        assert infer_type(name, s) == "id"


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
