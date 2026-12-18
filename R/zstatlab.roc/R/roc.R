# SPDX-License-Identifier: GPL-3.0-or-later
# P1-11 M8 ROC（固定時間點）：單一指標與模型 AUC、DeLong 比較、樣本內估計標註。
# 時間相依 ROC（以加權處理設限者）於階段 3 實作。

#' ROC 分析（M8，固定時間點二元化結果）
#'
#' 對每個預測指標與多變數 logistic 模型計算 ROC／AUC（含 DeLong 95% CI），
#' 並以 DeLong 檢定比較指標與模型。方向以 pROC direction = "auto" 決定
#' （依中位數自動定向，結果大於等於 0.5 之慣例與原型一致）。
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
      "結果變數 %s 有 %d 筆缺值（固定時間點前即設限者），已自 ROC 分析排除。",
      outcome_v, n_censored))
  }
  if (!is.null(td) && isTRUE(td$enabled)) {
    warn <- c(warn, "時間相依 ROC 將於階段 3 實作；本次僅提供固定時間點 ROC。")
  }

  fml_rhs <- paste0("`", model_vars, "`", collapse = " + ")
  fml <- stats::as.formula(paste0("`", outcome_v, "` ~ ", fml_rhs))
  fit <- stats::glm(fml, data = d, family = stats::binomial())
  roc_model <- pROC::roc(y, stats::fitted(fit), levels = c(0, 1),
                         direction = "auto", quiet = TRUE)

  rows <- list()
  curves <- list()
  for (pv in predictors) {
    roc_p <- pROC::roc(y, as.numeric(d[[pv]]), levels = c(0, 1),
                       direction = "auto", quiet = TRUE)
    ci_p <- as.numeric(pROC::ci.auc(roc_p, method = "delong"))
    cmp <- suppressWarnings(
      pROC::roc.test(roc_p, roc_model, method = "delong"))
    rows[[length(rows) + 1L]] <- data.frame(
      指標 = pv, 類型 = "單一指標", n = length(y),
      AUC = as.numeric(pROC::auc(roc_p)),
      CI_95下限 = ci_p[1], CI_95上限 = ci_p[3],
      `DeLong p（與模型比較）` = as.numeric(cmp$p.value),
      stringsAsFactors = FALSE, check.names = FALSE
    )
    curves[[length(curves) + 1L]] <- roc_p
  }
  ci_m <- as.numeric(pROC::ci.auc(roc_model, method = "delong"))
  rows[[length(rows) + 1L]] <- data.frame(
    指標 = paste0("模型（", paste(model_vars, collapse = "＋"), "）"),
    類型 = "多變數模型", n = length(y),
    AUC = as.numeric(pROC::auc(roc_model)),
    CI_95下限 = ci_m[1], CI_95上限 = ci_m[3],
    `DeLong p（與模型比較）` = NA_real_,
    stringsAsFactors = FALSE, check.names = FALSE
  )
  auc_tab <- do.call(rbind, rows)

  curves[[length(curves) + 1L]] <- roc_model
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
  list(
    tables = list(auc = auc_tab),
    plots = list(roc = p),
    warnings = warn,
    methods = c(
      sprintf("固定時間點 ROC：結果變數 %s（衍生變數，固定時間點前設限者為缺值並排除）。", outcome_v),
      "AUC 以 pROC 計算，95% CI 採 DeLong 法；指標與模型之比較採 DeLong 檢定。",
      "模型為 logistic 迴歸之預測機率；AUC 為樣本內估計，未經交叉驗證。",
      sprintf("時間相依 ROC 評估時間點（敏感性分析，階段 3 實作）：%s。", at)
    )
  )
}
