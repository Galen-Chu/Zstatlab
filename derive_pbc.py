# SPDX-License-Identifier: MIT
# 關卡 2 範例：pbc 資料集的衍生變數（只改設定檔與本檔即可分析新資料）。

import pandas as pd
from zstatlab.derive import register


@register
def event(df: pd.DataFrame) -> pd.Series:
    """status 2＝死亡（0/1）；設限與移植為 0。"""
    return (df["status"] == 2).astype(int)


@register
def death_1y(df: pd.DataFrame) -> pd.Series:
    """一年內死亡（0/1）；一年前即設限者為缺值（ROC 固定時間點用）。"""
    out = pd.Series(pd.NA, index=df.index, dtype="Int64")
    out[(df["time"] > 365)] = 0
    out[(df["status"] == 2) & (df["time"] <= 365)] = 1
    return out
