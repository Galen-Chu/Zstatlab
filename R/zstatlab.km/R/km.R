# SPDX-License-Identifier: GPL-2.0-or-later
# P1-09 M6 KM 圖（zstatlab.km 擴充）：survminer KM 曲線＋風險人數表。

#' Kaplan-Meier 圖（含風險人數表）
#'
#' 以 survminer 繪製 KM 曲線；group = NULL 時畫整體曲線。
#' 回傳 ggsurvplot 物件（$plot 為 KM 曲線、$table 為風險人數表，print() 時上下合併輸出）。
#'
#' @param data 分析資料
#' @param time 存活時間欄位名
#' @param event 事件欄位名（0／1）
#' @param group 分組欄位名；NULL 表示整體
#' @param conf.int 是否繪 95% 信賴帶
#' @return ggsurvplot 物件
#' @export
zs_km_plot <- function(data, time, event, group = NULL, conf.int = TRUE) {
  for (col in c(time, event, group)) {
    if (!is.null(col) && !col %in% names(data)) {
      stop("KM 圖找不到欄位：", col, call. = FALSE)
    }
  }
  d <- data
  d$.zs_event <- if (is.numeric(d[[event]])) {
    as.integer(d[[event]])
  } else {
    as.integer(as.character(d[[event]]))
  }
  rhs <- if (is.null(group)) "1" else paste0("`", group, "`")
  fml <- stats::as.formula(paste0("Surv(`", time, "`, .zs_event) ~ ", rhs))
  # survminer 會重新解析 fit$call$formula：以 do.call 讓呼叫內含 formula 物件本身
  fit <- do.call(survival::survfit, list(formula = fml, data = quote(d)))
  survminer::ggsurvplot(
    fit, data = d,
    conf.int = conf.int,
    risk.table = TRUE,
    pval = !is.null(group),
    pval.method = TRUE,
    surv.median.line = "hv",
    legend.title = if (is.null(group)) "" else group,
    xlab = "時間（月）",
    ylab = "存活機率",
    tables.theme = survminer::theme_cleantable()
  )
}
