# SPDX-License-Identifier: MIT
"""P4-06 Shiny for Python 橋接測試：meta／table1／km（R 可用時），快取命中與兩版一致抽樣。"""

import json
import subprocess
import sys
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(REPO / "apps" / "shiny_py"))
import bridge  # noqa: E402


def _r_available() -> bool:
    """Rscript＋zstatlab 套件皆可用（與 test_e2e 相同準則）。"""
    try:
        rscript = bridge.find_rscript()
    except RuntimeError:
        return False
    proc = subprocess.run(
        [rscript, "-e", "cat(requireNamespace('zstatlab', quietly = TRUE))"],
        capture_output=True, text=True, encoding="utf-8", errors="replace",
        cwd=str(REPO),
    )
    return "TRUE" in proc.stdout


@pytest.fixture(scope="module")
def handoff_ok():
    if not (REPO / "data" / "clean" / "analysis.csv").exists():
        pytest.skip("data/clean 不存在（尚未執行步驟 1）")
    if not _r_available():
        pytest.skip("環境無 Rscript＋zstatlab（CI 的 R 階段或本地驗證）")
    return True


def test_meta(handoff_ok):
    m = bridge.meta("data/clean")
    assert m["n"] > 0
    assert m["factor_cols"]
    assert m["numeric_cols"]
    assert isinstance(m["km_available"], bool)


def test_table1_and_cache(handoff_ok):
    m = bridge.meta("data/clean")
    group = m["factor_cols"][0]
    var = m["numeric_cols"][0]
    r = bridge.table1("data/clean", group, [var])
    assert r["rows"]
    assert "檢定" in r["columns"]
    before = bridge.cache_size()
    r2 = bridge.table1("data/clean", group, [var])   # 相同參數 → 快取
    assert bridge.cache_size() == before
    assert r2["rows"] == r["rows"]


def test_km_png(handoff_ok):
    m = bridge.meta("data/clean")
    if not m["km_available"]:
        pytest.skip("此資料未設定存活模組或未安裝 zstatlab.km")
    png = bridge.km_png("data/clean", None)
    assert Path(png).stat().st_size > 10_000   # 非空白圖


def test_consistency_with_r_version(handoff_ok):
    """兩版一致（抽樣）：Python 橋接的 Table 1 與直接 R 呼叫列數相同。"""
    m = bridge.meta("data/clean")
    group = m["factor_cols"][0]
    var = m["numeric_cols"][0]
    r = bridge.table1("data/clean", group, [var])
    rscript = bridge.find_rscript()
    code = (
        "suppressPackageStartupMessages(library(zstatlab));"
        f"ho <- zs_read_handoff('data/clean');"
        f"res <- zs_table_one(ho$data, list(group='{group}', vars='{var}',"
        "paired=FALSE, pair_id=NULL, show_p=TRUE, show_smd=FALSE,"
        "tests=list(), chisq_yates=TRUE, seed=2026L));"
        "cat(nrow(res$tables$table_one))"
    )
    proc = subprocess.run([rscript, "-e", code], cwd=str(REPO),
                          capture_output=True, text=True, encoding="utf-8",
                          errors="replace")
    import re

    m_rows = re.findall(r"\d+", proc.stdout)
    assert m_rows and int(m_rows[-1]) == len(r["rows"])   # renv 橫幅不影響取值
