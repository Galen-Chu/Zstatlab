# SPDX-License-Identifier: MIT
"""run.py：ZStat Lab 三步驟串接執行器（module_contracts 第 1 節）。

步驟 1 Python 清理 → 步驟 2 R 分析 → 步驟 3 Quarto 報告，以子程序執行、
彼此不共用記憶體。任一步失敗即停止並以繁體中文回報。
結束碼：0 成功、1 設定檔錯誤、2 資料匯入或清理錯誤、3 R 分析錯誤、4 報告產出錯誤。
"""
from __future__ import annotations

import argparse
import glob
import hashlib
import json
import platform
import shutil
import subprocess
import sys
import time
from datetime import datetime
from pathlib import Path

ZSTATLAB_VERSION = "0.1.0"
CLEAN_DIR = Path("data/clean")
OUTPUT_DIR = Path("output")
RENDER_STAGING = OUTPUT_DIR / "_render"

STEP_DESCRIPTIONS = {
    1: "資料清理與交接檔（Python）",
    2: "統計分析（R）",
    3: "報告產出（Quarto）",
}

STEP_HINTS = {
    1: "檢查 config.yml 與原始資料路徑、derive.py 的衍生變數函式。",
    2: "檢查 data/clean 交接檔是否完整；R 與 zstatlab 系列套件是否已安裝（renv::restore()）。",
    3: "檢查 output/results 是否存在（先執行步驟 2）；Quarto 是否已安裝。",
}


def find_rscript() -> str:
    """定位 Rscript：PATH 優先，其次常見 Windows 安裝路徑。"""
    path = shutil.which("Rscript")
    if path:
        return path
    for pattern in (
        r"C:\Program Files\R\R-*\bin\x64\Rscript.exe",
        r"C:\Program Files\R\R-*\bin\Rscript.exe",
    ):
        hits = sorted(glob.glob(pattern), reverse=True)
        if hits:
            return hits[0]
    raise RuntimeError("找不到 Rscript（PATH 與 C:\\Program Files\\R 皆無）。")


def find_quarto() -> str:
    """定位 quarto：PATH 優先，其次常見 Windows 安裝路徑。"""
    path = shutil.which("quarto")
    if path:
        return path
    for candidate in (r"C:\Program Files\Quarto\bin\quarto.exe",):
        if Path(candidate).exists():
            return candidate
    raise RuntimeError("找不到 quarto（PATH 與 C:\\Program Files\\Quarto 皆無）。")


def sha256_of(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def analysis_file(clean_dir: Path) -> Path:
    for name in ("analysis.csv", "analysis.parquet"):
        p = clean_dir / name
        if p.exists():
            return p
    raise FileNotFoundError(f"交接檔目錄缺少 analysis.csv／analysis.parquet：{clean_dir}")


def run_step(cmd: list[str]) -> tuple[int, float, str]:
    """執行子程序，回傳（結束碼、秒數、輸出文字）。子程序一律以 UTF-8 輸出。"""
    import os

    env = dict(os.environ)
    env["PYTHONUTF8"] = "1"
    env["PYTHONIOENCODING"] = "utf-8"
    t0 = time.perf_counter()
    proc = subprocess.run(
        cmd, capture_output=True, text=True, encoding="utf-8", errors="replace",
        env=env,
    )
    seconds = round(time.perf_counter() - t0, 3)
    out = (proc.stdout or "") + (proc.stderr or "")
    return proc.returncode, seconds, out


def tail(text: str, lines: int = 15) -> str:
    return "\n".join([ln for ln in text.strip().splitlines() if ln.strip()][-lines:])


def r_package_versions(rscript: str) -> dict[str, str]:
    """取得 R 端關鍵套件版本（失敗的套件回空字串）。"""
    code = (
        "pkgs <- c('survival','survminer','pROC','zstatlab','zstatlab.km','zstatlab.roc'); "
        "ver <- vapply(pkgs, function(p) tryCatch(as.character(packageVersion(p)), "
        "error=function(e) ''), character(1)); "
        "cat(jsonlite::toJSON(as.list(ver), auto_unbox=TRUE))"
    )
    try:
        proc = subprocess.run(
            [rscript, "-e", code], capture_output=True, text=True,
            encoding="utf-8", errors="replace",
        )
        text = proc.stdout.strip()
        start = text.find("{")  # 略過 renv 啟動橫幅等雜訊
        return json.loads(text[start:]) if start >= 0 else {}
    except (json.JSONDecodeError, OSError):
        return {}


def main(argv: list[str] | None = None,
         clean_dir: Path = CLEAN_DIR, output_dir: Path = OUTPUT_DIR) -> int:
    render_staging = output_dir / "_render"
    parser = argparse.ArgumentParser(
        prog="run.py", description="ZStat Lab 三步驟執行器（清理 → 分析 → 報告）"
    )
    parser.add_argument("--config", default="config.yml", help="分析設定檔路徑")
    parser.add_argument("--from-step", type=int, choices=[1, 2, 3], default=1)
    parser.add_argument("--to-step", type=int, choices=[1, 2, 3], default=3)
    args = parser.parse_args(argv)
    if args.from_step > args.to_step:
        print("[設定錯誤] --from-step 不可大於 --to-step。", file=sys.stderr)
        return 1

    started_at = datetime.now().astimezone()
    steps_record: list[dict] = []

    def fail(step: int, code: int, reason: str) -> int:
        print(f"\n[步驟 {step} 失敗] {STEP_DESCRIPTIONS.get(step, '')}（結束碼 {code}）",
              file=sys.stderr)
        if reason.strip():
            print("原因：", tail(reason), sep="\n", file=sys.stderr)
        print("建議：", STEP_HINTS.get(step, ""), file=sys.stderr)
        return code

    # ── 步驟 1：Python 清理（結束碼 1＝設定、2＝資料）────────────────────
    if args.from_step <= 1 <= args.to_step:
        print(f"[步驟 1/3] {STEP_DESCRIPTIONS[1]} …", flush=True)
        rc, secs, out = run_step(
            [sys.executable, "-m", "zstatlab.pipeline", "--config", args.config]
        )
        steps_record.append({"step": 1, "status": "ok" if rc == 0 else "failed",
                             "seconds": secs})
        if rc != 0:
            return fail(1, rc, out)
        print(f"完成（{secs} 秒）", flush=True)

    # ── 步驟 2：R 分析（失敗 → 3）────────────────────────────────────────
    if args.from_step <= 2 <= args.to_step:
        if not clean_dir.exists():
            print("[步驟 2 失敗] 找不到 data/clean（尚未執行步驟 1）。", file=sys.stderr)
            return 3
        print(f"[步驟 2/3] {STEP_DESCRIPTIONS[2]} …", flush=True)
        try:
            rscript = find_rscript()
        except RuntimeError as e:
            return fail(2, 3, str(e))
        zs_call = (
            f'zstatlab::zs_run("{clean_dir.as_posix()}", '
            f'"{(output_dir / "results").as_posix()}")'
        )
        rc, secs, out = run_step([rscript, "-e", zs_call])
        steps_record.append({"step": 2, "status": "ok" if rc == 0 else "failed",
                             "seconds": secs})
        if rc != 0:
            return fail(2, 3, out)
        print(f"完成（{secs} 秒）", flush=True)

    # ── 步驟 3：Quarto 報告（失敗 → 4）──────────────────────────────────
    if args.from_step <= 3 <= args.to_step:
        if not (output_dir / "results" / "index.json").exists():
            print("[步驟 3 失敗] 找不到 output/results/index.json（尚未執行步驟 2）。",
                  file=sys.stderr)
            return 4
        print(f"[步驟 3/3] {STEP_DESCRIPTIONS[3]} …", flush=True)
        try:
            quarto = find_quarto()
        except RuntimeError as e:
            return fail(3, 4, str(e))
        # quarto 會清空 --output-dir，故渲染到暫存目錄再搬移（OPEN_QUESTIONS）
        rc, secs, out = run_step(
            [quarto, "render", "report.qmd", "--output-dir",
             render_staging.as_posix()]
        )
        html = render_staging / "report.html"
        if rc == 0 and html.exists():
            target = output_dir / "report.html"
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.move(str(html), target)
            shutil.rmtree(render_staging, ignore_errors=True)
        steps_record.append({"step": 3, "status": "ok" if rc == 0 else "failed",
                             "seconds": secs})
        if rc != 0 or not (output_dir / "report.html").exists():
            return fail(3, 4, out)
        print(f"完成（{secs} 秒）", flush=True)

    # ── run_info.json ────────────────────────────────────────────────────
    finished_at = datetime.now().astimezone()
    info: dict = {
        "zstatlab_version": ZSTATLAB_VERSION,
        "started_at": started_at.isoformat(timespec="seconds"),
        "finished_at": finished_at.isoformat(timespec="seconds"),
        "config": {},
        "seed": None,
        "versions": {"python": platform.python_version(), "R": "", "quarto": "",
                     "packages": {}},
        "steps": steps_record,
    }
    try:
        data_path = analysis_file(clean_dir)
        info["data_sha256"] = sha256_of(data_path)
        resolved = json.loads(
            (clean_dir / "config.resolved.json").read_text(encoding="utf-8")
        )
        info["config"] = resolved
        info["seed"] = resolved.get("project", {}).get("seed")
    except (FileNotFoundError, OSError, json.JSONDecodeError):
        info["data_sha256"] = None
    try:
        raw = subprocess.run(
            [find_rscript(), "-e", "cat(as.character(getRversion()))"],
            capture_output=True, text=True, encoding="utf-8", errors="replace",
        ).stdout
        import re

        m = re.search(r"\d+\.\d+\.\d+", raw)  # 取末端的版本號（略過 renv 橫幅）
        info["versions"]["R"] = m.group(0) if m else ""
        info["versions"]["packages"] = r_package_versions(find_rscript())
    except (RuntimeError, OSError):
        pass
    try:
        info["versions"]["quarto"] = subprocess.run(
            [find_quarto(), "--version"], capture_output=True, text=True,
            encoding="utf-8", errors="replace",
        ).stdout.strip()
    except (RuntimeError, OSError):
        pass
    try:
        import pandas  # noqa: F401
        info["versions"]["packages"]["pandas"] = pandas.__version__
    except ImportError:
        pass

    output_dir.mkdir(parents=True, exist_ok=True)
    (output_dir / "run_info.json").write_text(
        json.dumps(info, ensure_ascii=False, indent=2), encoding="utf-8"
    )
    print(f"\n全部完成。報告：{output_dir / 'report.html'}；執行資訊：{output_dir / 'run_info.json'}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
