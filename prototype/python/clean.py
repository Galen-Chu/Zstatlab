"""資料清理（Python 端）

把原始 CSV 整理成分析用的乾淨資料表，並回傳每一步的清理紀錄，
讓報告可以顯示「原始資料 → 分析資料」之間發生了什麼事。

換資料時，通常只需要改 RECODE 與 derive() 兩處。
"""
from __future__ import annotations

import pandas as pd

# 類別欄位的對照表：左邊是原始資料可能出現的寫法（先轉小寫、去空白），右邊是統一後的值
RECODE = {
    "sex": {"m": "男", "male": "男", "1": "男", "f": "女", "female": "女", "2": "女"},
}


def derive(df: pd.DataFrame) -> pd.DataFrame:
    """衍生分析用變數（依資料集客製）。"""
    out = df.copy()
    # 存活結果：原始 status 1=設限、2=死亡 → event 0/1
    out["event"] = (out["status"] == 2).astype(int)
    out["time_month"] = out["time"] / 30.4375
    # ECOG 體能狀態分組：0、1、≥2
    out["ecog_grp"] = pd.cut(
        out["ph.ecog"], bins=[-0.5, 0.5, 1.5, 10], labels=["0", "1", "≥2"]
    ).astype("string")
    # 一年內死亡（用於 ROC）：一年前就設限者無法判定，設為缺值
    out["death_1y"] = pd.NA
    out.loc[(out["event"] == 1) & (out["time"] <= 365), "death_1y"] = 1
    out.loc[out["time"] > 365, "death_1y"] = 0
    out["death_1y"] = out["death_1y"].astype("Int64")
    return out


def clean(path: str, required: list[str]) -> tuple[pd.DataFrame, pd.DataFrame]:
    """讀取並清理資料。

    Parameters
    ----------
    path : 原始 CSV 路徑
    required : 分析時不可缺值的欄位（缺值的列會被排除）

    Returns
    -------
    (乾淨資料, 清理紀錄表)
    """
    log: list[dict] = []

    def note(step: str, df: pd.DataFrame) -> None:
        log.append({"步驟": step, "列數": len(df)})

    df = pd.read_csv(path)
    note("讀取原始資料", df)

    # 注意順序：先統一寫法再去重複。否則同一筆資料若寫成 "F" 與 "Female"，會被當成兩筆而漏抓
    for col, mapping in RECODE.items():
        raw = df[col].astype(str).str.strip().str.lower()
        unknown = sorted(set(raw) - set(mapping))
        if unknown:
            raise ValueError(f"欄位 {col} 有未定義的寫法：{unknown}，請補進 RECODE")
        df[col] = raw.map(mapping)
    note("統一類別寫法（" + "、".join(RECODE) + "）", df)

    df = df.drop_duplicates()
    note("移除完全重複的列", df)

    df = derive(df)
    note("衍生分析變數", df)

    df = df.dropna(subset=required)
    note("排除關鍵欄位缺值者（" + "、".join(required) + "）", df)

    return df.reset_index(drop=True), pd.DataFrame(log)


if __name__ == "__main__":  # 單獨執行時做快速檢查
    d, lg = clean("data/raw/lung_raw.csv", ["time", "status", "sex", "age", "ph.ecog"])
    print(lg.to_string(index=False))
    print(d.head())
