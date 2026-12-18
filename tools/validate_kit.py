# SPDX-License-Identifier: MIT
"""驗證 dev kit 本身的一致性。

1. spec/config.example.yml 通過 spec/config.schema.json 驗證
2. spec/test_selection_rules.yaml、spec/reference_values.yaml 可正確解析
3. 以最小參考實作跑一次清理流程（統一寫法 → 去重 → derive → 排除缺值），
   結果須與 spec/reference_values.yaml 的清理紀錄與人數一致

這不是正式實作，只是可執行的規格示範。用法：
    python tools/validate_kit.py
需要：pandas、numpy、pyyaml、jsonschema
"""
from __future__ import annotations

import importlib.util
import json
import sys
import types
from pathlib import Path

import pandas as pd
import yaml
from jsonschema import Draft202012Validator

ROOT = Path(__file__).resolve().parents[1]
SPEC = ROOT / "spec"


def check(cond: bool, msg: str) -> None:
    print(("  通過  " if cond else "  失敗  ") + msg)
    if not cond:
        check.failed = True  # type: ignore[attr-defined]


check.failed = False  # type: ignore[attr-defined]


def load_derive(path: Path) -> dict:
    """提供最小的 zstatlab.derive.register，載入 derive.py 並回傳登記的函式。"""
    registry: dict = {}

    def register(fn):
        registry[fn.__name__] = fn
        return fn

    pkg = types.ModuleType("zstatlab")
    mod = types.ModuleType("zstatlab.derive")
    mod.register = register
    sys.modules["zstatlab"] = pkg
    sys.modules["zstatlab.derive"] = mod
    spec = importlib.util.spec_from_file_location("user_derive", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)  # type: ignore[union-attr]
    return registry


def reference_clean(cfg: dict, derive_fns: dict) -> tuple[pd.DataFrame, list[int]]:
    rows = []
    df = pd.read_csv(ROOT / cfg["data"]["path"])
    rows.append(len(df))
    for col, mapping in cfg["cleaning"]["recode"].items():
        raw = df[col].astype(str).str.strip().str.lower()
        unknown = set(raw) - set(mapping)
        if unknown:
            raise ValueError(f"欄位 {col} 有未定義的寫法：{sorted(unknown)}")
        df[col] = raw.map(mapping)
    rows.append(len(df))
    df = df.drop_duplicates().reset_index(drop=True)
    rows.append(len(df))
    before = pd.util.hash_pandas_object(df, index=True).sum()
    new_cols = {}
    for name, fn in derive_fns.items():
        if name in df.columns:
            raise ValueError(f"衍生欄位 {name} 與既有欄位重複")
        out = fn(df)
        if len(out) != len(df):
            raise ValueError(f"衍生函式 {name} 回傳的列數不符")
        new_cols[name] = out
    if pd.util.hash_pandas_object(df, index=True).sum() != before:
        raise ValueError("衍生函式修改了輸入資料")
    df = df.assign(**new_cols)
    rows.append(len(df))
    df = df.dropna(subset=cfg["cleaning"]["required"]).reset_index(drop=True)
    rows.append(len(df))
    return df, rows


def main() -> int:
    print("1. 設定檔 schema 驗證")
    schema = json.loads((SPEC / "config.schema.json").read_text(encoding="utf-8"))
    Draft202012Validator.check_schema(schema)
    cfg = yaml.safe_load((SPEC / "config.example.yml").read_text(encoding="utf-8"))
    errors = sorted(Draft202012Validator(schema).iter_errors(cfg), key=lambda e: list(e.path))
    for e in errors:
        print("     ", "/".join(map(str, e.path)), e.message)
    check(not errors, "config.example.yml 符合 config.schema.json")

    print("2. 規則集與參考值檔案")
    rules = yaml.safe_load((SPEC / "test_selection_rules.yaml").read_text(encoding="utf-8"))
    check({"C1", "C2V", "C2", "C3", "C4"} == {r["id"] for r in rules["continuous"]},
          "連續變數規則 C1–C4 齊全（含 2026-12-18 D2 決策新增的 C2V）")
    ref = yaml.safe_load((SPEC / "reference_values.yaml").read_text(encoding="utf-8"))["lung"]
    check(True, "reference_values.yaml 可解析")

    print("3. 參考清理流程（lung）")
    derive_fns = load_derive(SPEC / "derive.example.py")
    check(set(derive_fns) == {"event", "time_month", "ecog_grp", "death_1y"}, "derive.example.py 登記 4 個函式")
    df, rows = reference_clean(cfg, derive_fns)
    expected = list(ref["cleaning_log"].values())
    check(rows == expected, f"清理紀錄列數 {rows} = 預期 {expected}")
    check(len(df) == ref["counts"]["n"], f"分析人數 {len(df)} = {ref['counts']['n']}")
    check(int((df["sex"] == "女").sum()) == ref["counts"]["female"], "女性人數 = 90")
    check(int(df["event"].sum()) == ref["counts"]["events"], "事件數 = 164")
    roc_n = int(df["death_1y"].notna().sum() - df.loc[df["death_1y"].notna(), "ph.karno"].isna().sum())
    check(roc_n == ref["roc"]["n"], f"ROC 分析人數 {roc_n} = {ref['roc']['n']}")

    print("\n結果：" + ("有項目失敗" if check.failed else "全部通過"))  # type: ignore[attr-defined]
    return 1 if check.failed else 0  # type: ignore[attr-defined]


if __name__ == "__main__":
    sys.exit(main())
