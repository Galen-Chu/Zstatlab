# SPDX-License-Identifier: MIT
"""M2 資料匯入：CSV（UTF-8／Big5 自動偵測）與 Excel（.xlsx，指定工作表）。"""
from __future__ import annotations

from pathlib import Path

import pandas as pd


class IngestError(Exception):
    """資料匯入失敗（繁中訊息）。"""


def read_data(
    path: str | Path,
    encoding: str = "auto",
    sheet: str | int | None = None,
) -> tuple[pd.DataFrame, str]:
    """讀取原始資料，回傳（資料表, 實際使用的編碼或格式）。

    - CSV：encoding='auto' 時先嘗試 utf-8（含 BOM）、失敗改試 big5；
      亦可明確指定編碼。
    - Excel（.xlsx）：sheet 可為工作表名稱或序號；省略時用第一張工作表。
      不支援舊版 .xls（請先另存為 .xlsx 或 CSV）。
    """
    path = Path(path)
    if not path.exists():
        raise IngestError(f"找不到資料檔：{path}")
    suffix = path.suffix.lower()

    if suffix in (".xlsx", ".xls"):
        if suffix == ".xls":
            raise IngestError("不支援舊版 .xls 格式；請另存為 .xlsx 或 CSV 後再匯入")
        try:
            df = pd.read_excel(path, sheet_name=sheet if sheet is not None else 0,
                               engine="openpyxl")
        except ValueError as e:  # 工作表名稱不存在
            raise IngestError(
                f"在 {path.name} 找不到工作表：{sheet}；可用工作表見原檔") from e
        return df, "xlsx"

    if suffix != ".csv":
        raise IngestError(f"不支援的檔案格式：{suffix}（支援 CSV 與 .xlsx）")
    if sheet is not None:
        raise IngestError("sheet 僅適用於 Excel（.xlsx）；CSV 請移除 data.sheet 設定")

    candidates = ["utf-8-sig", "big5"] if encoding == "auto" else [encoding]
    last_err: Exception | None = None
    for enc in candidates:
        try:
            df = pd.read_csv(path, encoding=enc)
            return df, enc
        except UnicodeDecodeError as e:  # 換下一個編碼
            last_err = e
    raise IngestError(
        f"無法以 {'、'.join(candidates)} 解碼 {path.name}；"
        "請確認檔案編碼（data.encoding 可設 utf-8 或 big5）") from last_err
