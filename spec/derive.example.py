# SPDX-License-Identifier: MIT
"""衍生變數函式範例（對應 SA 第 7 節）。

規則：每個函式產生一個新欄位，函式名稱即欄位名稱；只讀取非衍生欄位，函式彼此不依賴。
"""
import numpy as np
import pandas as pd
from zstatlab.derive import register

@register
def event(df: pd.DataFrame) -> pd.Series:
    return (df["status"] == 2).astype(int)

@register
def time_month(df: pd.DataFrame) -> pd.Series:
    return df["time"] / 30.4375

@register
def ecog_grp(df: pd.DataFrame) -> pd.Series:
    return pd.cut(df["ph.ecog"], bins=[-np.inf, 0.5, 1.5, np.inf],
                  labels=["0", "1", "≥2"])

@register
def death_1y(df: pd.DataFrame) -> pd.Series:
    # 一年內死亡（ROC 用）；一年前即設限者為缺值
    out = pd.Series(pd.NA, index=df.index, dtype="Int64")
    out[(df["status"] == 2) & (df["time"] <= 365)] = 1
    out[df["time"] > 365] = 0
    return out
