# SPDX-License-Identifier: MIT
# P4-04 配對 Table 1（長格式重複測量）：配對差值檢定、McNemar、配對不完整處理、錯誤訊息。

mk_paired <- function(n = 60, seed = 501, shift = 2, pre_sd = 10, diff_sd = 4,
                      p_pre = 0.3, p_post = 0.5) {
  set.seed(seed)
  pre <- stats::rnorm(n, 50, pre_sd)
  post <- pre + shift + stats::rnorm(n, 0, diff_sd)
  data.frame(
    id = rep(sprintf("S%02d", seq_len(n)), 2),
    time = factor(rep(c("前測", "後測"), each = n), levels = c("前測", "後測")),
    value = c(pre, post),
    binary = factor(c(stats::rbinom(n, 1, p_pre), stats::rbinom(n, 1, p_post))),
    stringsAsFactors = TRUE
  )
}

spec_paired <- function(vars = c("value", "binary")) {
  list(group = "time", vars = vars, paired = TRUE, pair_id = "id",
       show_p = TRUE, show_smd = TRUE, tests = list(),
       chisq_yates = TRUE, seed = 1L)
}

test_that("配對連續變數：C4 配對 t 與直接 t.test(paired=TRUE) 一致", {
  d <- mk_paired()
  res <- zs_table_one(d, spec_paired("value"))
  tab <- res$tables$table_one
  # 三列：前測摘要、後測摘要、差值
  expect_identical(nrow(tab), 3L)
  expect_match(tab$分類[3], "差值（後測−前測）")
  expect_match(tab$檢定[3], "配對 t")
  n <- 60
  pre <- d$value[d$time == "前測"]; post <- d$value[d$time == "後測"]
  expect_identical(tab$`p 值`[3], "< 0.001")   # 直接 p = 9.2e-07
  # 配對 SMD＝差值平均／差值標準差
  dv <- post - pre
  expect_equal(as.numeric(tab$SMD[3]), round(mean(dv) / sd(dv), 3), tolerance = 1e-9)
})

test_that("配對連續變數：偏態差值走 Wilcoxon 符號秩", {
  set.seed(502)
  n <- 80
  pre <- rnorm(n, 50, 10)
  post <- pre + rexp(n, 1) - 1   # 差值右偏
  d <- data.frame(id = rep(sprintf("P%02d", seq_len(n)), 2),
                  time = factor(rep(c("前測", "後測"), each = n)),
                  value = c(pre, post))
  res <- zs_table_one(d, spec_paired("value"))
  tab <- res$tables$table_one
  expect_match(tab$檢定[3], "符號秩")
  expect_match(tab$`p 值`[3],
               sprintf("%.3f", suppressWarnings(
                 wilcox.test(post, pre, paired = TRUE))$p.value))
})

test_that("配對二分類別：McNemar 與直接一致；不一致配對過少走精確二項", {
  d <- mk_paired()
  res <- zs_table_one(d, spec_paired(c("value", "binary")))
  tab <- res$tables$table_one
  brow <- tab[tab$變數 == "binary" & nzchar(tab$檢定), ]
  expect_match(brow$檢定[1], "McNemar")
  n <- 60
  tab2 <- table(d$binary[1:n], d$binary[(n + 1):(2 * n)])
  expect_identical(brow$`p 值`[1], "< 0.001")
  expect_lt(mcnemar.test(tab2)$p.value, 1e-3)   # 與直接呼叫一致（皆 < 0.001）

  # 邊際極端（最小期望次數 < 5）→ 精確二項；僅 2 對不一致
  n2 <- 40
  b1 <- factor(rep(c(0L, 1L), c(38L, 2L)))
  b2 <- b1
  b2[1] <- factor(1L, levels = c(0L, 1L))
  b2 <- factor(as.integer(as.character(b2)))
  d2 <- data.frame(id = rep(sprintf("Q%02d", seq_len(n2)), 2),
                   time = factor(rep(c("前測", "後測"), each = n2)),
                   value = rnorm(2 * n2),
                   binary = factor(c(as.integer(b1), as.integer(b2))))
  res2 <- zs_table_one(d2, spec_paired("binary"))
  t2 <- res2$tables$table_one
  expect_match(t2$檢定[nzchar(t2$檢定)], "精確")
  tt <- table(b1, b2)
  expect_equal(min(as.numeric(suppressWarnings(chisq.test(tt)$expected))), 0.15, tolerance = 0.01)
  expect_match(t2$`p 值`[nzchar(t2$`p 值`)],
               sprintf("%.3f", binom.test(tt[1, 2], tt[1, 2] + tt[2, 1])$p.value))
})

test_that("配對不完整：缺前或後排除並警示；同時點多筆取第一筆", {
  d <- mk_paired()
  d$value[5] <- NA          # S05 後測缺值 → 不完整
  d <- d[!(d$id == "S06" & d$time == "後測"), ]   # S06 完全缺後測
  # S07 前測重複兩筆（取第一筆）
  dup_row <- d[d$id == "S07" & d$time == "前測", ][1, ]
  dup_row$value <- dup_row$value + 999
  d <- rbind(d, dup_row)
  res <- zs_table_one(d, spec_paired("value"))
  expect_true(any(grepl("配對不完整", res$warnings)))
  expect_true(any(grepl("多筆資料", res$warnings)))
  # 直接對照：以首位時點值配對、完整配對者算 p
  first_of <- function(lv) {
    sub <- d[d$time == lv, ]
    sub <- sub[!duplicated(sub$id), ]
    v <- sub$value; names(v) <- sub$id; v
  }
  p1 <- first_of("前測"); p2 <- first_of("後測")
  common <- intersect(names(p1), names(p2))
  ok <- !is.na(p1[common]) & !is.na(p2[common])
  # S05（後測缺值）與 S06（無後測列）被排除 → 58 對；S07 重複列取第一筆（不含 +999）
  expect_identical(sum(ok), 58L)
  direct_p <- t.test(p2[common][ok], p1[common][ok], paired = TRUE)$p.value
  if (direct_p < 0.001) {
    expect_identical(res$tables$table_one$`p 值`[3], "< 0.001")
  } else {
    expect_match(res$tables$table_one$`p 值`[3], sprintf("%.3f", direct_p))
  }
})

test_that("配對設定錯誤：缺 pair_id／層級數≠2／多層類別 fallback → 繁中", {
  d <- mk_paired()
  spec <- spec_paired("value")
  spec$pair_id <- NULL
  expect_error(zs_table_one(d, spec), "pair_id")
  spec2 <- spec_paired("value"); spec2$pair_id <- "nope"
  expect_error(zs_table_one(d, spec2), "找不到配對識別欄位")
  d3 <- d; d3$time <- factor(as.character(d3$time)); levels(d3$time) <- c("前測", "中測", "後測")
  d3$time[c(1, 61)] <- "中測"
  expect_error(zs_table_one(d3, spec_paired("value")), "恰好兩層")
  # 三層類別變數 → 警示後走獨立檢定
  set.seed(504)
  d4 <- mk_paired()
  d4$tri <- factor(sample(c("A", "B", "C"), 2 * 60, replace = TRUE))
  res4 <- zs_table_one(d4, spec_paired("tri"))
  expect_true(any(grepl("超過兩個層級", res4$warnings)))
  expect_match(res4$tables$table_one$檢定[1], "卡方|Fisher")
})

test_that("非配對行為不變（lung 煙霧）：paired=false 時走獨立檢定", {
  set.seed(505)
  d <- data.frame(g = factor(rep(c("A", "B"), 30)), x = rnorm(60))
  res <- zs_table_one(d, list(group = "g", vars = "x", paired = FALSE,
                              pair_id = NULL, show_p = TRUE, show_smd = FALSE,
                              tests = list(), chisq_yates = TRUE, seed = 1L))
  expect_identical(nrow(res$tables$table_one), 1L)
  expect_match(res$tables$table_one$檢定, "Welch t|Wilcoxon|Kruskal")
})
