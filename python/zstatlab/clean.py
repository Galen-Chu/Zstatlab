# SPDX-License-Identifier: MIT
"""M4 資料清理與交接檔（module_contracts 2.3／3）。

清理順序（固定，順序錯誤曾造成人數多算 1 人）：
統一寫法 → 去重複 → 執行 derive.py → 敏感欄位處理 → 排除關鍵欄位缺值。
"""
from __future__ import annotations

import hashlib
from pathlib import Path

import pandas as pd

from .derive import load_derive, run_derive


class CleanError(Exception):
    """清理失敗（繁中訊息）。未定義的類別寫法會中止並列出。"""


def _norm_token(v) -> str:
    """寫法正規化：去頭尾空白、轉小寫；整數值浮點字串（"1.0"）轉為 "1"。"""
    s = str(v).strip().lower()
    if s.endswith(".0"):
        try:
            f = float(s)
            if f.is_integer():
                return str(int(f))
        except ValueError:
            pass
    return s


def _recode(df: pd.DataFrame, recode: dict) -> pd.DataFrame:
    """統一類別寫法：比對前先去頭尾空白、轉小寫；未定義的寫法中止並列出。"""
    df = df.copy()
    for col, mapping in recode.items():
        if col not in df.columns:
            raise CleanError(f"清理設定 recode 指定的欄位不存在：{col}")
        normalized = {_norm_token(k): v for k, v in mapping.items()}
        raw = df[col].astype(str).str.strip().str.lower()
        raw = raw.map(_norm_token)
        # 缺值（NaN）會被 astype(str) 轉成 "nan"，不參與對照
        unknown = sorted(set(raw[df[col].notna()]) - set(normalized))
        if unknown:
            raise CleanError(
                f"欄位「{col}」有未定義的寫法：{('、'.join(unknown))}；"
                f"請補進設定檔 cleaning.recode.{col}，不可默默轉成缺值"
            )
        df[col] = raw.map(normalized)
    return df


def run(df: pd.DataFrame, cfg: dict) -> tuple[pd.DataFrame, pd.DataFrame]:
    """執行清理流程，回傳（分析資料表, 清理紀錄 DataFrame）。

    cfg 為 config.resolved 後的完整設定（至少含 cleaning、variables、handoff）。
    """
    log: list[dict] = []

    def note(step: str, frame: pd.DataFrame) -> None:
        log.append({"step": step, "rows": len(frame)})

    cleaning = cfg.get("cleaning", {})
    note("讀取原始資料", df)

    # 1) 統一寫法（先於去重：同一筆寫成 F 與 Female 才抓得到重複）
    recode_cols = list(cleaning.get("recode", {}).keys())
    df = _recode(df, cleaning.get("recode", {}))
    note("統一類別寫法（" + "、".join(recode_cols) + "）" if recode_cols else "統一類別寫法（無）", df)

    # 2) 去重複
    df = df.drop_duplicates().reset_index(drop=True)
    note("移除完全重複的列", df)

    # 3) 衍生變數（每個欄位各一列紀錄）
    derive_path = cleaning.get("derive")
    if derive_path:
        funcs = load_derive(derive_path)
        df, derived_names = run_derive(df, funcs)
        for name in derived_names:
            note(f"衍生 {name}", df)

    # 4) 敏感欄位：移除或雜湊（data.sensitive_action，2026-12-18 D1 決策）
    sensitive = cfg.get("data", {}).get("sensitive", [])
    action = cfg.get("data", {}).get("sensitive_action", "remove") or "remove"
    if sensitive:
        missing = [c for c in sensitive if c not in df.columns]
        if missing:
            raise CleanError(f"data.sensitive 指定的欄位不存在：{'、'.join(missing)}")
        if action == "hash":
            for c in sensitive:
                df[c] = df[c].map(
                    lambda v: pd.NA if pd.isna(v)
                    else hashlib.sha256(str(v).encode("utf-8")).hexdigest()[:12]
                )
            note("敏感欄位已雜湊（" + "、".join(sensitive) + "，SHA-256 前 12 碼）", df)
        elif action == "remove":
            df = df.drop(columns=sensitive)
            note("移除敏感欄位（" + "、".join(sensitive) + "）", df)
        else:
            raise CleanError(
                f"data.sensitive_action 須為 remove 或 hash，目前為：{action}")

    # 5) 排除關鍵欄位缺值
    required = cleaning.get("required", [])
    if required:
        absent = [c for c in required if c not in df.columns]
        if absent:
            raise CleanError(f"cleaning.required 指定的欄位不存在：{'、'.join(absent)}")
        df = df.dropna(subset=required).reset_index(drop=True)
        note("排除關鍵欄位缺值者（" + "、".join(required) + "）", df)

    return df, pd.DataFrame(log)


def write_handoff(df: pd.DataFrame, schema: dict, log_df: pd.DataFrame, cfg: dict, out_dir: str | Path, health: "pd.DataFrame | None" = None) -> list[str]:
    """寫出交接檔到 data/clean/，回傳檔案路徑清單。

    - analysis.csv（預設）或 analysis.parquet（handoff.format）
    - schema.json、clean_log.csv；config.resolved.json 由 config.write_resolved 寫出
    - health_check.csv（健檢表，階段 2 起；health=None 時不寫）
    """
    from .config import write_resolved

    out_dir = Path(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    fmt = cfg.get("handoff", {}).get("format", "csv")
    written: list[str] = []
    if fmt == "csv":
        target = out_dir / "analysis.csv"
        # UTF-8、無索引欄、缺值為空字串（CSV 預設行為）、日期由 pandas 寫為 ISO 8601
        df.to_csv(target, index=False, encoding="utf-8")
        written.append(str(target))
    elif fmt == "parquet":
        target = out_dir / "analysis.parquet"
        try:
            import pyarrow  # noqa: F401

            df.to_parquet(target, index=False)
        except ImportError as e:
            raise CleanError(
                "handoff.format = parquet 需要額外安裝 pyarrow（uv add pyarrow）"
            ) from e
        written.append(str(target))
    else:
        raise CleanError(f"不支援的交接格式：{fmt}")

    schema_path = out_dir / "schema.json"
    schema_path.write_text(
        __import__("json").dumps(schema, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    written.append(str(schema_path))

    log_path = out_dir / "clean_log.csv"
    log_df.to_csv(log_path, index=False, encoding="utf-8")
    written.append(str(log_path))

    if health is not None:
        health_path = out_dir / "health_check.csv"
        health.to_csv(health_path, index=False, encoding="utf-8")
        written.append(str(health_path))

    written.append(write_resolved(cfg, out_dir))
    return written
