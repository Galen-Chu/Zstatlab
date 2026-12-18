# SPDX-License-Identifier: MIT
"""P1-03 derive 登記與 5 項檢查測試（每項檢查都有會失敗的案例）。"""
from pathlib import Path

import numpy as np
import pandas as pd
import pytest

from zstatlab import derive as D
from zstatlab.derive import DeriveError, load_derive, register, reset_registry, run_derive

SPEC = Path(__file__).resolve().parents[1] / "spec"


@pytest.fixture()
def df() -> pd.DataFrame:
    return pd.DataFrame(
        {
            "status": [1, 2, 2, 1, 2],
            "time": [100, 200, 400, 700, 50],
            "ph.ecog": [0, 1, 2, 1, 0],
        }
    )


@pytest.fixture(autouse=True)
def _clean_registry():
    reset_registry()
    yield
    reset_registry()


def test_register_and_run_simple(df):
    @register
    def double_time(d):
        return d["time"] * 2

    out, names = run_derive(df)
    assert names == ["double_time"]
    assert list(out.columns) == ["status", "time", "ph.ecog", "double_time"]
    assert out["double_time"].tolist() == [200, 400, 800, 1400, 100]


def test_spec_example_loads_and_runs():
    funcs = load_derive(SPEC / "derive.example.py")
    assert set(funcs) == {"event", "time_month", "ecog_grp", "death_1y"}
    df = pd.DataFrame(
        {
            "status": [1, 2, 2, 1, 2],
            "time": [306, 455, 1010, 700, 50],
            "ph.ecog": [1, 0, 0, 1, 2],
        }
    )
    out, names = run_derive(df, funcs)
    assert names == ["event", "time_month", "ecog_grp", "death_1y"]
    assert out["event"].tolist() == [0, 1, 1, 0, 1]
    assert out["ecog_grp"].tolist() == ["1", "0", "0", "1", "≥2"]
    # 一年內死亡 → 1；一年後仍活 → 0；一年前即設限 → 缺值
    assert out.loc[4, "death_1y"] == 1
    assert out.loc[2, "death_1y"] == 0  # time=1010 > 365
    assert pd.isna(out.loc[0, "death_1y"])  # time=306 設限


# ---- 檢查 1：回傳必須可轉為一維 Series ----
def test_check1_rejects_2d_array(df):
    @register
    def bad(d):
        return np.zeros((len(d), 2))

    with pytest.raises(DeriveError, match="bad.*一維"):
        run_derive(df)


def test_check1_accepts_plain_list(df):
    @register
    def flag(d):
        return [1] * len(d)

    out, _ = run_derive(df)
    assert out["flag"].tolist() == [1] * 5


# ---- 檢查 2：長度與索引一致 ----
def test_check2_wrong_length(df):
    @register
    def short(d):
        return d["time"][:-1]

    with pytest.raises(DeriveError, match="short.*長度"):
        run_derive(df)


def test_check2_mismatched_index(df):
    @register
    def shifted(d):
        return pd.Series(d["time"].to_numpy(), index=range(1, len(d) + 1))

    with pytest.raises(DeriveError, match="shifted.*索引"):
        run_derive(df)


# ---- 檢查 3：不得修改輸入 df ----
def test_check3_mutates_input(df):
    @register
    def evil(d):
        d["time"] = 0  # 就地修改
        return d["status"]

    with pytest.raises(DeriveError, match="evil.*修改"):
        run_derive(df)


# ---- 檢查 4：名稱不與既有欄位重複 ----
def test_check4_name_collision(df):
    @register
    def time(d):  # 與原始欄位同名
        return d["time"]

    with pytest.raises(DeriveError, match="time.*重複"):
        run_derive(df)


# ---- 檢查 5：只能讀取非衍生欄位 ----
def test_check5_reads_derived_column(df):
    @register
    def first_col(d):
        return d["status"]

    @register
    def depends_on_first(d):
        return d["first_col"] * 2  # 讀取其他衍生欄位 → KeyError → DeriveError

    with pytest.raises(DeriveError, match="depends_on_first"):
        out, _ = run_derive(df)
        assert out is not None


def test_load_derive_missing_file():
    with pytest.raises(DeriveError, match="找不到"):
        load_derive(SPEC / "no_such_derive.py")


def test_load_derive_no_registered_functions(tmp_path):
    p = tmp_path / "empty.py"
    p.write_text("x = 1\n", encoding="utf-8")
    with pytest.raises(DeriveError, match="沒有任何"):
        load_derive(p)
