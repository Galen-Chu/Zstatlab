# 通用分析函式（R 端）
# table_one()：依分組產生基線特徵表，自動依變數型態選擇摘要方式與檢定，並做 FDR 校正。
# 有 gtsummary 套件的環境可改用 gtsummary::tbl_summary()，功能更完整；
# 這裡用基本 R 寫成，方便看清楚「依變數型態選檢定」的邏輯。

fmt_p <- function(p) ifelse(is.na(p), "", ifelse(p < 0.001, "<0.001", sprintf("%.3f", p)))

# 單一數值變數：常態性看起來可接受 → 平均±標準差 + t 檢定；否則 → 中位數[IQR] + Wilcoxon
summ_numeric <- function(x, g) {
  lv <- levels(g)
  normal <- all(vapply(lv, function(l) {
    xi <- x[g == l & !is.na(x)]
    length(xi) >= 3 && length(xi) <= 5000 && shapiro.test(xi)$p.value > 0.05
  }, logical(1)))
  cells <- vapply(c(lv, "__all__"), function(l) {
    xi <- if (l == "__all__") x else x[g == l]
    xi <- xi[!is.na(xi)]
    if (normal) sprintf("%.1f ± %.1f", mean(xi), sd(xi))
    else sprintf("%.1f [%.1f, %.1f]", median(xi), quantile(xi, .25), quantile(xi, .75))
  }, character(1))
  if (length(lv) == 2) {
    test <- if (normal) "t 檢定" else "Wilcoxon"
    p <- if (normal) t.test(x ~ g)$p.value else suppressWarnings(wilcox.test(x ~ g)$p.value)
  } else {
    test <- if (normal) "ANOVA" else "Kruskal-Wallis"
    p <- if (normal) anova(lm(x ~ g))[1, 5] else kruskal.test(x ~ g)$p.value
  }
  list(stat = if (normal) "平均 ± 標準差" else "中位數 [IQR]", cells = cells,
       test = test, p = p, n_miss = sum(is.na(x)))
}

# 單一類別變數：n (%) + 卡方檢定；期望次數 < 5 時改用 Fisher 精確檢定
summ_categorical <- function(x, g) {
  tab <- table(x, g)
  pct <- prop.table(tab, 2) * 100
  tot <- table(x)
  rows <- lapply(rownames(tab), function(r) {
    c(sprintf("%d (%.1f%%)", tab[r, ], pct[r, ]),
      sprintf("%d (%.1f%%)", tot[[r]], 100 * tot[[r]] / sum(tot)))
  })
  expected_small <- any(suppressWarnings(chisq.test(tab))$expected < 5)
  test <- if (expected_small) "Fisher" else "卡方檢定"
  p <- if (expected_small) fisher.test(tab, simulate.p.value = nrow(tab) > 2)$p.value
       else chisq.test(tab)$p.value
  list(levels = rownames(tab), rows = rows, test = test, p = p, n_miss = sum(is.na(x)))
}

# vars：要放進表格的欄位；labels：顯示名稱（具名向量，可省略）
table_one <- function(data, group, vars, labels = NULL) {
  g <- factor(data[[group]])
  lv <- levels(g)
  hdr <- c(sprintf("%s (n=%d)", lv, as.integer(table(g))), sprintf("全體 (n=%d)", length(g)))
  lab <- function(v) if (!is.null(labels) && v %in% names(labels)) labels[[v]] else v

  out <- list(); ps <- c()
  for (v in vars) {
    x <- data[[v]]
    if (is.numeric(x) && length(unique(na.omit(x))) > 5) {
      s <- summ_numeric(x, g)
      out[[v]] <- data.frame(變數 = sprintf("%s，%s", lab(v), s$stat),
                             t(setNames(s$cells, hdr)), 檢定 = s$test, p = s$p,
                             缺值 = s$n_miss, check.names = FALSE)
      ps[v] <- s$p
    } else {
      s <- summ_categorical(factor(x), g)
      head_row <- data.frame(變數 = sprintf("%s，n (%%)", lab(v)),
                             t(setNames(rep("", length(hdr)), hdr)), 檢定 = s$test, p = s$p,
                             缺值 = s$n_miss, check.names = FALSE)
      lvl_rows <- do.call(rbind, lapply(seq_along(s$levels), function(i)
        data.frame(變數 = paste0("　　", s$levels[i]),
                   t(setNames(s$rows[[i]], hdr)), 檢定 = "", p = NA, 缺值 = NA,
                   check.names = FALSE)))
      out[[v]] <- rbind(head_row, lvl_rows)
      ps[v] <- s$p
    }
  }
  # 多個變數同時檢定 → Benjamini-Hochberg FDR 校正
  q <- p.adjust(ps, method = "BH")
  for (v in vars) out[[v]]$q <- c(q[[v]], rep(NA, nrow(out[[v]]) - 1))
  res <- do.call(rbind, out)
  rownames(res) <- NULL
  res$p <- fmt_p(res$p)
  res$q <- fmt_p(res$q)
  res$缺值 <- ifelse(is.na(res$缺值) | res$缺值 == 0, "", as.character(res$缺值))
  names(res)[names(res) == "q"] <- "q (FDR)"
  res
}
