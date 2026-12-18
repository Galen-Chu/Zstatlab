# SPDX-License-Identifier: MIT
# P1-08 M5 Table 1：依規則集選擇檢定（C1-C4/K1-K2），回傳 list(tables, plots, warnings, methods)。

#' 產生 Table 1（分組描述與比較）
#'
#' @param data 分析資料（data.frame；類別欄位已依 schema 建 factor）
#' @param spec config.resolved.json 的 modules.table_one 區塊（另含 statistics.chisq_yates 與 project.seed）
#' @return list(tables, plots, warnings, methods)
#' @export
zs_table_one <- function(data, spec) {
  rules <- zs_load_rules()
  th <- rules$thresholds
  sim_B <- 10000L
  for (r in rules$categorical) {
    if (!is.null(r$simulation$B)) sim_B <- as.integer(r$simulation$B)
  }

  group_col <- spec$group
  vars <- spec$vars
  show_p <- isTRUE(spec$show_p)
  show_smd <- isTRUE(spec$show_smd)
  paired <- isTRUE(spec$paired)
  yates <- if (is.null(spec$chisq_yates)) TRUE else isTRUE(spec$chisq_yates)
  seed <- if (is.null(spec$seed)) 2026L else as.integer(spec$seed)
  tests_override <- if (is.null(spec$tests)) list() else spec$tests

  g <- data[[group_col]]
  if (!is.factor(g)) g <- factor(g)
  g_levels <- levels(g)
  k <- length(g_levels)
  if (k < 2L) stop("Table 1 的分組變數需要至少兩組：", group_col, call. = FALSE)
  n_by_g <- table(g)

  warn <- character(0)
  if (paired) {
    warn <- c(warn, paste0(
      "配對 Table 1 需要配對識別欄位，規格未定義（見 OPEN_QUESTIONS.md），",
      "已改以獨立樣本檢定呈現。"))
  }

  methods <- c(
    sprintf("連續變數依規則集 v%s（C1–C4）選擇 Welch t／Welch ANOVA／無母數檢定，摘要呈現隨檢定別（平均±標準差或中位數 [IQR]）。", rules$version),
    "類別變數依最小期望次數選擇卡方（2×2 依 statistics.chisq_yates 使用 Yates 校正）或 Fisher 精確檢定（大表以模擬 p 值）。",
    "三組以上之連續變數 p 值採 Welch ANOVA（oneway.test），類別變數採卡方／Fisher。"
  )
  if (show_p) {
    methods <- c(methods, "p 值另以 Benjamini-Hochberg 法計算調整後 q 值。")
  }
  if (show_smd) {
    methods <- c(methods,
                 sprintf("標準化平均差（SMD）以合併變異數計算；|SMD| > %.1f 於警示列出組間不平衡。", th$smd_imbalance),
                 "三組以上時 SMD 欄位呈現各組兩兩比較中最大的 |SMD|。")
  }

  rows <- list()
  collected_p <- numeric(0)
  collected_var <- character(0)

  for (v in vars) {
    x <- data[[v]]
    if (is.null(x)) stop("Table 1 找不到變數：", v, call. = FALSE)
    override <- tests_override[[v]]
    first <- TRUE

    if (is.factor(x)) {
      tab <- table(x, g)
      is_2x2 <- all(dim(tab) == 2L)
      sel <- if (!is.null(override)) {
        list(test = override, trace = "設定檔指定", yates = yates)
      } else {
        zs_select_categorical(tab, rules, yates = yates,
                              design = if (is_2x2) "two_by_two" else "larger")
      }
      p <- switch(sel$test,
        chisq = suppressWarnings(
          stats::chisq.test(tab, correct = sel$yates && is_2x2))$p.value,
        fisher_exact = stats::fisher.test(tab)$p.value,
        fisher_simulated = {
          set.seed(seed)
          stats::fisher.test(tab, simulate.p.value = TRUE, B = sim_B)$p.value
        },
        NA_real_
      )
      col_tot <- colSums(tab)
      for (lv in levels(x)) {
        n_lv <- tab[lv, ]
        overall <- sum(n_lv)
        row <- data.frame(
          variable = v, category = lv,
          overall = sprintf("%d (%.1f%%)", overall, 100 * overall / sum(tab)),
          stringsAsFactors = FALSE, check.names = FALSE
        )
        for (gl in g_levels) {
          row[[gl]] <- sprintf("%d (%.1f%%)", tab[lv, gl], 100 * tab[lv, gl] / col_tot[gl])
        }
        if (show_smd && k >= 2) {
          ind <- as.integer(x == lv)
          row$smd <- .zs_smd(ind, g, pairwise_max = k > 2)
        }
        row$p <- if (first) .zs_p_format(p) else ""
        row$test <- if (first) zs_test_label(sel$test) else ""
        row$rule <- if (first) sel$trace else ""
        row$.first <- first
        rows[[length(rows) + 1L]] <- row
        first <- FALSE
      }
      if (any(tab == 0L)) {
        warn <- c(warn, sprintf("變數 %s 有零細格，已依規則選擇檢定。", v))
      }
    } else {
      design <- if (k == 2L) "independent_2" else "independent_k"
      sel <- zs_select_test(x, g, rules, design, override = override)
      p <- switch(sel$test,
        welch_t = stats::t.test(x ~ g, var.equal = FALSE)$p.value,
        welch_anova = stats::oneway.test(x ~ g, var.equal = FALSE)$p.value,
        wilcoxon_rank_sum = suppressWarnings(
          stats::wilcox.test(x ~ g)$p.value),
        kruskal_wallis = stats::kruskal.test(x ~ g)$p.value,
        NA_real_
      )
      summ <- sel$summary
      fmt_grp <- function(value) {
        if (summ == "mean_sd") {
          sprintf("%s ± %s", .zs_fmt(value$mean), .zs_fmt(value$sd))
        } else {
          sprintf("%s [%s, %s]", .zs_fmt(value$median),
                  .zs_fmt(value$q25), .zs_fmt(value$q75))
        }
      }
      by_g <- lapply(g_levels, function(gl) {
        xv <- x[g == gl]
        if (summ == "mean_sd") {
          list(mean = mean(xv, na.rm = TRUE), sd = stats::sd(xv, na.rm = TRUE))
        } else {
          q <- stats::quantile(xv, c(0.25, 0.5, 0.75), na.rm = TRUE)
          list(median = unname(q[["50%"]]), q25 = unname(q[["25%"]]), q75 = unname(q[["75%"]]))
        }
      })
      names(by_g) <- g_levels
      allv <- list(
        mean = mean(x, na.rm = TRUE), sd = stats::sd(x, na.rm = TRUE),
        median = stats::median(x, na.rm = TRUE),
        q25 = stats::quantile(x, 0.25, na.rm = TRUE),
        q75 = stats::quantile(x, 0.75, na.rm = TRUE)
      )
      category <- if (summ == "mean_sd") "平均 ± 標準差" else "中位數 [IQR]"
      row <- data.frame(
        variable = v, category = category,
        overall = fmt_grp(allv),
        stringsAsFactors = FALSE, check.names = FALSE
      )
      for (gl in g_levels) row[[gl]] <- fmt_grp(by_g[[gl]])
      if (show_smd && k >= 2) row$smd <- .zs_smd(x, g, pairwise_max = k > 2)
      row$p <- .zs_p_format(p)
      row$test <- zs_test_label(sel$test)
      row$rule <- sel$trace
      row$.first <- TRUE
      rows[[length(rows) + 1L]] <- row
      if (anyNA(x)) {
        warn <- c(warn, sprintf("變數 %s 有 %d 筆缺值，檢定以完整案例計算。", v, sum(is.na(x))))
      }
    }
    if (show_p && !is.na(p)) {
      collected_p <- c(collected_p, p)
      collected_var <- c(collected_var, v)
    }
  }

  tab_df <- do.call(rbind, rows)

  # FR-15 分布圖：連續變數直方圖＋依組別箱形圖；類別變數長條圖
  dist_plots <- list()
  for (v in vars) {
    x <- data[[v]]
    if (is.factor(x)) {
      dist_plots[[paste0("bar_", v)]] <- .zs_bar_plot(x, g, v)
    } else {
      ps <- .zs_hist_box_plot(x, g, v)
      dist_plots[[paste0("hist_", v)]] <- ps$hist
      dist_plots[[paste0("box_", v)]] <- ps$box
    }
  }
  qs <- rep("", nrow(tab_df))
  if (show_p && length(collected_p)) {
    q_adj <- stats::p.adjust(collected_p, method = "BH")
    for (i in seq_along(collected_var)) {
      idx <- which(tab_df$variable == collected_var[i] & tab_df$.first)
      qs[idx] <- .zs_p_format(q_adj[i])
    }
    tab_df$q <- qs
  }
  tab_df$.first <- NULL
  # 欄位順序：變數、分類、總計、各組、p、q、檢定、規則、SMD
  grp_cols <- g_levels
  fixed <- c("variable", "category", "overall", grp_cols,
             if (show_p) c("p", "q"), c("test", "rule"),
             if (show_smd) "smd")
  tab_df <- tab_df[, intersect(fixed, names(tab_df)), drop = FALSE]
  names(tab_df)[names(tab_df) == "variable"] <- "變數"
  names(tab_df)[names(tab_df) == "category"] <- "分類"
  names(tab_df)[names(tab_df) == "overall"] <- "總計"
  names(tab_df)[names(tab_df) == "p"] <- "p 值"
  names(tab_df)[names(tab_df) == "q"] <- "q 值（BH）"
  names(tab_df)[names(tab_df) == "test"] <- "檢定"
  names(tab_df)[names(tab_df) == "rule"] <- "規則"
  names(tab_df)[names(tab_df) == "smd"] <- "SMD"

  if (show_smd) {
    smd_num <- suppressWarnings(as.numeric(sub("（最大）$", "", tab_df[["SMD"]])))
    bad <- which(!is.na(smd_num) & abs(smd_num) > th$smd_imbalance)
    for (b in bad) {
      warn <- c(warn, sprintf("%s 的 SMD = %s > %.1f，組間不平衡。",
                              tab_df$變數[b], tab_df$SMD[b], th$smd_imbalance))
    }
  }

  list(
    tables = list(table_one = tab_df),
    plots = dist_plots,
    warnings = warn,
    methods = methods
  )
}

#' 連續變數：直方圖與依組別箱形圖（FR-15）
.zs_hist_box_plot <- function(x, g, v) {
  d <- data.frame(x = as.numeric(x), g = g)
  d <- d[stats::complete.cases(d), , drop = FALSE]
  hist <- ggplot2::ggplot(d, ggplot2::aes(x = .data[["x"]])) +
    ggplot2::geom_histogram(bins = 30, fill = "grey65", colour = "white") +
    ggplot2::labs(x = v, y = "人數")
  box <- ggplot2::ggplot(d, ggplot2::aes(x = .data[["g"]], y = .data[["x"]])) +
    ggplot2::geom_boxplot(fill = "grey85") +
    ggplot2::labs(x = NULL, y = v)
  list(hist = hist, box = box)
}

#' 類別變數：依組別並排長條圖（FR-15）
.zs_bar_plot <- function(x, g, v) {
  d <- data.frame(x = x, g = g)
  d <- d[stats::complete.cases(d), , drop = FALSE]
  ggplot2::ggplot(d, ggplot2::aes(x = .data[["x"]], fill = .data[["g"]])) +
    ggplot2::geom_bar(position = ggplot2::position_dodge(preserve = "single")) +
    ggplot2::labs(x = v, y = "人數", fill = NULL)
}

#' 數值呈現：整數型資料去小數、其餘一位小數
.zs_fmt <- function(v) {
  vapply(v, function(z) {
    if (is.na(z)) "NA" else if (abs(z - round(z)) < 1e-9) sprintf("%.0f", z) else sprintf("%.1f", z)
  }, character(1), USE.NAMES = FALSE)
}

#' p 值呈現
.zs_p_format <- function(p) {
  if (is.na(p)) "" else if (p < 0.001) "< 0.001" else sprintf("%.3f", p)
}

#' 標準化平均差（合併變異數）；pairwise_max=TRUE 時回傳各組兩兩比較最大 |SMD|
.zs_smd <- function(x, g, pairwise_max = FALSE) {
  ok <- !is.na(x)
  x <- x[ok]; g <- droplevels(as.factor(g[ok]))
  lv <- levels(g)
  if (length(lv) < 2L) return(NA_character_)
  one <- function(a, b) {
    xa <- x[g == a]; xb <- x[g == b]
    va <- stats::var(xa); vb <- stats::var(xb)
    pooled <- sqrt((va + vb) / 2)
    if (pooled <= 0) return(NA_real_)
    (mean(xa) - mean(xb)) / pooled
  }
  if (length(lv) == 2L) {
    s <- one(lv[1], lv[2])
    ifelse(is.na(s), NA_character_, sprintf("%.3f", s))
  } else {
    vals <- combn(lv, 2, function(pr) abs(one(pr[1], pr[2])), simplify = TRUE)
    s <- suppressWarnings(max(vals, na.rm = TRUE))
    if (!is.finite(s)) NA_character_ else sprintf("%.3f（最大）", s)
  }
}
