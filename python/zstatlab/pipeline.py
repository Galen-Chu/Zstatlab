# SPDX-License-Identifier: MIT
"""步驟 1 執行入口：python -m zstatlab.pipeline --config config.yml

流程：M1 設定載入 → M2 讀資料 → M4 清理 → 產出 data/clean/ 交接檔
（config.resolved.json、analysis.csv/.parquet、clean_log.csv、schema.json）。
任一步失敗即中止並以繁中訊息回報（結束碼對應 run.py 的 1／2）。
"""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

from .clean import CleanError, run as clean_run, write_handoff
from .config import ConfigError, load
from .derive import DeriveError
from .ingest import IngestError, read_data
from .profile import build_health_check, build_schema, normalize_integral_floats

CLEAN_DIR = Path("data/clean")
RULES_PATH = "spec/test_selection_rules.yaml"


def _find_rules_path() -> str:
    """規則集路徑：環境變數 ZSTATLAB_RULES_PATH 優先，其次工作目錄與上層目錄。"""
    import os

    env = os.environ.get("ZSTATLAB_RULES_PATH")
    if env and Path(env).exists():
        return env
    for up in ("", "../", "../../", "../../../", "../../../../"):
        cand = Path(up + RULES_PATH)
        if cand.exists():
            return str(cand)
    return RULES_PATH  # 交給 open() 報錯


def execute(config_path: str | Path, clean_dir: str | Path = CLEAN_DIR) -> list[str]:
    """執行步驟 1，回傳寫出的檔案清單。例外由呼叫端（__main__／run.py）處理。"""
    cfg = load(config_path)
    df, _encoding = read_data(
        cfg["data"]["path"],
        encoding=cfg["data"].get("encoding", "auto"),
        sheet=cfg["data"].get("sheet"),
    )
    clean_df, log_df = clean_run(df, cfg)
    clean_df = normalize_integral_floats(clean_df)
    schema = build_schema(clean_df, cfg.get("variables", {}))
    # 不在原始欄位中的欄位即衍生欄位
    raw_cols = set(df.columns)
    for col in schema["columns"]:
        if col not in raw_cols:
            schema["columns"][col]["source"] = "derived"
    # 健檢表（FR-06）：離群值倍數 k 由規則集讀取，不寫死
    import yaml as _yaml

    with open(_find_rules_path(), encoding="utf-8") as f:
        outlier_k = float(_yaml.safe_load(f)["thresholds"]["outlier_iqr_k"])
    health = build_health_check(clean_df, schema, outlier_k=outlier_k)
    return write_handoff(clean_df, schema, log_df, cfg, clean_dir, health=health)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="zstatlab.pipeline", description="ZStat Lab 步驟 1：資料清理與交接檔")
    parser.add_argument("--config", default="config.yml", help="分析設定檔路徑")
    args = parser.parse_args(argv)
    try:
        written = execute(args.config)
    except ConfigError as e:
        print(f"[步驟 1 失敗] 設定檔錯誤：{e}", file=sys.stderr)
        return 1
    except (IngestError, CleanError, DeriveError) as e:
        print(f"[步驟 1 失敗] 資料匯入或清理錯誤：{e}", file=sys.stderr)
        return 2
    for f in written:
        print(f"已寫出：{f}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
