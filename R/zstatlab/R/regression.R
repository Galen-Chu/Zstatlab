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

#' 線性迴歸（M7，FR-11）
#'
#' @param data 分析資料（data.frame）
#' @param spec modules.regression 區塊（type="linear"、outcome、covariates）
#' @return list(tables, plots, warnings, methods)
#' @export
zs_linear <- function(data, spec) {
  fr <- .zs_reg_frame(data, spec$outcome, spec$covariates, label = "線性迴歸")
  d <- fr$data
  outcome <- spec$outcome
  covariates <- unlist(spec$covariates)
  rules <- zs_load_rules()

  rhs <- paste0("`", covariates, "`", collapse = " + ")
  fml <- stats::as.formula(paste0("`", outcome, "` ~ ", rhs))
  fit <- stats::lm(fml, data = d)
  s <- summary(fit)
  ci <- stats::confint(fit)
  coef_tab <- data.frame(
    term = rownames(ci),
    係數B = unname(fit$coefficients),
    標準誤 = unname(s$coefficients[, "Std. Error"]),
    `95% CI 下限` = unname(ci[, 1]),
    `95% CI 上限` = unname(ci[, 2]),
    p值 = unname(s$coefficients[, "Pr(>|t|)"]),
    row.names = NULL, check.names = FALSE
  )

  fstat <- unname(s$fstatistic)
  f_p <- stats::pf(fstat[1], fstat[2], fstat[3], lower.tail = FALSE)
  model_tab <- data.frame(
    項目 = c("模型", "樣本數", "係數數（含截距）", "R²", "調整後 R²",
             "殘差自由度", "F 統計量", "F 檢定 p 值"),
    值 = c("線性（最小平方 OLS）", nrow(d), length(fit$coefficients),
           round(s$r.squared, 6), round(s$adj.r.squared, 6),
           fit$df.residual, round(fstat[1], 4), signif(f_p, 6)),
    stringsAsFactors = FALSE
  )

  rstd <- stats::rstandard(fit)
  fitted <- stats::fitted(fit)
  shp <- if (length(rstd) >= 3L && length(rstd) <= 5000L) {
    suppressWarnings(stats::shapiro.test(rstd))
  } else NULL
  bp <- .zs_bp_test(fit)
  vif <- .zs_vif(fit)

  alpha <- rules$thresholds$shapiro_alpha
  warn <- fr$warn
  rows <- list()
  rows[[1]] <- data.frame(
    檢查 = "殘差常態（Shapiro-Wilk）",
    統計量 = if (is.null(shp)) NA_real_ else unname(shp$statistic),
    p值 = if (is.null(shp)) NA_real_ else shp$p.value,
    門檻 = sprintf("p ≤ %.2f", alpha),
    判定 = if (is.null(shp)) "略過（n > 5000）" else
      if (shp$p.value <= alpha) "未通過" else "通過",
    stringsAsFactors = FALSE, check.names = FALSE
  )
  rows[[2]] <- data.frame(
    檢查 = "變異數同質（Breusch-Pagan）",
    統計量 = bp$statistic,
    p值 = bp$p.value,
    門檻 = "p ≤ 0.05",
    判定 = if (bp$p.value <= 0.05) "未通過" else "通過",
    stringsAsFactors = FALSE, check.names = FALSE
  )
  rows[[3]] <- data.frame(
    檢查 = "共線性（VIF）",
    統計量 = max(vif$vif),
    p值 = NA_real_,
    門檻 = "VIF < 5",
    判定 = if (any(vif$vif >= 5)) "未通過" else "通過",
    stringsAsFactors = FALSE, check.names = FALSE
  )
  check_tab <- do.call(rbind, rows)

  if (!is.null(shp) && shp$p.value <= alpha) {
    warn <- c(warn, sprintf(
      "殘差常態性未通過（Shapiro-Wilk p = %.4f ≤ %.2f），係數 CI 與 p 值宜謹慎解讀。",
      shp$p.value, alpha))
  }
  if (bp$p.value <= 0.05) {
    warn <- c(warn, sprintf(
      "變異數同質性未通過（Breusch-Pagan p = %.4f ≤ 0.05），標準誤可能偏誤（可考慮穩健標準誤）。",
      bp$p.value))
  }
  if (any(vif$vif >= 5)) {
    bad <- vif$term[vif$vif >= 5]
    warn <- c(warn, sprintf(
      "共線性：設計矩陣欄位 %s 的 VIF ≥ 5，係數解釋不穩定。",
      paste(bad, collapse = "、")))
  }

  dd <- data.frame(fitted = fitted, res = stats::residuals(fit), rstd = rstd)
  p_res <- ggplot2::ggplot(dd, ggplot2::aes(x = .data[["fitted"]], y = .data[["res"]])) +
    ggplot2::geom_point(alpha = 0.55, colour = "grey30") +
    ggplot2::geom_smooth(colour = "firebrick", se = FALSE, linewidth = 0.7) +
    ggplot2::geom_hline(yintercept = 0, linetype = "dashed", colour = "grey55") +
    ggplot2::labs(x = "擬合值", y = "殘差", title = "殘差 vs 擬合值")
  p_qq <- ggplot2::ggplot(dd, ggplot2::aes(sample = .data[["rstd"]])) +
    ggplot2::stat_qq(alpha = 0.55, colour = "grey30") +
    ggplot2::stat_qq_line(colour = "firebrick") +
    ggplot2::labs(x = "理論常態分位數", y = "標準化殘差", title = "常態 Q-Q 圖")
  p_scale <- ggplot2::ggplot(dd, ggplot2::aes(x = .data[["fitted"]],
                                              y = sqrt(abs(.data[["rstd"]])))) +
    ggplot2::geom_point(alpha = 0.55, colour = "grey30") +
    ggplot2::geom_smooth(colour = "firebrick", se = FALSE, linewidth = 0.7) +
    ggplot2::labs(x = "擬合值", y = "√|標準化殘差|", title = "Scale-Location")

  list(
    tables = list(coefficients = coef_tab, model_summary = model_tab,
                  assumption_checks = check_tab, vif = vif),
    plots = list(residuals_fitted = p_res, qq = p_qq, scale_location = p_scale),
    warnings = warn,
    methods = c(
      "線性迴歸以最小平方法配適（lm）；係數 95% CI 與 p 值採 t 分配。",
      sprintf("殘差常態以 Shapiro-Wilk 檢定（標準化殘差，α = %.2f 由規則集讀取）；n > 5000 時略過。",
              alpha),
      "變異數同質以 Breusch-Pagan 檢定：殘差平方對原模型共變數迴歸之 n·R² 服從 χ²（自由度＝係數數−1）；為避免引入 GPL 相依（lmtest），統計量由基礎 R 直接計算。",
      "共線性以 VIF 檢查（1/(1−R²j)，R²j 為設計矩陣欄位對其餘欄位的輔助迴歸；類別變數展開後逐欄位計算），門檻 VIF < 5。",
      "診斷圖：殘差 vs 擬合值、常態 Q-Q、Scale-Location（√|標準化殘差| vs 擬合值）。"
    )
  )
}

#' 邏輯迴歸（M7，FR-11）
#'
#' @param data 分析資料（data.frame）
#' @param spec modules.regression 區塊（type="logistic"、outcome、covariates）
#' @return list(tables, plots, warnings, methods)
#' @export
zs_logistic <- function(data, spec) {
  fr <- .zs_reg_frame(data, spec$outcome, spec$covariates, label = "邏輯迴歸")
  d0 <- fr$data
  outcome <- spec$outcome
  covariates <- unlist(spec$covariates)
  y <- .zs_as_event(d0[[outcome]])
  d0$.zs_y <- y

  rhs <- paste0("`", covariates, "`", collapse = " + ")
  fml <- stats::as.formula(paste0(".zs_y ~ ", rhs))
  fit <- stats::glm(fml, family = stats::binomial(), data = d0)
  s <- summary(fit)
  ci <- stats::confint.default(fit)
  or_ci <- exp(ci)
  coef_tab <- data.frame(
    term = rownames(ci),
    係數B = unname(fit$coefficients),
    標準誤 = unname(s$coefficients[, "Std. Error"]),
    勝算比OR = unname(exp(fit$coefficients)),
    `OR 95% CI 下限` = unname(or_ci[, 1]),
    `OR 95% CI 上限` = unname(or_ci[, 2]),
    p值 = unname(s$coefficients[, "Pr(>|z|)"]),
    row.names = NULL, check.names = FALSE
  )

  n_events <- sum(y)
  n_coef <- length(fit$coefficients) - 1L   # 截距不計入 EPV
  epv <- n_events / n_coef
  prob <- stats::fitted(fit)
  separated <- any(abs(fit$coefficients[-1]) >= 10 &
                     s$coefficients[-1, "Std. Error"] >= 5) ||
    (all(prob > 0.99) || all(prob < 0.01))

  warn <- fr$warn
  if (epv < 10) {
    warn <- c(warn, sprintf(
      "事件數／係數數（EPV）= %.1f < 10（%d 個事件、%d 個係數），模型可能過度配適。",
      epv, n_events, n_coef))
  }
  if (separated) {
    warn <- c(warn, "偵測到可能完全分離（係數與標準誤同時極大，或擬合機率趨近 0／1），估計不可靠。")
  }

  model_tab <- data.frame(
    項目 = c("模型", "樣本數", "事件數（y = 1）", "係數數（不含截距）",
             "事件數／係數數（EPV）", "AIC", "完全分離偵測"),
    值 = c("邏輯（glm 二項、logit 連結）", nrow(d0), n_events, n_coef,
           round(epv, 2), round(stats::AIC(fit), 4),
           if (separated) "疑似分離" else "未偵測到"),
    stringsAsFactors = FALSE
  )

  dev <- stats::residuals(fit, type = "deviance")
  dd <- data.frame(fitted = prob, dev = dev)
  p_dev <- ggplot2::ggplot(dd, ggplot2::aes(x = .data[["fitted"]], y = .data[["dev"]])) +
    ggplot2::geom_point(alpha = 0.55, colour = "grey30") +
    ggplot2::geom_hline(yintercept = 0, linetype = "dashed", colour = "grey55") +
    ggplot2::labs(x = "擬合機率", y = "Deviance 殘差", title = "Deviance 殘差 vs 擬合機率")
  p_qq <- ggplot2::ggplot(dd, ggplot2::aes(sample = .data[["dev"]])) +
    ggplot2::stat_qq(alpha = 0.55, colour = "grey30") +
    ggplot2::stat_qq_line(colour = "firebrick") +
    ggplot2::labs(x = "理論常態分位數", y = "Deviance 殘差", title = "Deviance 殘差 Q-Q 圖")

  list(
    tables = list(coefficients = coef_tab, model_summary = model_tab),
    plots = list(deviance_fitted = p_dev, qq = p_qq),
    warnings = warn,
    methods = c(
      "邏輯迴歸以最大概似法配適（glm，二項分布、logit 連結）；勝算比 OR＝exp(係數)，95% CI 採 Wald 區間（常態近似）。",
      "事件數／係數數（EPV）≥ 10 為常用最低標準；截距不計入係數數。",
      "完全分離以啟發式偵測：任一係數 |B| ≥ 10 且 SE ≥ 5，或擬合機率全 > 0.99／全 < 0.01。",
      "診斷圖：Deviance 殘差 vs 擬合機率、Deviance 殘差 Q-Q（概似殘差分布僅近似常態，圖供模式檢查參考）。"
    )
  )
}

#' 迴歸模組共用：欄位驗證、完整觀測子集、類別層級修剪（內部）
#' 回傳 list(data = 子集後資料, warn = 缺值排除警示)
.zs_reg_frame <- function(data, outcome, covariates, label) {
  covariates <- unlist(covariates)
  if (is.null(outcome) || length(covariates) == 0L) {
    stop(label, "需要 outcome 與 covariates。", call. = FALSE)
  }
  if (anyDuplicated(covariates)) stop(label, "共變數不可重複。", call. = FALSE)
  need <- c(outcome, covariates)
  miss <- setdiff(need, names(data))
  if (length(miss)) {
    stop(label, "找不到欄位：", paste(miss, collapse = "、"), call. = FALSE)
  }
  ok <- stats::complete.cases(data[, need, drop = FALSE])
  warn <- character(0)
  if (any(!ok)) {
    warn <- sprintf("%s排除 %d 筆模型變數有缺值的列（n = %d）。",
                    label, sum(!ok), sum(ok))
  }
  d <- data[ok, , drop = FALSE]
  for (v in covariates) {
    if (is.factor(d[[v]])) d[[v]] <- droplevels(d[[v]])
  }
  list(data = d, warn = warn)
}

#' Breusch-Pagan 檢定（基礎 R 手算；學生化前、經典版）（內部）
.zs_bp_test <- function(fit) {
  e2 <- stats::residuals(fit)^2
  X <- stats::model.matrix(fit)
  aux <- stats::lm.fit(X, e2)
  # n·R²＝n·(1 − RSS/TSS)；TSS 以 e² 對其均值（含截距）計算
  n <- length(e2)
  tss <- sum((e2 - mean(e2))^2)
  rss <- sum(aux$residuals^2)
  r2 <- 1 - rss / tss
  stat <- n * r2
  df <- ncol(X) - 1L
  list(statistic = stat, df = df,
       p.value = stats::pchisq(stat, df, lower.tail = FALSE))
}

#' VIF：設計矩陣欄位對其餘欄位的輔助迴歸（內部）
.zs_vif <- function(fit) {
  X <- stats::model.matrix(fit)
  if (ncol(X) <= 2L) {
    return(data.frame(term = colnames(X)[-1], vif = 1,
                      stringsAsFactors = FALSE))
  }
  vif_one <- function(j) {
    y <- X[, j]
    others <- X[, -c(1L, j), drop = FALSE]   # 第 1 欄是截距，輔助迴歸自帶截距
    aux <- stats::lm.fit(cbind(1, others), y)
    tss <- sum((y - mean(y))^2)
    rss <- sum(aux$residuals^2)
    1 / (rss / tss)
  }
  data.frame(term = colnames(X)[-1],
             vif = round(vapply(seq_len(ncol(X))[-1], vif_one, numeric(1)), 4),
             stringsAsFactors = FALSE)
}
