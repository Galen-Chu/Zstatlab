# SPDX-License-Identifier: MIT
# P3-01 M5 相關分析（FR-16）：依規則集 R1/R2 選 Pearson/Spearman，回傳 list(tables, plots, warnings, methods)。

#' 相關分析（FR-16）
#'
#' 對 \code{spec$vars} 中的連續變數做兩兩相關分析。檢定由規則集 R1/R2 選擇
#' （兩變數偏態絕對值皆 < 1 且離群值 ≤ 5% → Pearson，否則 Spearman），
#' 每對以配對完整觀測計算，p 值另提供 Benjamini-Hochberg q 值。
#'
#' @param data 分析資料（data.frame；類別欄位已依 schema 建 factor）
#' @param spec config.resolved.json 的 modules.correlation 區塊（vars）
#' @return list(tables, plots, warnings, methods)
#' @export
zs_correlation <- function(data, spec) {
  rules <- zs_load_rules()
  vars <- unlist(spec$vars)

  for (v in vars) {
    x <- data[[v]]
    if (is.null(x)) stop("相關分析找不到變數：", v, call. = FALSE)
    if (!is.numeric(x)) stop("相關分析變數必須是連續數值：", v, call. = FALSE)
  }

  warn <- character(0)
  pairs <- utils::combn(vars, 2L, simplify = FALSE)
  rows <- list()

  for (pr in pairs) {
    xv <- data[[pr[1]]]
    yv <- data[[pr[2]]]
    ok <- stats::complete.cases(xv, yv)
    n <- sum(ok)
    xc <- xv[ok]
    yc <- yv[ok]

    if (n < 3L) {
      warn <- c(warn, sprintf(
        "變數對 %s／%s 的完整觀測僅 %d 筆（需 ≥ 3），無法計算相關係數。",
        pr[1], pr[2], n))
      rows[[length(rows) + 1L]] <- data.frame(
        變數1 = pr[1], 變數2 = pr[2], n = n,
        檢定 = "—", 相關係數 = NA_real_,
        `95% CI 下限` = NA_real_, `95% CI 上限` = NA_real_,
        p值 = NA_real_, 規則 = "完整觀測不足",
        stringsAsFactors = FALSE, check.names = FALSE)
      next
    }
    if (stats::sd(xc) == 0 || stats::sd(yc) == 0) {
      warn <- c(warn, sprintf(
        "變數 %s／%s 其中之一為常數，相關係數無法定義，已留空。",
        pr[1], pr[2]))
      rows[[length(rows) + 1L]] <- data.frame(
        變數1 = pr[1], 變數2 = pr[2], n = n,
        檢定 = "—", 相關係數 = NA_real_,
        `95% CI 下限` = NA_real_, `95% CI 上限` = NA_real_,
        p值 = NA_real_, 規則 = "常數變數",
        stringsAsFactors = FALSE, check.names = FALSE)
      next
    }

    sel <- zs_select_correlation(xc, yc, rules)
    # Spearman 有連結時 cor.test 會印「無法計算精確 p 值」訊息，改用漸近近似，屬正常行為
    tt <- suppressWarnings(stats::cor.test(xc, yc, method = sel$test))
    has_ci <- sel$test == "pearson"
    rows[[length(rows) + 1L]] <- data.frame(
      變數1 = pr[1], 變數2 = pr[2], n = n,
      檢定 = .corr_label(sel$test),
      相關係數 = unname(tt$estimate),
      `95% CI 下限` = if (has_ci) tt$conf.int[1] else NA_real_,
      `95% CI 上限` = if (has_ci) tt$conf.int[2] else NA_real_,
      p值 = tt$p.value,
      規則 = sel$trace,
      stringsAsFactors = FALSE, check.names = FALSE
    )
  }

  tab <- do.call(rbind, rows)
  tab$q值 <- if (any(!is.na(tab$p值))) {
    stats::p.adjust(tab$p值, method = "BH")
  } else {
    rep(NA_real_, nrow(tab))
  }
  tab <- tab[, c("變數1", "變數2", "n", "檢定", "相關係數",
                 "95% CI 下限", "95% CI 上限", "p值", "q值", "規則")]

  plots <- list()
  for (i in seq_len(nrow(tab))) {
    xv <- data[[tab$變數1[i]]]
    yv <- data[[tab$變數2[i]]]
    ok <- stats::complete.cases(xv, yv)
    d <- data.frame(x = as.numeric(xv[ok]), y = as.numeric(yv[ok]))
    p <- ggplot2::ggplot(d, ggplot2::aes(x = .data[["x"]], y = .data[["y"]])) +
      ggplot2::geom_point(alpha = 0.55, colour = "grey30", na.rm = TRUE)
    ttl <- if (is.na(tab$相關係數[i])) {
      sprintf("%s × %s（無法計算）", tab$變數1[i], tab$變數2[i])
    } else {
      sprintf("%s × %s（%s r = %.3f）",
              tab$變數1[i], tab$變數2[i], tab$檢定[i], tab$相關係數[i])
    }
    # Pearson 加直線（線性關係的視覺對照）；Spearman 不加，避免暗示線性
    if (!is.na(tab$相關係數[i]) && tab$檢定[i] == .corr_label("pearson")) {
      p <- p + ggplot2::geom_smooth(method = "lm", se = FALSE,
                                    colour = "firebrick", linewidth = 0.7)
    }
    p <- p + ggplot2::labs(title = ttl, x = tab$變數1[i], y = tab$變數2[i])
    plots[[paste0(tab$變數1[i], "__x__", tab$變數2[i])]] <- p
  }

  methods <- c(
    sprintf("相關分析依規則集 v%s 的 R1/R2 選擇係數：兩變數偏態絕對值皆 < %.1f 且離群值比例皆 ≤ %.0f%% 時用 Pearson 積差相關，否則用 Spearman 等級相關；每對的判斷依據見表中「規則」欄。",
            rules$version, rules$thresholds$skew_abs_max,
            100 * rules$thresholds$outlier_prop_max),
    "每對變數以配對完整觀測計算（n 見表）；同一張表的多個檢定提供原始 p 與 Benjamini-Hochberg q 值。",
    "Pearson 的 95% 信賴區間以 Fisher z 轉換計算；Spearman 無對應的封閉解區間，欄位留空。",
    "散布圖中的直線僅在選用 Pearson 時加上（線性關係對照），Spearman 不畫線。"
  )

  list(
    tables = list(correlation = tab, matrix = .zs_corr_matrix(tab, vars)),
    plots = plots,
    warnings = warn,
    methods = methods
  )
}

#' 下三角相關係數矩陣表（內部）
.zs_corr_matrix <- function(tab, vars) {
  m <- matrix("", nrow = length(vars), ncol = length(vars),
              dimnames = list(vars, vars))
  for (i in seq_along(vars)) m[i, i] <- "1"
  for (i in seq_len(nrow(tab))) {
    r <- match(tab$變數1[i], vars)
    c <- match(tab$變數2[i], vars)
    cell <- if (is.na(tab$相關係數[i])) "—" else sprintf("%.3f", tab$相關係數[i])
    m[max(r, c), min(r, c)] <- cell
  }
  d <- data.frame(變數 = vars, stringsAsFactors = FALSE, check.names = FALSE)
  for (j in seq_along(vars)) d[[vars[j]]] <- m[, j]
  d
}
