# SPDX-License-Identifier: MIT
"""P4-06 Shiny for Python 橋接層（FR-14，SA §11 已決：以 Rscript 呼叫 R 分析模組並快取）。

同一份分析程式（R 套件 zstatlab）透過 apps/shiny_py/bridge.R 子程序執行，
結果以 UTF-8 JSON／PNG 檔案交接；相同參數直接使用快取，不重複執行 R。
"""

from __future__ import annotations

import json
import os
import shutil
import subprocess
import tempfile
from pathlib import Path
from typing import Any

REPO = Path(__file__).resolve().parents[2]
BRIDGE_R = Path(__file__).resolve().parent / "bridge.R"

_cache: dict[tuple, Any] = {}


def find_rscript() -> str:
    """定位 Rscript（PATH → Windows 常見路徑）。"""
    hit = shutil.which("Rscript")
    if hit:
        return hit
    for cand in (
        r"C:\Program Files\R\R-4.6.2\bin\x64\Rscript.exe",
        r"C:\Program Files\R\R-4.6.2\bin\Rscript.exe",
        r"C:\Program Files\R\R-4.5.1\bin\x64\Rscript.exe",
    ):
        if Path(cand).exists():
            return cand
    raise RuntimeError("找不到 Rscript（安裝 R 或加入 PATH）")


def _run_r(mode: str, *args: str) -> Path:
    """執行 bridge.R，回傳結果檔案路徑（UTF-8 JSON／PNG）。"""
    out = Path(tempfile.gettempdir()) / f"zstatlab_bridge_{mode}_{os.getpid()}_{len(_cache)}.json"
    if mode == "km":
        out = out.with_suffix(".png")
    # bridge.R 參數序：mode <clean_dir> <out_path> <其餘模式參數>
    clean_dir, rest = args[0], args[1:]
    cmd = [find_rscript(), str(BRIDGE_R), mode, clean_dir, str(out), *rest]
    proc = subprocess.run(
        cmd, cwd=str(REPO), capture_output=True, text=True,
        encoding="utf-8", errors="replace", timeout=300,
        env={**os.environ, "PYTHONUTF8": "1"},
    )
    if proc.returncode != 0 or not out.exists():
        raise RuntimeError(f"R 橋接失敗（{mode}）：{proc.stderr.strip()[-800:]}")
    return out


def meta(clean_dir: str = "data/clean") -> dict:
    """資料概況（欄位型態、KM 可用性、標題）；以 clean_dir 為快取鍵。"""
    key = ("meta", str(Path(clean_dir).resolve()))
    if key not in _cache:
        path = _run_r("meta", clean_dir)
        _cache[key] = json.loads(path.read_text(encoding="utf-8"))
    return _cache[key]


def table1(clean_dir: str, group: str, vars_: list[str],
           show_p: bool = True, show_smd: bool = True) -> dict:
    """Table 1（zs_table_one）；相同參數使用快取（§11：呼叫 R 並快取結果）。"""
    key = ("table1", clean_dir, group, tuple(vars_), show_p, show_smd)
    if key not in _cache:
        path = _run_r(
            "table1", clean_dir, group, "|".join(vars_),
            "1" if show_p else "0", "1" if show_smd else "0", "",
        )
        _cache[key] = json.loads(path.read_text(encoding="utf-8"))
    return _cache[key]


def km_png(clean_dir: str, group: str | None, width: int = 760, height: int = 520) -> str:
    """KM 曲線 PNG 路徑；相同分組使用快取。"""
    key = ("km", clean_dir, group or "", width, height)
    if key not in _cache:
        path = _run_r("km", clean_dir, group or "", str(width), str(height))
        _cache[key] = str(path)
    return _cache[key]


def cache_size() -> int:
    """快取項目數（測試用）。"""
    return len(_cache)
