# SPDX-License-Identifier: MIT
# 階段 3 範例：birthwt 資料集的衍生變數（race／smoke 整數編碼轉可讀類別）。

import pandas as pd
from zstatlab.derive import register

_RACE_MAP = {1: "白人", 2: "黑人", 3: "其他"}


@register
def race_grp(df: pd.DataFrame) -> pd.Series:
    """race 整數編碼轉類別標籤（1＝白人、2＝黑人、3＝其他）。"""
    return df["race"].map(_RACE_MAP)


@register
def smoke_grp(df: pd.DataFrame) -> pd.Series:
    """懷孕期間吸菸（0＝否、1＝是）。"""
    return df["smoke"].map({0: "不吸菸", 1: "吸菸"})
