# SPDX-License-Identifier: MIT
# P1-10 M7 Cox 比例風險模型：HR 表、森林圖、Concordance、cox.zph、EPV 檢查。

#' Cox 比例風險模型（M7）
#'
#' @param data 分析資料（data.frame）
#' @param spec modules.cox 區塊（time、event、covariates、strata；
#'   time／event 省略時由 zs_run 沿用 modules.survival 的設定）
#' @return list(tables, plots, warnings, methods)
#' @export
zs_cox <- function(data, spec) {
  time_v <- spec$time
  event_v <- spec$event
  covariates <- spec$covariates
  strata_v <- if (is.null(spec$strata)) character(0) else spec$strata
  if (is.null(time_v) || is.null(event_v)) {
    stop("Cox 模組需要 time／event（modules.cox 或 modules.survival 擇一提供）。", call. = FALSE)
  }
  need <- c(time_v, event_v, covariates, strata_v)
  miss <- setdiff(need, names(data))
  if (length(miss)) {
    stop("Cox 模型找不到欄位：", paste(miss, collapse = "、"), call. = FALSE)
  }

  ok <- stats::complete.cases(data[, need, drop = FALSE])
  warn <- character(0)
  if (any(!ok)) {
    warn <- sprintf("Cox 模型排除 %d 筆模型變數有缺值的列（n = %d）。", sum(!ok), sum(ok))
  }
  d <- data[ok, , drop = FALSE]
  for (v in covariates) {
    if (is.factor(d[[v]])) d[[v]] <- droplevels(d[[v]])
  }
  d$.zs_ev <- .zs_as_event(d[[event_v]])
  if (anyDuplicated(covariates)) {
    stop("Cox 共變數不可重複。", call. = FALSE)
  }
  if (any(covariates %in% strata_v)) {
    stop("共變數不可同時作為分層變數。", call. = FALSE)
  }

  rhs <- paste(c(paste0("`", covariates, "`"),
                 if (length(strata_v)) paste0("strata(`", strata_v, "`)")),
               collapse = " + ")
  fml <- stats::as.formula(paste0("Surv(`", time_v, "`, .zs_ev) ~ ", rhs))
  # embed formula 物件本身（與 zstatlab.km 同理，供事後解析 call 的函式使用）
  fit <- do.call(survival::coxph, list(formula = fml, data = quote(d)))
  s <- summary(fit)

  ci <- s$conf.int
  hr_tab <- data.frame(
    term = rownames(ci),
    HR = ci[, 1],
    CI_95下限 = ci[, 3],
    CI_95上限 = ci[, 4],
    p值 = s$coefficients[, ncol(s$coefficients)],
    row.names = NULL,
    check.names = FALSE
  )

  concordance <- unname(fit$concordance[["concordance"]])
  n_coef <- nrow(hr_tab)
  n_events <- sum(d$.zs_ev)
  epv <- n_events / n_coef

  zph <- survival::cox.zph(fit)
  zph_tab <- data.frame(
    term = rownames(zph$table),
    chisq = zph$table[, "chisq"],
    df = zph$table[, "df"],
    p值 = zph$table[, "p"],
    row.names = NULL,
    check.names = FALSE
  )
  global_p <- zph_tab$p值[zph_tab$term == "GLOBAL"]

  if (epv < 10) {
    warn <- c(warn, sprintf(
      "事件數／係數數（EPV）= %.1f < 10（%d 個事件、%d 個係數），模型可能過度配適。",
      epv, n_events, n_coef))
  }
  if (is.finite(global_p) && global_p < 0.05) {
    warn <- c(warn, sprintf(
      "cox.zph 全域 p = %.4f < 0.05，比例風險假設可能有疑慮（見 zph 表）。", global_p))
  }

  model_tab <- data.frame(
    項目 = c("樣本數", "事件數", "係數數", "事件數／係數數（EPV）",
             "Concordance（C）", "比例風險假設全域 p"),
    值 = c(nrow(d), n_events, n_coef, round(epv, 2),
           round(concordance, 6), round(global_p, 6)),
    stringsAsFactors = FALSE
  )

  forest <- ggplot2::ggplot(hr_tab, ggplot2::aes(x = .data[["HR"]], y = .data[["term"]],
                                                 xmin = .data[["CI_95下限"]],
                                                 xmax = .data[["CI_95上限"]])) +
    ggplot2::geom_pointrange(size = 0.3, linewidth = 0.5) +
    ggplot2::geom_vline(xintercept = 1, linetype = "dashed", colour = "grey45") +
    ggplot2::scale_x_log10() +
    ggplot2::labs(x = "風險比 HR（95% CI，log 尺度）", y = NULL) +
    ggplot2::theme_minimal(base_size = 11)

  list(
    tables = list(hr = hr_tab, model_summary = model_tab, zph = zph_tab),
    plots = list(forest = forest),
    warnings = warn,
    methods = c(
      "Cox 比例風險模型（coxph，Efron 平局處理）；HR＝exp(係數)，95% CI 為 Wald 區間。",
      "比例風險假設以 cox.zph 檢定（Schoenfeld 殘差）。",
      sprintf("事件數／係數數（EPV）≥ 10 為常用最低標準；本模型 EPV = %.1f。", epv),
      sprintf("分層變數：%s。", if (length(strata_v)) paste(strata_v, collapse = "、") else "無")
    )
  )
}
