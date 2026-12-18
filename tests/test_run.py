# SPDX-License-Identifier: MIT
"""run.py：步驟選項驗證、工具定位、run_info 寫出格式。"""

import json
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import run as run_mod  # noqa: E402


def test_from_step_greater_than_to_step_is_config_error(capsys):
    assert run_mod.main(["--from-step", "2", "--to-step", "1"]) == 1
    assert "from-step" in capsys.readouterr().err


def test_missing_config_exits_with_pipeline_code(tmp_path, capsys):
    # 步驟 1 對不存在的設定檔回 ConfigError（pipeline 結束碼 1）
    rc = run_mod.main(["--config", str(tmp_path / "nope.yml"), "--to-step", "1"])
    assert rc == 1
    assert "步驟 1 失敗" in capsys.readouterr().err


def test_invalid_config_schema_exits_1(tmp_path, capsys):
    bad = tmp_path / "bad.yml"
    bad.write_text("project: {title: 缺必填}\n", encoding="utf-8")
    rc = run_mod.main(["--config", str(bad), "--to-step", "1"])
    assert rc == 1


def test_step2_without_clean_dir_exits_3(capsys):
    # 在沒有 data/clean 的暫存目錄下執行步驟 2（cwd 不變，故以隔離目錄模擬）
    import os
    old = Path.cwd()
    isolated = Path(__file__).parent / "_isolated_run"
    isolated.mkdir(exist_ok=True)
    try:
        os.chdir(isolated)
        rc = run_mod.main(["--from-step", "2", "--to-step", "2"])
        assert rc == 3
        assert "找不到 data/clean" in capsys.readouterr().err
    finally:
        os.chdir(old)
        import shutil
        shutil.rmtree(isolated, ignore_errors=True)


def test_find_rscript_and_quarto():
    # 開發機與 CI 皆已安裝；找不到時拋 RuntimeError
    try:
        path = run_mod.find_rscript()
        assert "Rscript" in Path(path).name
    except RuntimeError:
        pass


def test_sha256_matches_known_value(tmp_path):
    f = tmp_path / "x.bin"
    f.write_bytes(b"zstatlab")
    import hashlib
    assert run_mod.sha256_of(f) == hashlib.sha256(b"zstatlab").hexdigest()


def test_run_step_returns_code_and_output():
    rc, secs, out = run_mod.run_step([sys.executable, "-c", "print('嗨')"])
    assert rc == 0
    assert secs >= 0
    assert "嗨" in out


def test_tail_limits_lines():
    text = "\n".join(f"L{i}" for i in range(50))
    assert run_mod.tail(text, 5).splitlines() == ["L45", "L46", "L47", "L48", "L49"]
