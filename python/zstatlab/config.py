# SPDX-License-Identifier: MIT
"""M1 設定載入：讀取 config.yml、套用 schema 預設值、驗證、寫出 config.resolved.json。

- 驗證以 spec/config.schema.json 為唯一依據；預設值即 schema 中的 default。
- 錯誤訊息為繁體中文，列出每個錯誤的欄位路徑（例如 modules.cox.covariates[2]）與原因。
"""
from __future__ import annotations

import copy
import json
from datetime import datetime, timezone
from importlib import resources
from pathlib import Path

import jsonschema
import yaml

from . import __version__

SCHEMA_FILENAME = "config.schema.json"


class ConfigError(Exception):
    """設定檔驗證失敗。message 含逐項欄位路徑與繁中原因。"""


def _load_schema() -> dict:
    """從 spec/ 讀 schema（開發套件的規格位置）。"""
    spec_path = Path(__file__).resolve().parents[2] / "spec" / SCHEMA_FILENAME
    if spec_path.exists():
        return json.loads(spec_path.read_text(encoding="utf-8"))
    # 套件安裝後無 spec/ 目錄時的後備（目前不提供，明確失敗）
    raise ConfigError(f"找不到設定檔 schema：{SCHEMA_FILENAME}（預期位於 spec/）")


def _apply_defaults(instance: object, schema: dict) -> None:
    """遞迴套用 schema 中的 default（僅補缺，不覆蓋使用者設定）。"""
    if not isinstance(instance, dict) or schema.get("type") != "object":
        return
    props = schema.get("properties", {})
    addl = schema.get("additionalProperties")
    # 已存在（或以預設補上）的 properties：巢狀合併預設後繼續往下遞迴
    for key, sub in props.items():
        if not isinstance(sub, dict):
            continue
        if key not in instance:
            if "default" in sub:
                instance[key] = copy.deepcopy(sub["default"])
                if isinstance(instance[key], dict):
                    _apply_defaults(instance[key], sub)
            continue
        if isinstance(instance[key], dict) and isinstance(sub.get("default"), dict):
            for dk, dv in sub["default"].items():
                instance[key].setdefault(dk, copy.deepcopy(dv))
        _apply_defaults(instance[key], sub)
    # 開放式物件（variables.<欄位>、cleaning.recode.<欄位>）的每個值也套用其 schema
    if isinstance(addl, dict):
        for value in instance.values():
            _apply_defaults(value, addl)


def _format_path(path) -> str:
    parts = list(path)
    if not parts:
        return "（根）"
    out = str(parts[0])
    for p in parts[1:]:
        out += f"[{p}]" if isinstance(p, int) else f".{p}"
    return out


def _translate(error: jsonschema.ValidationError) -> str:
    """把常見的 schema 錯誤訊息轉為繁中；未涵蓋者保留原文。"""
    import re

    kw = error.validator
    msg = error.message
    value = error.validator_value
    if kw == "required":
        m = re.search(r"'(.+?)' is a required property", msg)
        return f"缺少必填欄位「{m.group(1)}」" if m else f"缺少必填欄位（{msg}）"
    if kw == "type":
        m = re.search(r"is not of type '(.+?)'", msg)
        return f"型別應為 {m.group(1)}" if m else f"型別錯誤（{msg}）"
    if kw == "enum":
        allowed = "、".join(str(v) for v in (value or []))
        return f"允許值僅為：{allowed}"
    if kw == "additionalProperties":
        m = re.search(r"'(.+?)' was unexpected", msg)
        extra = m.group(1) if m else "?"
        return f"未知欄位「{extra}」（規格未定義，請檢查拼寫）"
    if kw == "minItems":
        return f"至少需要 {value} 個項目"
    if kw == "minLength":
        return "不可為空字串"
    if kw in ("exclusiveMinimum", "exclusiveMaximum"):
        op = "大於" if kw == "exclusiveMinimum" else "小於"
        return f"必須{op} {value}"
    if kw == "minProperties":
        return f"至少需要 {value} 個屬性"
    return msg


def load(path: str | Path) -> dict:
    """讀取 YAML、套用預設值、以 schema 驗證；失敗時拋出 ConfigError。"""
    path = Path(path)
    if not path.exists():
        raise ConfigError(f"找不到設定檔：{path}")
    try:
        cfg = yaml.safe_load(path.read_text(encoding="utf-8"))
    except yaml.YAMLError as e:
        raise ConfigError(f"設定檔不是合法的 YAML：{e}") from e
    if not isinstance(cfg, dict):
        raise ConfigError("設定檔最上層必須是一個物件（mapping）")

    schema = _load_schema()
    _apply_defaults(cfg, schema)

    validator = jsonschema.Draft202012Validator(schema)
    errors = sorted(validator.iter_errors(cfg), key=lambda e: list(e.absolute_path))
    if errors:
        lines = [f"欄位 {_format_path(e.absolute_path)}：{_translate(e)}" for e in errors]
        raise ConfigError("設定檔驗證失敗，共 {} 項：\n  - {}".format(len(lines), "\n  - ".join(lines)))
    return cfg


def write_resolved(cfg: dict, out_dir: str | Path) -> str:
    """寫出 config.resolved.json（含 _meta），回傳檔案路徑。"""
    out_dir = Path(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    out = copy.deepcopy(cfg)
    out["_meta"] = {
        "zstatlab_version": __version__,
        "resolved_at": datetime.now(timezone.utc).astimezone().isoformat(timespec="seconds"),
    }
    target = out_dir / "config.resolved.json"
    target.write_text(json.dumps(out, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return str(target)
