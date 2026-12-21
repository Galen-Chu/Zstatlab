# SPDX-License-Identifier: GPL-3.0-or-later
# P1-11 M8 ROC（固定時間點）：單一指標與模型 AUC、DeLong 比較、樣本內估計標註。
# P3-05 時間相依 ROC 敏感性分析：timeROC（IPCW 加權處理設限者）。

#' ROC 分析（M8，固定時間點二元化結果＋時間相依敏感性分析）
#'
#' 對每個預測指標與多變數 logistic 模型計算 ROC／AUC（含 DeLong 95% CI），
#' 並以 DeLong 檢定比較指標與模型。方向以 pROC direction = "auto" 決定
#' （依中位數自動定向，結果大於等於 0.5 之慣例與原型一致）。
#' modules.roc.time_dependent.enabled = true 時，另以 timeROC 計算
#' 累積／動態（cumulative/dynamic）AUC（marginal IPCW 加權，設限者加權處理）。
#'
#' @param data 分析資料
#' @param spec modules.roc 區塊（outcome、predictors、model、time_dependent）
#' @return list(tables, plots, warnings, methods)
#' @export
zs_roc <- function(data, spec) {
  outcome_v <- spec$outcome
  predictors <- spec$predictors
  model_vars <- spec$model
  td <- spec$time_dependent
  need <- unique(c(outcome_v, predictors, model_vars))
  miss <- setdiff(need, names(data))
  if (length(miss)) {
    stop("ROC 模組找不到欄位：", paste(miss, collapse = "、"), call. = FALSE)
  }

  ok <- !is.na(data[[outcome_v]]) & stats::complete.cases(data[, need, drop = FALSE])
  n_censored <- sum(is.na(data[[outcome_v]]))
  d <- data[ok, , drop = FALSE]
  y <- as.integer(as.character(d[[outcome_v]]))
  if (!all(y %in% c(0L, 1L))) {
    stop("ROC 的結果變數必須是 0／1：", outcome_v, call. = FALSE)
  }

  warn <- character(0)
  if (n_censored > 0) {
    warn <- c(warn, sprintf(
      "結果變數 %s 有 %d 筆缺值（固定時間點前即設限者），已自固定時間點 ROC 排除（時間相依分析以 IPCW 加權處理）。",
      outcome_v, n_censored))
  }

  # model 可為空（schema 預設 []）：僅分析單一指標，無模型列與 DeLong 比較
  has_model <- length(model_vars) > 0L
  fit <- NULL
  roc_model <- NULL
  if (has_model) {
    fml_rhs <- paste0("`", model_vars, "`", collapse = " + ")
    fml <- stats::as.formula(paste0("`", outcome_v, "` ~ ", fml_rhs))
    fit <- stats::glm(fml, data = d, family = stats::binomial())
    roc_model <- pROC::roc(y, stats::fitted(fit), levels = c(0, 1),
                           direction = "auto", quiet = TRUE)
  }

  rows <- list()
  curves <- list()
  for (pv in predictors) {
    roc_p <- pROC::roc(y, as.numeric(d[[pv]]), levels = c(0, 1),
                       direction = "auto", quiet = TRUE)
    ci_p <- as.numeric(pROC::ci.auc(roc_p, method = "delong"))
    cmp <- if (is.null(roc_model)) NULL else suppressWarnings(
      pROC::roc.test(roc_p, roc_model, method = "delong"))
    rows[[length(rows) + 1L]] <- data.frame(
      指標 = pv, 類型 = "單一指標", n = length(y),
      AUC = as.numeric(pROC::auc(roc_p)),
      CI_95下限 = ci_p[1], CI_95上限 = ci_p[3],
      `DeLong p（與模型比較）` = if (is.null(cmp)) NA_real_ else as.numeric(cmp$p.value),
      stringsAsFactors = FALSE, check.names = FALSE
    )
    curves[[length(curves) + 1L]] <- roc_p
  }
  if (has_model) {
    ci_m <- as.numeric(pROC::ci.auc(roc_model, method = "delong"))
    rows[[length(rows) + 1L]] <- data.frame(
      指標 = paste0("模型（", paste(model_vars, collapse = "＋"), "）"),
      類型 = "多變數模型", n = length(y),
      AUC = as.numeric(pROC::auc(roc_model)),
      CI_95下限 = ci_m[1], CI_95上限 = ci_m[3],
      `DeLong p（與模型比較）` = NA_real_,
      stringsAsFactors = FALSE, check.names = FALSE
    )
  }
  auc_tab <- do.call(rbind, rows)

  if (has_model) curves[[length(curves) + 1L]] <- roc_model
  lab <- sprintf("%s  AUC %.3f", auc_tab$指標, auc_tab$AUC)
  names(curves) <- lab
  p <- pROC::ggroc(curves, legacy.axes = TRUE, linewidth = 1) +
    ggplot2::geom_abline(linetype = 2, colour = "grey60") +
    ggplot2::labs(
      x = "1 − 特異度", y = "敏感度", colour = NULL,
      caption = sprintf(paste0("n = %d（排除固定時間點前即設限者）。",
                              "AUC 為樣本內估計，未經交叉驗證；設限者已排除。"),
                        length(y))) +
    ggplot2::theme(legend.position = "inside",
                   legend.position.inside = c(0.68, 0.15))

  at <- if (!is.null(td) && !is.null(td$at)) paste(unlist(td$at), collapse = "、") else "—"
  methods <- c(
    sprintf("固定時間點 ROC：結果變數 %s（衍生變數，固定時間點前設限者為缺值並排除）。", outcome_v),
    "AUC 以 pROC 計算，95% CI 採 DeLong 法；指標與模型之比較採 DeLong 檢定。",
    if (has_model) "模型為 logistic 迴歸之預測機率；AUC 為樣本內估計，未經交叉驗證。"
    else "未設定多變數模型（model 為空），僅分析單一指標。"
  )
  tables <- list(auc = auc_tab)
  plots <- list(roc = p)
  cv_folds_tab <- NULL

  cv <- spec$cross_validation
  if (!is.null(cv) && isTRUE(cv$enabled)) {
    if (length(model_vars) == 0L) {
      warn <- c(warn, "交叉驗證僅適用於多變數模型（model 未設定），已略過。")
    } else {
      folds <- if (is.null(cv$folds)) 5L else as.integer(cv$folds)
      seed <- if (is.null(spec$seed)) 2026L else as.integer(spec$seed)
      cvr <- .zs_cv_auc(d, y, outcome_v, model_vars, folds, seed)
      # auc 表加估計方式欄，並附交叉驗證（袋外）模型列
      auc_tab$估計方式 <- "樣本內"
      cv_row <- data.frame(
        指標 = auc_tab$指標[auc_tab$類型 == "多變數模型"][1],
        類型 = "多變數模型", n = length(y),
        AUC = cvr$auc, CI_95下限 = cvr$ci[1], CI_95上限 = cvr$ci[3],
        `DeLong p（與模型比較）` = NA_real_,
        估計方式 = sprintf("%d 折交叉驗證（袋外）", folds),
        stringsAsFactors = FALSE, check.names = FALSE
      )
      tables$auc <- rbind(auc_tab, cv_row)
      cv_folds_tab <- cvr$folds_tab
      tables$calibration <- cvr$calibration_tab
      tables$calibration_summary <- cvr$calibration_summary
      plots$calibration <- cvr$calibration_plot
      warn <- c(warn, cvr$warnings)
      methods <- c(methods, cvr$methods)
    }
  }

  if (!is.null(td) && isTRUE(td$enabled)) {
    td_res <- .zs_time_dependent_roc(
      data = data, td = td, predictors = predictors,
      model_vars = model_vars, main_fit = fit
    )
    tables$td_auc <- td_res$table
    plots$td_auc <- td_res$plot
    warn <- c(warn, td_res$warnings)
    methods <- c(methods, td_res$methods)
  } else {
    methods <- c(methods, "時間相依 ROC（敏感性分析）未啟用。")
  }

  if (!is.null(cv_folds_tab)) tables$cv_folds <- cv_folds_tab

  list(
    tables = tables,
    plots = plots,
    warnings = warn,
    methods = methods
  )
}

#' 時間相依 ROC 敏感性分析（cumulative/dynamic AUC，IPCW 加權）（內部）
.zs_time_dependent_roc <- function(data, td, predictors, model_vars, main_fit) {
  time_v <- td$time
  event_v <- td$event
  at <- unlist(td$at)
  need_td <- unique(c(time_v, event_v, predictors, model_vars))
  miss <- setdiff(need_td, names(data))
  if (length(miss)) {
    stop("時間相依 ROC 找不到欄位：", paste(miss, collapse = "、"), call. = FALSE)
  }
  ok <- stats::complete.cases(data[, need_td, drop = FALSE])
  d <- data[ok, , drop = FALSE]
  T_ <- as.numeric(d[[time_v]])
  delta_ <- as.integer(as.character(d[[event_v]]))
  bad_ev <- setdiff(unique(delta_[!is.na(delta_)]), c(0L, 1L))
  if (length(bad_ev)) {
    stop("時間相依 ROC 的事件欄位必須是 0／1：", event_v, call. = FALSE)
  }
  if (any(at >= max(T_))) {
    stop("時間相依 ROC 的評估時間點需小於最大觀測時間（", round(max(T_), 1), "）。",
         call. = FALSE)
  }
  # timeROC 內部以未命名空間的 Surv() 呼叫——需要 survival 在搜尋路徑上
  if (!requireNamespace("survival", quietly = TRUE)) {
    stop("時間相依 ROC 需要 survival 套件。", call. = FALSE)
  }
  if (!"package:survival" %in% search()) {
    suppressPackageStartupMessages(attachNamespace("survival"))
  }

  # 模型標記：沿用固定時間點主分析模型，對全體（含設限者）預測機率
  markers <- lapply(predictors, function(pv) as.numeric(d[[pv]]))
  names(markers) <- predictors
  markers[[paste0("模型（", paste(model_vars, collapse = "＋"), "）")]] <-
    as.numeric(stats::predict(main_fit, newdata = d, type = "response"))

  run_one <- function(marker, at) {
    tr <- timeROC::timeROC(T = T_, delta = delta_, marker = marker,
                           cause = 1, times = at,
                           weighting = "marginal", iid = TRUE)
    # 回傳向量含固定的 t=0 前導元素（NA），只取要求的時間點
    idx <- match(at, tr$times)
    auc <- unname(tr$AUC)[idx]
    se <- unname(tr$inference$vect_sd_1)[idx]
    list(auc = auc, se = se)
  }

  warn <- character(0)
  rows <- list()
  for (nm in names(markers)) {
    r <- run_one(markers[[nm]], at)
    flipped <- FALSE
    # 與主分析 direction="auto" 慣例一致：平均 AUC < 0.5 時反轉標記方向
    if (mean(r$auc, na.rm = TRUE) < 0.5) {
      r <- run_one(-markers[[nm]], at)
      flipped <- TRUE
    }
    rows[[length(rows) + 1L]] <- data.frame(
      指標 = nm, 時間點 = at, n = length(T_), AUC = r$auc,
      標準誤 = r$se,
      CI_95下限 = r$auc - stats::qnorm(0.975) * r$se,
      CI_95上限 = r$auc + stats::qnorm(0.975) * r$se,
      方向 = if (flipped) "已反轉（原標記值越大風險越低）" else "原始",
      stringsAsFactors = FALSE, check.names = FALSE
    )
  }
  tab <- do.call(rbind, rows)

  pd <- tab
  pd$下限 <- pmax(pd$CI_95下限, 0)
  pd$上限 <- pmin(pd$CI_95上限, 1)
  p <- ggplot2::ggplot(pd, ggplot2::aes(x = .data[["時間點"]], y = .data[["AUC"]],
                                        colour = .data[["指標"]])) +
    ggplot2::geom_hline(yintercept = 0.5, linetype = "dashed", colour = "grey55") +
    ggplot2::geom_pointrange(ggplot2::aes(ymin = .data[["下限"]],
                                          ymax = .data[["上限"]]),
                             linewidth = 0.6, size = 0.35) +
    ggplot2::coord_cartesian(ylim = c(0, 1)) +
    ggplot2::labs(x = "評估時間點", y = "AUC（cumulative/dynamic）", colour = NULL,
                  caption = sprintf("n = %d（IPCW 加權，設限者纳入加權）", nrow(d))) +
    ggplot2::theme_minimal(base_size = 11) +
    ggplot2::theme(legend.position = "bottom")

  list(
    table = tab,
    plot = p,
    warnings = warn,
    methods = c(
      sprintf("時間相依 ROC 敏感性分析：cumulative/dynamic AUC，以 timeROC 計算，marginal（Kaplan-Meier）IPCW 加權處理設限者，cause = 1；評估時間點：%s；n = %d。",
              paste(at, collapse = "、"), nrow(d)),
      "AUC 的 95% CI 以 iid 標準誤常態近似（AUC ± 1.96×SE）。",
      "模型的標記沿用固定時間點主分析之 logistic 預測機率，套用至全體（含設限者）。",
      "與主分析相同採自動定向：平均 AUC < 0.5 之標記已反轉（見「方向」欄）。"
    )
  )
}

#' 分層 k 折交叉驗證：袋外 AUC 與校準（FR-13）（內部）
#'
#' 依結果變數分層抽折（各折事件率平衡），折分配由種子決定（可重現）。
#' 彙集袋外預測機率後計 AUC（DeLong 95% CI）、十分位校準曲線、
#' 校準截距／斜率（袋外 logit 重新配適 logistic）與 Brier 分數。
.zs_cv_auc <- function(d, y, outcome_v, model_vars, folds, seed) {
  if (folds > min(table(y))) {
    stop("交叉驗證折數（", folds, "）不可超過較少類別的觀測數（", min(table(y)), "）。", call. = FALSE)
  }
  set.seed(seed)
  fold_of <- integer(length(y))
  for (lv in c(1L, 0L)) {
    idx <- sample(which(y == lv))
    fold_of[idx] <- (seq_along(idx) - 1L) %% folds + 1L
  }

  rhs <- paste0("`", model_vars, "`", collapse = " + ")
  fml <- stats::as.formula(paste0(".zs_y ~ ", rhs))
  dd <- d
  dd$.zs_y <- y
  oof <- rep(NA_real_, length(y))
  fold_rows <- list()
  warn <- character(0)
  for (f in seq_len(folds)) {
    is_test <- fold_of == f
    fit <- stats::glm(fml, family = stats::binomial(), data = dd[!is_test, , drop = FALSE])
    oof[is_test] <- stats::predict(fit, newdata = dd[is_test, , drop = FALSE],
                                   type = "response")
    yt <- y[is_test]
    pt <- oof[is_test]
    fold_rows[[f]] <- data.frame(
      折 = f,
      訓練n = sum(!is_test), 檢定n = sum(is_test), 檢定事件數 = sum(yt),
      AUC = if (length(unique(yt)) < 2L) NA_real_ else
        as.numeric(pROC::auc(pROC::roc(yt, pt, levels = c(0, 1),
                                       direction = "auto", quiet = TRUE))),
      stringsAsFactors = FALSE, check.names = FALSE
    )
  }
  folds_tab <- do.call(rbind, fold_rows)
  if (anyNA(folds_tab$AUC)) {
    warn <- c(warn, "有折的檢定集僅含單一結果類別，該折 AUC 留空（袋外彙集不受影響）。")
  }

  roc_oof <- pROC::roc(y, oof, levels = c(0, 1), direction = "auto", quiet = TRUE)
  ci_oof <- as.numeric(pROC::ci.auc(roc_oof, method = "delong"))

  # ---- 校準（FR-13）：十分位分組＋校準截距／斜率＋Brier ----
  n <- length(y)
  bin <- pmin(ceiling(rank(oof, ties.method = "first") / n * 10), 10L)
  cal_rows <- lapply(sort(unique(bin)), function(b) {
    i <- bin == b
    data.frame(
      十分位組 = b, n = sum(i),
      預測機率均值 = mean(oof[i]),
      觀察事件率 = mean(y[i]),
      stringsAsFactors = FALSE, check.names = FALSE
    )
  })
  cal_tab <- do.call(rbind, cal_rows)
  eps <- 1e-5
  lp <- stats::qlogis(pmin(pmax(oof, eps), 1 - eps))
  cal_fit <- stats::glm(y ~ lp, family = stats::binomial())
  brier <- mean((oof - y)^2)

  cal_summary <- data.frame(
    指標 = c("袋外 AUC", "校準截距（理想 = 0）", "校準斜率（理想 = 1）", "Brier 分數（越小越好）"),
    值 = c(round(as.numeric(pROC::auc(roc_oof)), 6),
           round(unname(stats::coef(cal_fit)[1]), 4),
           round(unname(stats::coef(cal_fit)[2]), 4),
           round(brier, 6)),
    stringsAsFactors = FALSE
  )

  se_bin <- with(cal_tab, sqrt(觀察事件率 * (1 - 觀察事件率) / n))
  p_cal <- ggplot2::ggplot(cal_tab,
                           ggplot2::aes(x = .data[["預測機率均值"]],
                                        y = .data[["觀察事件率"]])) +
    ggplot2::geom_abline(intercept = 0, slope = 1, linetype = "dashed", colour = "grey55") +
    ggplot2::geom_pointrange(ggplot2::aes(ymin = .data[["觀察事件率"]] - 1.96 * se_bin,
                                          ymax = .data[["觀察事件率"]] + 1.96 * se_bin),
                             linewidth = 0.6, size = 0.3, colour = "grey20") +
    ggplot2::labs(x = "袋外預測機率（十分位均值）", y = "觀察事件率",
                  caption = sprintf("校準斜率 %.3f、截距 %.3f、Brier %.4f（%d 折袋外預測）",
                                    cal_summary$值[3], cal_summary$值[2], brier, folds)) +
    ggplot2::theme_minimal(base_size = 11)

  list(
    auc = as.numeric(pROC::auc(roc_oof)), ci = ci_oof,
    folds_tab = folds_tab,
    calibration_tab = cal_tab, calibration_summary = cal_summary,
    calibration_plot = p_cal,
    warnings = warn,
    methods = c(
      sprintf("交叉驗證（FR-13）：%d 折、分層抽折（依結果變數平衡事件率），折分配種子＝project.seed（%d），可重現。", folds, seed),
      "袋外（out-of-fold）預測機率彙集後以 pROC 計 AUC 與 DeLong 95% CI；單一指標不涉配適，維持樣本內 AUC。",
      "校準：十分位分組之觀察事件率 vs 預測均值；校準截距／斜率以袋外 logit 重新配適 logistic 估計（理想：截距 0、斜率 1）；另附 Brier 分數。"
    )
  )
}
