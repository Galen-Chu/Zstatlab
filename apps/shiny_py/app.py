# SPDX-License-Identifier: MIT
"""P4-06 Shiny for Python 互動模式（FR-14）。

與 apps/shiny_r 功能對齊：讀 data/clean 交接檔，切換分組與變數後重新分析；
分析由 R 套件 zstatlab 以 Rscript 執行並快取（SA §11 已決事項），兩版結果一致。
啟動（repo 根目錄）：uv run shiny run apps/shiny_py/app.py
"""

from __future__ import annotations

import sys
from pathlib import Path

from shiny import App, reactive, render, ui

sys.path.insert(0, str(Path(__file__).resolve().parent))
import bridge  # noqa: E402

CLEAN_DIR = "data/clean"
m = bridge.meta(CLEAN_DIR)

group_choices = list(m["factor_cols"])
var_choices = list(m["numeric_cols"]) + list(m["factor_cols"])
default_group = next(
    (c for c in group_choices if 2 <= int(m["n_levels"].get(c, 99)) <= 5),
    group_choices[0],
)

app_ui = ui.page_fluid(
    ui.panel_title(f"{m['title']}：互動分析（Shiny for Python）"),
    ui.layout_sidebar(
        ui.sidebar(
            ui.input_select("group", "分組變數", choices=group_choices,
                            selected=default_group),
            ui.input_selectize("vars", "分析變數（Table 1，可多選）",
                               choices=var_choices,
                               selected=var_choices[:3], multiple=True),
            ui.input_checkbox("show_p", "顯示 p 值（含 BH q）", True),
            ui.input_checkbox("show_smd", "顯示 SMD", True),
            ui.tags.hr(),
            ui.tags.strong("KM 曲線（存活分析）") if m["km_available"]
            else ui.tags.p("此資料未設定存活模組（或未安裝 zstatlab.km），KM 分頁停用。"),
            ui.input_select("km_group", "KM 分組",
                            choices=[""] + group_choices, selected=""),
            ui.tags.p("分析由 R 套件 zstatlab 以 Rscript 執行並快取（與 R 版同一套程式）。"),
            width=280,
        ),
        ui.navset_tab(
            ui.nav_panel(
                "Table 1",
                ui.output_data_frame("t1"),
                ui.tags.h4("警示"),
                ui.output_text_verbatim("t1_warn"),
            ),
            ui.nav_panel(
                "KM 曲線",
                ui.output_ui("km_img") if m["km_available"]
                else ui.tags.p("未啟用。"),
                ui.output_text("km_note"),
            ),
        ),
    ),
)


def server(input, output, session):
    @reactive.calc
    def res_t1():
        req_vals = input.vars()
        if not req_vals:
            return None
        try:
            return bridge.table1(
                CLEAN_DIR, input.group(), list(req_vals),
                show_p=input.show_p(), show_smd=input.show_smd(),
            )
        except Exception:
            return None

    @render.data_frame
    def t1():
        r = res_t1()
        if r is None:
            return None
        import pandas as pd

        df = pd.DataFrame(r["rows"], columns=r["columns"])
        return render.DataGrid(df, width="100%")

    @render.text_verbatim
    def t1_warn():
        r = res_t1()
        if r is None:
            return "分析失敗：請檢查分組／變數選擇。"
        return "\n".join(r["warnings"]) if r["warnings"] else "無警示。"

    @render.ui
    def km_img():
        if not m["km_available"]:
            return None
        png = bridge.km_png(CLEAN_DIR, input.km_group() or None)
        data_uri = Path(png).read_bytes()
        import base64

        b64 = base64.b64encode(data_uri).decode("ascii")
        return ui.tags.img(src=f"data:image/png;base64,{b64}", width="100%")

    @render.text
    def km_note():
        if not m["km_available"]:
            return "此資料未設定存活模組。"
        return (f"時間＝{m['km_time']}、事件＝{m['km_event']}（同 config 之 survival 設定）；"
                "KM 圖由 zstatlab.km（survminer）繪製。")


app = App(app_ui, server)
