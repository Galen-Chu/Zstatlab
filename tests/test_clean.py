# SPDX-License-Identifier: MIT
"""P1-04 M4 清理與交接檔測試：順序、未定義寫法中止、清理紀錄、schema、lung 驗證。"""
import json
from pathlib import Path

import pandas as pd
import pytest
import yaml

from zstatlab.clean import CleanError, run as clean_run, write_handoff
from zstatlab.pipeline import execute
from zstatlab.profile import build_schema

REPO = Path(__file__).resolve().parents[1]
SPEC = REPO / "spec"


def base_cfg(**over) -> dict:
    cfg = {
        "project": {"title": "t", "language": "zh-TW", "seed": 2026},
        "data": {"path": "x.csv", "encoding": "auto", "id_column": None, "sensitive": []},
        "cleaning": {"recode": {}, "derive": None, "required": []},
        "handoff": {"format": "csv", "parquet_engine": "nanoparquet"},
        "statistics": {"chisq_yates": True, "alpha": 0.05},
        "variables": {},
        "modules": {"table_one": {"group": "g", "vars": ["x"]}},
    }
    cfg.update(over)
    return cfg


def dirty_df() -> pd.DataFrame:
    # 同一筆資料寫成 F 與 Female（僅寫法不同）→ 先統一寫法再去重才會抓到
    rows = [
        {"sex": "F", "g": "A", "x": 10.0},
        {"sex": "Female", "g": "A", "x": 10.0},
        {"sex": "m", "g": "B", "x": 20.0},
        {"sex": "M ", "g": "B", "x": 25.0},
        {"sex": "f", "g": "A", "x": None},
    ]
    return pd.DataFrame(rows)


def test_recode_before_dedupe_catches_duplicates():
    cfg = base_cfg()
    cfg["cleaning"]["recode"] = {"sex": {"f": "女", "female": "女", "m": "男", "male": "男"}}
    cfg["cleaning"]["required"] = ["x"]
    df, log = clean_run(dirty_df(), cfg)
    # 5 → recode 5 → dedupe 4（id1=id2 只差寫法）→ required 排除 x 缺值 → 3
    rows = dict(zip(log["step"], log["rows"]))
    assert rows["讀取原始資料"] == 5
    assert rows["統一類別寫法（sex）"] == 5
    assert rows["移除完全重複的列"] == 4
    assert len(df) == 3
    assert set(df["sex"]) == {"女", "男"}


def test_unknown_recode_value_aborts_and_lists():
    cfg = base_cfg()
    cfg["cleaning"]["recode"] = {"sex": {"m": "男", "male": "男"}}  # 沒定義 F
    with pytest.raises(CleanError, match="未定義的寫法.*f.*female"):
        clean_run(dirty_df(), cfg)


def test_missing_recode_column_aborts():
    cfg = base_cfg()
    cfg["cleaning"]["recode"] = {"nope": {"a": "b"}}
    with pytest.raises(CleanError, match="nope"):
        clean_run(dirty_df(), cfg)


def test_sensitive_columns_removed_with_log():
    cfg = base_cfg()
    cfg["data"]["sensitive"] = ["病歷號"]
    df = dirty_df()
    df["病歷號"] = ["A1", "A1", "A2", "A3", "A4"]
    out, log = clean_run(df, cfg)
    assert "病歷號" not in out.columns
    assert any(s.startswith("移除敏感欄位") for s in log["step"])


def test_sensitive_hash_option():
    import hashlib as _hl

    cfg = base_cfg()
    cfg["data"]["sensitive"] = ["病歷號"]
    cfg["data"]["sensitive_action"] = "hash"
    df = dirty_df()
    df["病歷號"] = ["A1", "A1", "A2", None, "A4"]
    out, log = clean_run(df, cfg)
    assert "病歷號" in out.columns  # 欄位保留但內容為雜湊
    assert out["病歷號"].iloc[0] == _hl.sha256(b"A1").hexdigest()[:12]
    assert out["病歷號"].iloc[0] == out["病歷號"].iloc[1]  # 同值同雜湊（可追蹤）
    assert out["病歷號"].iloc[0] != out["病歷號"].iloc[2]
    assert pd.isna(out["病歷號"].iloc[3])  # 缺值維持缺值
    assert not (out["病歷號"].astype(str) == "A1").any()  # 原值不出現
    assert any(s.startswith("敏感欄位已雜湊") for s in log["step"])


def test_sensitive_action_invalid_value_rejected():
    cfg = base_cfg()
    cfg["data"]["sensitive"] = ["病歷號"]
    cfg["data"]["sensitive_action"] = "encrypt"
    df = dirty_df()
    df["病歷號"] = ["A1"] * 5
    with pytest.raises(CleanError, match="remove 或 hash"):
        clean_run(df, cfg)


def test_required_missing_columns_aborts():
    cfg = base_cfg()
    cfg["cleaning"]["required"] = ["not_here"]
    with pytest.raises(CleanError, match="not_here"):
        clean_run(dirty_df(), cfg)


def test_derive_log_one_row_per_column(tmp_path):
    derive = tmp_path / "derive.py"
    derive.write_text(
        "from zstatlab.derive import register\n"
        "import pandas as pd\n"
        "@register\n"
        "def doubled(df):\n"
        "    return df['x'] * 2\n"
        "@register\n"
        "def flag(df):\n"
        "    return (df['g'] == 'A').astype(int)\n",
        encoding="utf-8",
    )
    cfg = base_cfg()
    cfg["cleaning"]["derive"] = str(derive)
    df, log = clean_run(dirty_df(), cfg)
    assert "doubled" in df.columns and "flag" in df.columns
    derive_rows = [s for s in log["step"] if s.startswith("衍生 ")]
    assert derive_rows == ["衍生 doubled", "衍生 flag"]


# ---- schema 型態判定（SA 第 6 節） ----
def test_schema_type_inference():
    df = pd.DataFrame(
        {
            "age": [60, 61, 62, 63, 64, 65, 66],  # 數值 nunique > 5 → continuous
            "ecog": [0, 1, 2, 1, 0, 2, 1],        # 數值 nunique ≤ 5 → categorical
            "sex": ["男", "女", "男", "女", "男", "女", "男"],  # 文字 → categorical
            "case_no": [1, 2, 3, 4, 5, 6, 7],     # 名稱含 no → id
            "uid": ["a", "b", "c", "d", "e", "f", "g"],  # 全唯一 → id
        }
    )
    schema = build_schema(df)
    t = {k: v["type"] for k, v in schema["columns"].items()}
    assert t == {"age": "continuous", "ecog": "categorical", "sex": "categorical", "case_no": "id", "uid": "id"}
    assert schema["columns"]["ecog"]["levels"] == ["0", "1", "2"]
    assert schema["columns"]["sex"]["levels"] == ["女", "男"]
    assert schema["row_count"] == 7


def test_schema_overrides():
    df = pd.DataFrame({"a": [1, 2, 3, 4, 5, 6, 7], "b": ["x", "y"] * 3 + ["x"]})
    schema = build_schema(df, {"a": {"type": "categorical", "label": "A 分組"}, "b": {"levels": ["y", "x"]}})
    assert schema["columns"]["a"]["type"] == "categorical"
    assert schema["columns"]["a"]["label"] == "A 分組"
    assert schema["columns"]["b"]["levels"] == ["y", "x"]


# ---- 交接檔寫出（CSV 與 Parquet） ----
def test_handoff_csv_and_parquet(tmp_path):
    df = dirty_df()
    cfg = base_cfg()
    cfg["cleaning"]["recode"] = {"sex": {"f": "女", "female": "女", "m": "男", "male": "男"}}
    clean_df, log = clean_run(df, cfg)
    schema = build_schema(clean_df, cfg["variables"])
    written = write_handoff(clean_df, schema, log, cfg, tmp_path)
    names = [Path(p).name for p in written]
    assert "analysis.csv" in names and "schema.json" in names
    assert "clean_log.csv" in names and "config.resolved.json" in names
    back = pd.read_csv(tmp_path / "analysis.csv")
    assert len(back) == len(clean_df)
    # 無索引欄：欄位數相同
    assert list(back.columns) == list(clean_df.columns)

    cfg2 = base_cfg()
    cfg2["handoff"] = {"format": "parquet", "parquet_engine": "nanoparquet"}
    written2 = write_handoff(clean_df, schema, log, cfg2, tmp_path / "pq")
    assert any(p.endswith("analysis.parquet") for p in written2)
    back2 = pd.read_parquet(tmp_path / "pq" / "analysis.parquet")
    pd.testing.assert_frame_equal(back2.reset_index(drop=True), clean_df.reset_index(drop=True))


# ---- lung 端到端（P1-04 完成標準） ----
def test_lung_cleaning_matches_reference(tmp_path):
    spec_cfg = yaml.safe_load((SPEC / "config.example.yml").read_text(encoding="utf-8"))
    spec_cfg["data"]["path"] = str(REPO / "prototype" / "data" / "raw" / "lung_raw.csv")
    spec_cfg["cleaning"]["derive"] = str(SPEC / "derive.example.py")
    cfg_path = tmp_path / "config.yml"
    cfg_path.write_text(yaml.safe_dump(spec_cfg, allow_unicode=True), encoding="utf-8")
    (tmp_path / "derive.py").write_text((SPEC / "derive.example.py").read_text(encoding="utf-8"), encoding="utf-8")
    spec_cfg["cleaning"]["derive"] = str(tmp_path / "derive.py")

    cfg_path.write_text(yaml.safe_dump(spec_cfg, allow_unicode=True), encoding="utf-8")
    written = execute(cfg_path, clean_dir=tmp_path / "clean")
    log = pd.read_csv(tmp_path / "clean" / "clean_log.csv")
    rows = dict(zip(log["step"], log["rows"]))
    assert rows["讀取原始資料"] == 230
    assert rows["統一類別寫法（sex）"] == 230
    assert rows["移除完全重複的列"] == 228
    assert rows["衍生 event"] == 228
    assert rows["排除關鍵欄位缺值者（time、status、sex、age、ph.ecog）"] == 227

    analysis = pd.read_csv(tmp_path / "clean" / "analysis.csv")
    assert len(analysis) == 227
    assert (analysis["sex"] == "女").sum() == 90
    assert (analysis["sex"] == "男").sum() == 137
    assert analysis["event"].sum() == 164

    schema = json.loads((tmp_path / "clean" / "schema.json").read_text(encoding="utf-8"))
    assert schema["row_count"] == 227
    assert schema["columns"]["sex"]["type"] == "categorical"

    # 健檢表（P2-03）：第五個交接檔；meal.cal 缺值多、age 為連續變數
    assert any(p.endswith("health_check.csv") for p in written)
    hc = pd.read_csv(tmp_path / "clean" / "health_check.csv")
    hc_idx = dict(zip(hc["column"], hc.index))
    assert set(hc["column"]) == set(schema["columns"])
    assert hc.loc[hc_idx["meal.cal"], "missing"] > 40
    age_row = hc.loc[hc_idx["age"]]
    assert age_row["type"] == "continuous"
    assert pd.notna(age_row["skewness"]) and abs(age_row["skewness"]) < 1
    # 類別欄位不計離群值／偏態（CSV 空字串 → NaN）
    assert pd.isna(hc.loc[hc_idx["sex"], "skewness"])
    assert schema["columns"]["sex"]["levels"] == ["女", "男"]
    assert schema["columns"]["ecog_grp"]["source"] == "derived"
    assert schema["columns"]["age"]["type"] == "continuous"
