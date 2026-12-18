# SPDX-License-Identifier: MIT
"""M2 資料匯入（階段 1 範圍：CSV；Excel 與完整編碼偵測於階段 2 補齊）。"""
from __future__ import annotations

from pathlib import Path

import pandas as pd


class IngestError(Exception):
    """資料匯入失敗（繁中訊息）。"""


def read_data(path: str | Path, encoding: str = "auto", sheet: str | int | None = None) -> tuple[pd.DataFrame, str]:
    """讀取 CSV（UTF-8 優先，Big5 後補），回傳（資料表, 實際使用的編碼）。

    - encoding='auto'：先嘗試 utf-8（含 BOM），失敗則嘗試 big5。
    - sheet 僅 Excel 使用（階段 2 實作）；目前傳入 .xlsx 會明確报错。
    """
    path = Path(path)
    if not path.exists():
        raise IngestError(f"找不到資料檔：{path}")
    suffix = path.suffix.lower()
    if suffix in (".xlsx", ".xls"):
        raise IngestError("Excel 匯入將於階段 2 實作；請先將資料另存為 CSV")
    if suffix != ".csv":
        raise IngestError(f"不支援的檔案格式：{suffix}（階段 1 僅支援 CSV）")

    candidates = ["utf-8-sig", "big5"] if encoding == "auto" else [encoding]
    last_err: Exception | None = None
    for enc in candidates:
        try:
            df = pd.read_csv(path, encoding=enc)
            return df, enc
        except UnicodeDecodeError as e:  # 換下一個編碼
            last_err = e
    raise IngestError(f"無法以 {'、'.join(candidates)} 解碼 {path.name}；請確認檔案編碼") from last_err
