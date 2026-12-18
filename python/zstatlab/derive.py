# SPDX-License-Identifier: MIT
"""衍生變數登記與檢查（module_contracts 2.2）。

- `@register` 裝飾器登記「一個欄位一個函式」；函式名稱即新欄位名稱。
- `load_derive(path)` 載入使用者的 derive.py。
- `run_derive(df)` 逐函式執行並做 5 項檢查，任一不符即拋 DeriveError（訊息含函式名稱）：
  1. 回傳 pd.Series（或可轉為 Series 的一維陣列）
  2. 長度與輸入相同、索引一致
  3. 未修改輸入 df（前後雜湊比對）
  4. 名稱不與既有欄位重複
  5. 只讀取非衍生欄位（以「僅含原始欄位的資料表」執行；讀到衍生欄位會 KeyError）
"""
from __future__ import annotations

import importlib.util
import inspect
from pathlib import Path

import numpy as np
import pandas as pd

_REGISTRY: dict = {}


class DeriveError(Exception):
    """衍生變數檢查失敗。message 含函式名稱與繁中原因。"""


def register(fn):
    """裝飾器：登記衍生變數函式（函式名稱＝新欄位名稱）。"""
    _REGISTRY[fn.__name__] = fn
    return fn


def registered() -> dict:
    """目前登記的函式（名稱 → callable）。"""
    return dict(_REGISTRY)


def reset_registry() -> None:
    """清空登記（測試與重複載入用）。"""
    _REGISTRY.clear()


def load_derive(path: str | Path) -> dict:
    """從檔案載入 derive.py，回傳其登記的函式。檔案內的登記也會進入全域 registry。"""
    path = Path(path)
    if not path.exists():
        raise DeriveError(f"找不到衍生變數檔案：{path}")
    reset_registry()
    spec = importlib.util.spec_from_file_location("_zstatlab_derive", path)
    if spec is None or spec.loader is None:
        raise DeriveError(f"無法載入衍生變數檔案：{path}")
    module = importlib.util.module_from_spec(spec)
    try:
        spec.loader.exec_module(module)
    except Exception as e:  # noqa: BLE001 - 使用者程式碼的任何錯誤都要轉為繁中訊息
        raise DeriveError(f"載入 {path.name} 時發生錯誤：{e}") from e
    if not _REGISTRY:
        raise DeriveError(f"{path.name} 內沒有任何以 @register 登記的函式")
    return dict(_REGISTRY)


def _df_hash(df: pd.DataFrame) -> str:
    """資料表內容雜湊（值、形狀、欄位、索引）。"""
    import hashlib

    h = hashlib.sha256()
    h.update(str(df.shape).encode())
    h.update(str(list(df.columns)).encode())
    h.update(str(list(df.dtypes)).encode())
    h.update(pd.util.hash_pandas_object(df.reset_index(drop=True), index=False).values.tobytes())
    return h.hexdigest()


def _as_series(result, name: str, df: pd.DataFrame) -> pd.Series:
    """檢查 1＋2：可轉 Series、一維、長度與索引一致。"""
    if isinstance(result, pd.Series):
        s = result
    elif isinstance(result, (list, tuple, np.ndarray)):
        arr = np.asarray(result)
        if arr.ndim != 1:
            raise DeriveError(
                f"衍生變數「{name}」回傳了 {arr.ndim} 維陣列；必須是一維（pd.Series）"
            )
        s = pd.Series(arr)
    else:
        raise DeriveError(
            f"衍生變數「{name}」回傳了 {type(result).__name__}；必須是 pd.Series 或可轉為一維序列"
        )
    if len(s) != len(df):
        raise DeriveError(
            f"衍生變數「{name}」長度 {len(s)} 與資料列數 {len(df)} 不符"
        )
    if isinstance(s.index, pd.RangeIndex) and isinstance(df.index, pd.RangeIndex):
        if not s.index.equals(df.index):
            raise DeriveError(f"衍生變數「{name}」的索引與輸入資料不一致")
    return s


def run_derive(df: pd.DataFrame, funcs: dict | None = None) -> tuple[pd.DataFrame, list[str]]:
    """執行所有登記的衍生變數函式，回傳（含新欄位的資料表, 衍生欄位名稱清單）。

    每個函式都以「僅含原始欄位」的資料表執行（檢查 5：彼此不依賴）。
    """
    funcs = funcs if funcs is not None else dict(_REGISTRY)
    base_hash = _df_hash(df)
    original_columns = list(df.columns)
    out = df.copy()
    derived: list[str] = []
    for name, fn in funcs.items():
        # 檢查 4：名稱不與原始欄位重複（衍生欄位間重複由 registry 唯一性保證）
        if name in original_columns:
            raise DeriveError(
                f"衍生變數「{name}」與既有欄位名稱重複；請改用其他函式名稱"
            )
        # 檢查 5：以僅含原始欄位的資料表執行（df 此時尚未加入任何衍生欄位，
        # 讀取衍生欄位 → KeyError → DeriveError）
        try:
            result = fn(df)
        except DeriveError:
            raise
        except Exception as e:  # noqa: BLE001
            raise DeriveError(
                f"執行衍生變數「{name}」時失敗（函式只能讀取原始欄位，不可讀取其他衍生欄位）：{e}"
            ) from e
        s = _as_series(result, name, df)
        # 檢查 3：未修改輸入 df
        if _df_hash(df) != base_hash:
            raise DeriveError(
                f"衍生變數「{name}」修改了輸入資料表；函式不得改動 df（請回傳新欄位即可）"
            )
        out[name] = s.to_numpy()
        derived.append(name)
    return out, derived
