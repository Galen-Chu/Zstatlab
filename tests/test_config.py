# SPDX-License-Identifier: MIT
"""P1-02 M1 設定載入測試：缺必填、型別錯、未知欄位、預設值套用、resolved 寫出。"""
from pathlib import Path

import pytest
import yaml

from zstatlab.config import ConfigError, load, write_resolved

SPEC = Path(__file__).resolve().parents[1] / "spec"
EXAMPLE = SPEC / "config.example.yml"


def minimal_cfg() -> dict:
    return {
        "project": {"title": "測試分析"},
        "data": {"path": "data/raw/x.csv"},
        "modules": {"table_one": {"group": "sex", "vars": ["age"]}},
    }


def write_cfg(tmp_path: Path, cfg: dict) -> Path:
    p = tmp_path / "config.yml"
    p.write_text(yaml.safe_dump(cfg, allow_unicode=True), encoding="utf-8")
    return p


def test_example_config_passes(tmp_path):
    cfg = load(EXAMPLE)
    assert cfg["project"]["title"] == "肺癌存活分析"
    assert cfg["modules"]["survival"]["time"] == "time_month"


def test_missing_required_shows_path(tmp_path):
    cfg = minimal_cfg()
    del cfg["modules"]
    with pytest.raises(ConfigError) as ei:
        load(write_cfg(tmp_path, cfg))
    assert "modules" in str(ei.value)


def test_missing_module_field_shows_nested_path(tmp_path):
    cfg = minimal_cfg()
    cfg["modules"]["table_one"].pop("vars")
    with pytest.raises(ConfigError) as ei:
        load(write_cfg(tmp_path, cfg))
    msg = str(ei.value)
    assert "modules.table_one" in msg
    assert "vars" in msg


def test_wrong_type_lists_index_in_path(tmp_path):
    cfg = minimal_cfg()
    cfg["modules"]["cox"] = {"covariates": ["age", 3, "sex"]}
    with pytest.raises(ConfigError) as ei:
        load(write_cfg(tmp_path, cfg))
    assert "covariates[1]" in str(ei.value)


def test_unknown_top_level_field(tmp_path):
    cfg = minimal_cfg()
    cfg["frobnicate"] = True
    with pytest.raises(ConfigError) as ei:
        load(write_cfg(tmp_path, cfg))
    assert "未知欄位" in str(ei.value)
    assert "frobnicate" in str(ei.value)


def test_defaults_applied(tmp_path):
    cfg = load(write_cfg(tmp_path, minimal_cfg()))
    # schema 預設值
    assert cfg["project"]["language"] == "zh-TW"
    assert cfg["project"]["seed"] == 2026
    assert cfg["cleaning"] == {"recode": {}, "derive": None, "required": []}
    assert cfg["handoff"]["format"] == "csv"
    assert cfg["handoff"]["parquet_engine"] == "nanoparquet"
    assert cfg["statistics"]["chisq_yates"] is True
    assert cfg["statistics"]["alpha"] == 0.05
    # 模組內預設
    assert cfg["modules"]["table_one"]["show_p"] is True
    assert cfg["modules"]["table_one"]["show_smd"] is True
    assert cfg["modules"]["table_one"]["tests"] == {}


def test_user_values_not_overridden(tmp_path):
    cfg = minimal_cfg()
    cfg["handoff"] = {"format": "parquet"}
    cfg["modules"]["table_one"]["show_p"] = False
    cfg = load(write_cfg(tmp_path, cfg))
    assert cfg["handoff"]["format"] == "parquet"
    assert cfg["handoff"]["parquet_engine"] == "nanoparquet"  # 未提供 → 預設
    assert cfg["modules"]["table_one"]["show_p"] is False


def test_error_message_is_traditional_chinese(tmp_path):
    cfg = minimal_cfg()
    cfg["project"]["seed"] = "not-a-number"
    with pytest.raises(ConfigError) as ei:
        load(write_cfg(tmp_path, cfg))
    assert "型別" in str(ei.value)


def test_missing_file(tmp_path):
    with pytest.raises(ConfigError, match="找不到設定檔"):
        load(tmp_path / "nope.yml")


def test_write_resolved_includes_meta(tmp_path):
    cfg = load(EXAMPLE)
    target = write_resolved(cfg, tmp_path / "clean")
    import json

    out = json.loads(Path(target).read_text(encoding="utf-8"))
    assert out["_meta"]["zstatlab_version"]
    assert out["_meta"]["resolved_at"]
    assert out["project"]["title"] == cfg["project"]["title"]
