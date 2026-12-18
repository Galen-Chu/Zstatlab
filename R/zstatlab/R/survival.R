# SPDX-License-Identifier: MIT
# P1-09 M6 存活分析（核心）：KM 估計、中位存活期與 95% CI、log-rank。
# KM 圖（survminer）位於 zstatlab.km 擴充套件；未安裝時以警示停用圖。

#' 存活分析（M6）
#'
#' KM 估計與中位存活期（含 95% CI）、分組 log-rank 檢定。
#' KM 圖由 zstatlab.km::zs_km_plot() 提供；未安裝該擴充套件時停用圖並警示。
#'
#' @param data 分析資料（data.frame）
#' @param spec config.resolved.json 的 modules.survival 區塊（time、event、group）
#' @return list(tables, plots, warnings, methods)
#' @export
zs_survival <- function(data, spec) {
  time_v <- spec$time
  event_v <- spec$event
  group_v <- spec$group  # 允許 NULL：僅整體 KM（schema 預設）
  for (col in c(time_v, event_v)) {
    if (!col %in% names(data)) {
      stop("存活分析找不到欄位：", col, call. = FALSE)
    }
  }
  if (!is.null(group_v) && !group_v %in% names(data)) {
    stop("存活分析找不到欄位：", group_v, call. = FALSE)
  }

  ok <- if (is.null(group_v)) {
    stats::complete.cases(data[[time_v]], data[[event_v]])
  } else {
    stats::complete.cases(data[[time_v]], data[[event_v]], data[[group_v]])
  }
  if (any(!ok)) {
    n_drop <- sum(!ok)
    warn <- sprintf("存活分析排除 %d 筆時間／事件／分組有缺值的列。", n_drop)
  } else {
    warn <- character(0)
  }
  d <- data[ok, , drop = FALSE]
  tm <- as.numeric(d[[time_v]])
  ev <- .zs_as_event(d[[event_v]])
  grp <- if (is.null(group_v)) NULL else droplevels(as.factor(d[[group_v]]))
  if (!is.null(grp) && nlevels(grp) < 2L) {
    stop("存活分析的分組變數需要至少兩組：", group_v, call. = FALSE)
  }

  fit_all <- survival::survfit(survival::Surv(tm, ev) ~ 1)
  tab_all <- summary(fit_all)$table

  if (!is.null(grp)) {
    fit_grp <- survival::survfit(survival::Surv(tm, ev) ~ grp)
    tab_grp <- summary(fit_grp)$table
    sd <- survival::survdiff(survival::Surv(tm, ev) ~ grp)
    chisq <- unname(sd$chisq)
    df <- length(sd$n) - 1L
    p <- stats::pchisq(chisq, df, lower.tail = FALSE)
    grp_levels <- levels(grp)
    n_by <- as.integer(table(grp))
    ev_by <- as.integer(tapply(ev, grp, sum))
    med_tab <- data.frame(
      組別 = c(grp_levels, "整體"),
      人數 = c(n_by, length(tm)),
      事件數 = c(ev_by, sum(ev)),
      中位存活期 = c(tab_grp[, "median"], unname(tab_all["median"])),
      CI_95下限 = c(tab_grp[, "0.95LCL"], unname(tab_all["0.95LCL"])),
      CI_95上限 = c(tab_grp[, "0.95UCL"], unname(tab_all["0.95UCL"])),
      stringsAsFactors = FALSE, check.names = FALSE
    )
    logrank_tab <- data.frame(
      檢定 = "Log-rank 檢定",
      統計量 = chisq,
      自由度 = df,
      p值 = p,
      規則 = sprintf("規格指定（SA M6）：分組存活比較採 log-rank（分組變數＝%s）", group_v),
      stringsAsFactors = FALSE, check.names = FALSE
    )
  } else {
    med_tab <- data.frame(
      組別 = "整體",
      人數 = length(tm),
      事件數 = sum(ev),
      中位存活期 = unname(tab_all["median"]),
      CI_95下限 = unname(tab_all["0.95LCL"]),
      CI_95上限 = unname(tab_all["0.95UCL"]),
      stringsAsFactors = FALSE, check.names = FALSE
    )
    logrank_tab <- NULL
  }
  names(med_tab)[4:6] <- c("中位存活期（月）", "95% CI 下限", "95% CI 上限")
  med_tab[["中位存活期（日，月×30.4375）"]] <- med_tab[["中位存活期（月）"]] * 30.4375

  plots <- list()
  if (requireNamespace("zstatlab.km", quietly = TRUE)) {
    if (!is.null(grp)) {
      plots$km_grouped <- zstatlab.km::zs_km_plot(
        data.frame(tm = tm, ev = ev, grp = grp, check.names = FALSE),
        time = "tm", event = "ev", group = "grp"
      )
    }
    plots$km_overall <- zstatlab.km::zs_km_plot(
      data.frame(tm = tm, ev = ev, check.names = FALSE),
      time = "tm", event = "ev", group = NULL
    )
  } else {
    warn <- c(warn, "未安裝 zstatlab.km，KM 圖已停用（表格與檢定不受影響）。")
  }

  methods <- c(
    "存活函數以 Kaplan-Meier 法估計；中位存活期為 S(t) ≤ 0.5 的最小 t，95% CI 依 survfit 預設（Rothman 型式）。",
    if (!is.null(grp)) "分組比較採 log-rank 檢定（survdiff）。" else "未設定分組變數，僅呈現整體 KM。",
    sprintf("時間變數為 %s（月）；日數欄位＝月×30.4375 僅供對照。", time_v),
    "KM 圖含風險人數表，由 zstatlab.km（survminer）繪製。"
  )
  tables <- list(median_survival = med_tab)
  if (!is.null(logrank_tab)) tables$logrank <- logrank_tab

  list(tables = tables, plots = plots, warnings = warn, methods = methods)
}

#' 事件欄位轉 0/1 整數（相容 numeric／logical／factor）
.zs_as_event <- function(x) {
  if (is.logical(x)) {
    out <- as.integer(x)
  } else if (is.numeric(x)) {
    out <- as.integer(x)
  } else {
    out <- as.integer(as.character(x))
  }
  bad <- setdiff(unique(out[!is.na(out)]), c(0L, 1L))
  if (length(bad)) {
    stop("事件欄位必須是 0／1，出現其他值：",
         paste(bad, collapse = "、"), call. = FALSE)
  }
  out
}
