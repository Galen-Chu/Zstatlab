# SPDX-License-Identifier: MIT
# P1-06 檢定選擇規則引擎：門檻一律由 spec/test_selection_rules.yaml 讀取，不寫死在程式中。

#' 載入檢定選擇規則集
#' @param path 規則集 YAML 路徑（預設 spec/test_selection_rules.yaml；找不到時依序往上層目錄找）
#' @export
zs_load_rules <- function(path = "spec/test_selection_rules.yaml") {
  candidates <- c(
    path,
    file.path("..", path), file.path("..", "..", path),
    file.path("..", "..", "..", path), file.path("..", "..", "..", "..", path)
  )
  hit <- candidates[vapply(candidates, file.exists, logical(1))]
  if (length(hit) == 0L) {
    stop("找不到檢定選擇規則集：", path, call. = FALSE)
  }
  yaml::read_yaml(hit[[1L]])
}

#' 樣本偏態（type 2，與 e1071::skewness(type = 2) 相同；自行實作避免相依）
#' @export
zs_skewness <- function(x) {
  x <- as.numeric(x[!is.na(x)])
  n <- length(x)
  if (n < 3) return(0)
  m2 <- mean((x - mean(x))^2)
  m3 <- mean((x - mean(x))^3)
  if (m2 <= 0 || !is.finite(m3)) return(0)
  g1 <- m3 / m2^1.5
  g1 * sqrt(n * (n - 1)) / (n - 2)
}

#' 離群值比例：超出四分位距 k 倍（k 由規則集 outlier_iqr_k 提供）
zs_outlier_prop <- function(x, k = 1.5) {
  x <- as.numeric(x[!is.na(x)])
  if (length(x) < 4) return(0)
  q <- stats::quantile(x, c(0.25, 0.75))
  iqr <- q[[2]] - q[[1]]
  if (iqr <= 0) return(0)
  mean(x < q[[1]] - k * iqr | x > q[[2]] + k * iqr)
}

#' Shapiro-Wilk p 值（n<3 視為無證據→1；n>5000 不適用→1）
zs_shapiro_p <- function(x) {
  x <- as.numeric(x[!is.na(x)])
  n <- length(x)
  if (n < 3 || n > 5000) return(1)
  tryCatch(stats::shapiro.test(x)$p.value, error = function(e) 1)
}

#' 計算各組的資料性質（配對設計時 x 傳入配對差值）
zs_group_properties <- function(x, group, thresholds) {
  ok <- !is.na(x) & !is.na(group)
  x <- x[ok]
  group <- droplevels(as.factor(group[ok]))
  k <- thresholds$outlier_iqr_k
  by_group <- split(x, group)
  n_by_group <- vapply(by_group, length, integer(1))
  skew_by_group <- vapply(by_group, zs_skewness, numeric(1))
  outlier_by_group <- vapply(by_group, function(v) zs_outlier_prop(v, k), numeric(1))
  shapiro_by_group <- vapply(by_group, zs_shapiro_p, numeric(1))
  iqr_by_group <- vapply(by_group, function(v) {
    q <- stats::quantile(v, c(0.25, 0.75))
    unname(q[[2]] - q[[1]])
  }, numeric(1))
  # 穩健變異數比＝（組間 IQR 最大／最小）²，與變異數同尺度（IQR 為 0 或單一組 → 1，不觸發）
  positive <- iqr_by_group[iqr_by_group > 0]
  var_ratio <- if (length(positive) >= 2L) (max(positive) / min(positive))^2 else 1
  list(
    n_by_group = n_by_group,
    n_min = min(n_by_group),
    skew_by_group = skew_by_group,
    skew_max_abs = max(abs(skew_by_group)),
    outlier_by_group = outlier_by_group,
    outlier_max = max(outlier_by_group),
    shapiro_by_group = shapiro_by_group,
    shapiro_min = min(shapiro_by_group),
    iqr_by_group = iqr_by_group,
    var_ratio = var_ratio
  )
}

#' 軌跡文字格式化：支援 {key}、{key:.2f}、{key:.3f}、{key:.0%}
zs_fmt_trace <- function(template, values) {
  # 先替換帶格式的（僅數值），再替換純 {key}；不對字串值做數值轉換
  out <- template
  for (key in names(values)) {
    v <- values[[key]]
    if (is.numeric(v)) {
      pats <- c(
        sprintf("{%s:.2f}", key), sprintf("{%s:.3f}", key),
        sprintf("{%s:.0f}", key), sprintf("{%s:.0%%}", key)
      )
      reps <- c(
        sprintf("%.2f", v), sprintf("%.3f", v),
        sprintf("%.0f", v), sprintf("%.0f%%", 100 * v)
      )
      hit <- vapply(pats, function(p) grepl(p, out, fixed = TRUE), logical(1))
      for (i in which(hit)) out <- gsub(pats[[i]], reps[[i]], out, fixed = TRUE)
    }
    out <- gsub(sprintf("{%s}", key), as.character(v), out, fixed = TRUE)
  }
  out
}

#' 檢定的繁中顯示名稱
#' @export
zs_test_label <- function(test) {
  labels <- c(
    welch_t = "Welch t 檢定",
    welch_anova = "Welch ANOVA",
    paired_t = "配對 t 檢定",
    wilcoxon_rank_sum = "Wilcoxon 秩和檢定",
    wilcoxon_signed_rank = "Wilcoxon 符號秩檢定",
    kruskal_wallis = "Kruskal-Wallis 檢定",
    chisq = "卡方檢定",
    fisher_exact = "Fisher 精確檢定",
    fisher_simulated = "Fisher 精確檢定（模擬 p 值）",
    mcnemar = "McNemar 檢定",
    mcnemar_exact = "精確 McNemar 檢定"
  )
  if (test %in% names(labels)) unname(labels[[test]]) else test
}

#' 連續變數：依規則集 C1–C4 選擇檢定
#'
#' @param x 數值向量（配對設計＝配對差值）
#' @param group 分組向量（配對設計可傳 NULL）
#' @param rules zs_load_rules() 的規則集
#' @param design independent_2｜independent_k｜paired
#' @param override 設定檔強制指定的檢定 id（NULL＝依規則）
#' @return list(test, trace, summary)
#' @export
zs_select_test <- function(x, group = NULL, rules,
                           design = c("independent_2", "independent_k", "paired"),
                           override = NULL) {
  design <- match.arg(design)
  if (!is.null(override)) {
    return(list(test = override, trace = "設定檔指定", summary = .summary_of(override)))
  }
  th <- rules$thresholds
  p <- zs_group_properties(x, if (is.null(group)) rep("A", length(x)) else group, th)
  n_min <- th$min_n
  skew_max <- th$skew_abs_max
  outlier_max <- th$outlier_prop_max
  small_n <- th$small_n
  alpha <- th$shapiro_alpha
  vr_max <- th$variance_ratio_max
  for (rule in rules$continuous) {
    id <- rule$id
    hit <- FALSE
    if (id == "C1") {
      hit <- p$n_min < n_min
    } else if (id == "C2V") {
      hit <- p$n_min >= n_min && p$var_ratio > vr_max
    } else if (id == "C2") {
      hit <- p$skew_max_abs >= skew_max || p$outlier_max > outlier_max
    } else if (id == "C3") {
      hit <- p$n_min < small_n && p$shapiro_min <= alpha
    } else if (id == "C4") {
      hit <- TRUE
    }
    if (!hit) next
    test <- rule$test[[design]]
    values <- c(
      list(n_min = p$n_min, min_n = n_min, skew_max = p$skew_max_abs,
           outlier_max = p$outlier_max, shapiro_min = p$shapiro_min,
           vr = p$var_ratio, vrmax = vr_max, test = zs_test_label(test)),
      th
    )
    return(list(test = test, trace = zs_fmt_trace(rule$trace, values), summary = rule$summary))
  }
  stop("規則集未涵蓋所有情況（找不到可用的規則）", call. = FALSE)
}

.summary_of <- function(test) {
  if (test %in% c("welch_t", "welch_anova", "paired_t")) "mean_sd" else "median_iqr"
}

#' 類別變數：依規則集 K1–K2 選擇檢定
#'
#' @param tab 列聯表（列＝變數層級、欄＝組別）
#' @param rules 規則集
#' @param yates 2×2 卡方是否使用 Yates 校正（statistics.chisq_yates）
#' @param design two_by_two｜larger｜paired
#' @return list(test, trace, yates)
#' @export
zs_select_categorical <- function(tab, rules,
                                  yates = TRUE,
                                  design = c("two_by_two", "larger", "paired")) {
  design <- match.arg(design)
  th <- rules$thresholds
  expected <- suppressWarnings(stats::chisq.test(as.matrix(tab))$expected)
  min_expected <- min(as.numeric(expected), na.rm = TRUE)
  for (rule in rules$categorical) {
    id <- rule$id
    hit <- if (id == "K1") min_expected >= th$expected_min else min_expected < th$expected_min
    if (!hit) next
    test <- rule$test[[design]]
    trace <- if (id == "K1") {
      sprintf("最小期望次數 %.1f ≥ %d → %s", min_expected, th$expected_min, zs_test_label(test))
    } else {
      sprintf("最小期望次數 %.1f < %d → %s", min_expected, th$expected_min, zs_test_label(test))
    }
    return(list(test = test, trace = trace, yates = yates))
  }
  stop("規則集未涵蓋所有情況", call. = FALSE)
}

#' 相關分析：依規則集 R1–R2 選擇相關係數
#'
#' @param x 數值向量
#' @param y 數值向量（與 x 成對）
#' @param rules 規則集
#' @param override 設定檔強制指定的方法 id（NULL＝依規則）
#' @return list(test, trace)
#' @export
zs_select_correlation <- function(x, y, rules, override = NULL) {
  if (!is.null(override)) {
    return(list(test = override, trace = "設定檔指定"))
  }
  th <- rules$thresholds
  ok <- !is.na(x) & !is.na(y)
  sx <- zs_skewness(x[ok])
  sy <- zs_skewness(y[ok])
  ox <- zs_outlier_prop(x[ok], th$outlier_iqr_k)
  oy <- zs_outlier_prop(y[ok], th$outlier_iqr_k)
  for (rule in rules$correlation) {
    hit <- if (rule$id == "R1") {
      max(abs(sx), abs(sy)) < th$skew_abs_max &&
        max(ox, oy) <= th$outlier_prop_max
    } else {
      TRUE
    }
    if (!hit) next
    trace <- if (rule$id == "R1") {
      sprintf("偏態 %.2f／%.2f（皆 < %.1f）且離群值 %.0f%%／%.0f%%（皆 ≤ %.0f%%）→ %s",
              sx, sy, th$skew_abs_max, 100 * ox, 100 * oy,
              100 * th$outlier_prop_max, .corr_label(rule$test))
    } else {
      sprintf("偏態 %.2f ≥ %.1f 或離群值 %.0f%% > %.0f%% → %s",
              max(abs(sx), abs(sy)), th$skew_abs_max,
              100 * max(ox, oy), 100 * th$outlier_prop_max, .corr_label(rule$test))
    }
    return(list(test = rule$test, trace = trace))
  }
  stop("規則集未涵蓋所有情況", call. = FALSE)
}

.corr_label <- function(test) {
  labels <- c(pearson = "Pearson 積差相關", spearman = "Spearman 等級相關")
  if (test %in% names(labels)) unname(labels[[test]]) else test
}
