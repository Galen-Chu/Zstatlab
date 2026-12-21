# SPDX-License-Identifier: MIT
"""P2-06 端對端測試：合成髒資料（Big5、重複列、寫法不一致）跑步驟 1–2。

步驟 1 在隔離工作目錄執行（data/clean 落在暫存目錄）；
步驟 2 需 renv 環境，改從 repo 根目錄以絕對路徑執行。
CI 的 pytest 階段尚無 R 時，自動只驗步驟 1。報告渲染見關卡驗收（P1-15 模式）。
"""

import json
import shutil
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import run as run_mod  # noqa: E402

REPO = Path(__file__).resolve().parents[1]


@pytest.fixture()
def workspace(tmp_path):
    (tmp_path / "raw").mkdir()
    raw = tmp_path / "raw" / "dirty.csv"
    # 30 列、第 0/1 列完全重複（dedupe 後 29）、sex 寫法不一致、age 一筆缺值
    lines = ["id,sex,age,t_m,e,visit"]
    for i in range(30):
        if i == 1:  # 與第 0 列完全相同（含 id）→ 去重複會移除
            lines.append(lines[1])
            continue
        sex = ["m", "male", "f", "female"][i % 4]
        age = "" if i == 29 else str(40 + (i % 30))
        visit = f"{2024 + i // 12}-{i % 12 + 1:02d}-01"   # 逐月就診日（趨勢用）
        lines.append(f"S{i:02d},{sex},{age},{5 + i * 0.5:.1f},{i % 2},{visit}")
    raw.write_bytes("\n".join(lines).encode("big5"))

    derive = tmp_path / "derive.py"
    derive.write_text(
        'from zstatlab.derive import register\n\n'
        '@register\n'
        'def age_grp(df):\n'
        '    import pandas as pd\n'
        '    return pd.cut(df["age"], [0, 55, 200], labels=["<=55", ">55"])\n',
        encoding="utf-8")

    cfg = tmp_path / "config.yml"
    cfg.write_text(f"""
project:
  title: 合成髒資料
  seed: 42
data:
  path: {raw.as_posix()}
  encoding: auto
  sensitive: [id]
handoff:
  format: csv
cleaning:
  recode:
    sex: {{m: 男, male: 男, f: 女, female: 女}}
  derive: {derive.as_posix()}
  required: [sex, age, t_m, e]
variables:
  e:
    type: categorical
modules:
  table_one:
    group: sex
    vars: [age, age_grp]
  correlation:
    vars: [age, t_m]
  survival:
    time: t_m
    event: e
    group: sex
  regression:
    type: linear
    outcome: t_m
    covariates: [age, sex]
  trend:
    date: visit
    value: t_m
    group: null
    moving_average: 3
""", encoding="utf-8")
    return tmp_path, cfg


def _has_rscript() -> bool:
    """R＋zstatlab 套件皆可用才跑步驟 2（windows-latest 預裝 R 但無本專案套件）。"""
    import subprocess

    try:
        rscript = run_mod.find_rscript()
    except RuntimeError:
        return False
    # 由 repo 根目錄探測（.Rprofile 會啟用 renv，與步驟 2 的執行環境一致）
    proc = subprocess.run(
        [rscript, "-e", "cat(requireNamespace('zstatlab', quietly = TRUE))"],
        capture_output=True, text=True, encoding="utf-8", errors="replace",
        cwd=str(REPO),
    )
    return "TRUE" in proc.stdout


def test_e2e_steps_1_2(workspace, monkeypatch):
    tmp_path, cfg = workspace

    # 步驟 1：在隔離目錄執行（交接檔寫到 tmp/data/clean）；
    # 規則集以環境變數指向 repo 的 spec（隔離目錄往上找不到）
    monkeypatch.setenv("ZSTATLAB_RULES_PATH",
                       str(REPO / "spec" / "test_selection_rules.yaml"))
    monkeypatch.chdir(tmp_path)
    assert run_mod.main(["--config", str(cfg), "--to-step", "1"]) == 0

    clean = tmp_path / "data" / "clean"
    import pandas as pd

    for name in ("analysis.csv", "schema.json", "clean_log.csv",
                 "health_check.csv", "config.resolved.json"):
        assert (clean / name).exists(), f"缺少交接檔 {name}"
    df = pd.read_csv(clean / "analysis.csv")
    assert len(df) == 28  # 30 − 1 完全重複 − 1 age 缺值
    assert set(df["sex"].unique()) <= {"男", "女"}
    assert "id" not in df.columns  # sensitive 移除
    log = pd.read_csv(clean / "clean_log.csv")
    steps = dict(zip(log["step"], log["rows"]))
    assert steps["移除完全重複的列"] == 29
    hc = pd.read_csv(clean / "health_check.csv")
    assert {"age", "age_grp", "sex", "t_m", "e", "visit"} <= set(hc["column"])

    if not _has_rscript():
        pytest.skip("環境無 Rscript，步驟 2 待 CI 的 R 階段或本地驗證")

    # 步驟 2：從 repo 根目錄（renv 環境）以絕對路徑執行
    monkeypatch.chdir(REPO)
    rc = run_mod.main(
        ["--config", str(cfg), "--from-step", "2", "--to-step", "2"],
        clean_dir=clean, output_dir=tmp_path / "output",
    )
    assert rc == 0

    out = tmp_path / "output" / "results"
    idx = json.loads((out / "index.json").read_text(encoding="utf-8"))
    assert idx["n"] == 28
    assert [m["name"] for m in idx["modules"]] == [
        "table_one", "correlation", "survival", "regression", "trend"]
    assert all(m["status"] == "ok" for m in idx["modules"])
    for name in ("table_one", "correlation", "survival", "regression", "trend"):
        assert (out / f"{name}.rds").exists()


@pytest.fixture()
def paired_workspace(tmp_path):
    """長格式重複測量（60 人×前後測）——P4-04 配對 Table 1 端對端。"""
    import numpy as np

    (tmp_path / "raw").mkdir()
    rng = np.random.default_rng(51)
    n = 60
    pre = rng.normal(50, 10, n)
    post = pre + 2.5 + rng.normal(0, 4, n)
    ids = [f"S{i:02d}" for i in range(n)]
    rows = ["id,time,visit,score,respond"]
    for i in range(n):
        rows.append(f"{ids[i]},前測,1,{pre[i]:.3f},{int(rng.random() < 0.3)}")
    for i in range(n):
        rows.append(f"{ids[i]},後測,2,{post[i]:.3f},{int(rng.random() < 0.55)}")
    raw = tmp_path / "raw" / "paired.csv"
    raw.write_text("\n".join(rows), encoding="utf-8")

    cfg = tmp_path / "config-paired.yml"
    cfg.write_text(f"""
project:
  title: 配對前後測
  seed: 7
data:
  path: {raw.as_posix()}
  encoding: auto
  id_column: id
  sensitive: []
handoff:
  format: csv
cleaning:
  recode: {{}}
  derive: null
  required: [id, visit, score]
statistics:
  chisq_yates: true
variables:
  respond:
    type: categorical
modules:
  table_one:
    group: visit
    vars: [score, respond]
    paired: true
    pair_id: id
""", encoding="utf-8")
    return tmp_path, cfg


def test_e2e_paired_steps_1_2(paired_workspace, monkeypatch):
    tmp_path, cfg = paired_workspace
    monkeypatch.setenv("ZSTATLAB_RULES_PATH",
                       str(REPO / "spec" / "test_selection_rules.yaml"))
    monkeypatch.chdir(tmp_path)
    assert run_mod.main(["--config", str(cfg), "--to-step", "1"]) == 0
    clean = tmp_path / "data" / "clean"

    import pandas as pd

    df = pd.read_csv(clean / "analysis.csv")
    assert len(df) == 120  # 一人多列不被去重（無完全重複列）

    if not _has_rscript():
        pytest.skip("環境無 Rscript，步驟 2 待 CI 的 R 階段或本地驗證")

    monkeypatch.chdir(REPO)
    rc = run_mod.main(
        ["--config", str(cfg), "--from-step", "2", "--to-step", "2"],
        clean_dir=clean, output_dir=tmp_path / "output",
    )
    assert rc == 0
    out = tmp_path / "output" / "results"
    idx = json.loads((out / "index.json").read_text(encoding="utf-8"))
    assert [m["name"] for m in idx["modules"]] == ["table_one"]
    assert all(m["status"] == "ok" for m in idx["modules"])
