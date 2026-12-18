# SPDX-License-Identifier: GPL-2.0-or-later
# P1-09：zs_km_plot——分組與整體、含風險人數表、欄位名帶點號。

test_that("分組 KM 圖：ggsurvplot 含 $plot 與 $table（風險人數表）", {
  d <- data.frame(
    t = c(1:8, 2:9),
    e = rep(c(1, 0, 1, 1), 4),
    g = factor(rep(c("A", "B"), each = 8))
  )
  p <- zs_km_plot(d, time = "t", event = "e", group = "g")
  expect_s3_class(p, "ggsurvplot")
  expect_s3_class(p$plot, "ggplot")
  expect_s3_class(p$table, "ggplot")  # 新版 survminer 的風險人數表欄位名
})

test_that("整體 KM 圖（group = NULL）可繪製", {
  d <- data.frame(t = 1:10, e = c(1, 0, 1, 1, 0, 1, 1, 0, 1, 1))
  p <- zs_km_plot(d, time = "t", event = "e", group = NULL)
  expect_s3_class(p$plot, "ggplot")
})

test_that("欄位名帶點號（如 ph.karno）可用", {
  d <- data.frame(
    ph.karno = c(1:8, 2:9),
    e = rep(c(1, 0), 8),
    g = factor(rep(c("A", "B"), each = 8)),
    check.names = FALSE
  )
  expect_error(zs_km_plot(d, time = "ph.karno", event = "e", group = "g"), NA)
})

test_that("事件欄位為 factor（0/1 levels）也可用", {
  d <- data.frame(
    t = c(1:8, 2:9),
    e = factor(rep(c(1, 0), 8), levels = c("0", "1")),
    g = factor(rep(c("A", "B"), each = 8))
  )
  expect_error(zs_km_plot(d, time = "t", event = "e", group = "g"), NA)
})
