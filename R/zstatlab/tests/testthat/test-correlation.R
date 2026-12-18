# SPDX-License-Identifier: MIT
# P3-01 相關分析：規則選擇、係數與 direct cor.test 一致、配對完整觀測、BH q、矩陣表。

test_that("常態合成資料選 Pearson，係數／CI／p 與 cor.test 一致", {
  set.seed(3)
  d <- data.frame(x = rnorm(200), z = rnorm(200))
  d$y <- 0.6 * d$x + 0.5 * d$z
  res <- zs_correlation(d, list(vars = c("x", "y", "z")))
  tab <- res$tables$correlation
  expect_identical(nrow(tab), 3L)
  xy <- tab[tab$變數1 == "x" & tab$變數2 == "y", ]
  tt <- stats::cor.test(d$x, d$y, method = "pearson")
  expect_match(xy$檢定, "Pearson")
  expect_equal(xy$相關係數, unname(tt$estimate), tolerance = 1e-12)
  expect_equal(xy$`95% CI 下限`, tt$conf.int[1], tolerance = 1e-12)
  expect_equal(xy$`95% CI 上限`, tt$conf.int[2], tolerance = 1e-12)
  expect_equal(xy$p值, tt$p.value, tolerance = 1e-12)
  expect_match(xy$規則, "偏態")
  # 常態資料三對都選 Pearson
  expect_true(all(grepl("Pearson", tab$檢定)))
})

test_that("對數常態資料選 Spearman，且 Spearman 不附 CI", {
  set.seed(4)
  d <- data.frame(
    a = stats::rexp(150),
    b = stats::rexp(150)
  )
  d$y <- log(d$a) + stats::rnorm(150, 0, 0.1)
  res <- zs_correlation(d, list(vars = c("a", "y", "b")))
  tab <- res$tables$correlation
  ay <- tab[tab$變數1 == "a" & tab$變數2 == "y", ]
  expect_match(ay$檢定, "Spearman")
  tt <- stats::cor.test(d$a, d$y, method = "spearman", exact = NULL)
  expect_equal(ay$相關係數, unname(tt$estimate), tolerance = 1e-12)
  expect_equal(ay$p值, tt$p.value, tolerance = 1e-12)
  expect_true(is.na(ay$`95% CI 下限`))
  expect_true(is.na(ay$`95% CI 上限`))
})

test_that("配對完整觀測：各對 n 獨立且正確；q 值＝BH", {
  set.seed(5)
  d <- data.frame(
    x = rnorm(120), y = rnorm(120), z = rnorm(120)
  )
  d$x[1:20] <- NA   # 僅影響含 x 的兩對
  d$z[1:5] <- NA
  res <- zs_correlation(d, list(vars = c("x", "y", "z")))
  tab <- res$tables$correlation
  n_xy <- tab$n[tab$變數1 == "x" & tab$變數2 == "y"]
  n_yz <- tab$n[tab$變數1 == "y" & tab$變數2 == "z"]
  n_xz <- tab$n[tab$變數1 == "x" & tab$變數2 == "z"]
  expect_identical(n_xy, 100L)
  expect_identical(n_yz, 115L)
  expect_identical(n_xz, 100L)  # x 前 20 筆與 z 前 5 筆缺值重疊，聯集 20 筆
  expect_equal(tab$q值, stats::p.adjust(tab$p值, method = "BH"), tolerance = 1e-12)
})

test_that("常數變數與完整觀測不足：警示＋留空", {
  d <- data.frame(x = rep(3.14, 50), y = rnorm(50), z = rnorm(50))
  d$z[1:48] <- NA   # 完整觀測僅 2 筆
  res <- zs_correlation(d, list(vars = c("x", "y", "z")))
  tab <- res$tables$correlation
  xy <- tab[tab$變數1 == "x" & tab$變數2 == "y", ]
  yz <- tab[tab$變數1 == "y" & tab$變數2 == "z", ]
  expect_true(is.na(xy$相關係數))
  expect_identical(xy$規則, "常數變數")
  expect_identical(yz$n, 2L)
  expect_identical(yz$規則, "完整觀測不足")
  # (x,y) 常數、(x,z) 與 (y,z) 完整觀測不足 → 三則警示
  expect_length(res$warnings, 3L)
})

test_that("類別變數輸入：繁中錯誤訊息", {
  d <- data.frame(x = rnorm(30), g = factor(rep(c("a", "b"), 15)))
  expect_error(zs_correlation(d, list(vars = c("x", "g"))),
               "相關分析變數必須是連續數值：g")
  expect_error(zs_correlation(d, list(vars = c("x", "nope"))),
               "相關分析找不到變數：nope")
})

test_that("相關係數矩陣：下三角填滿、對角為 1、圖數＝配對數", {
  set.seed(6)
  d <- data.frame(a = rnorm(80), b = rnorm(80), c = rnorm(80))
  res <- zs_correlation(d, list(vars = c("a", "b", "c")))
  m <- res$tables$matrix
  expect_identical(m$變數, c("a", "b", "c"))
  expect_identical(unname(m$a), c("1", sprintf("%.3f", res$tables$correlation$相關係數[1:2])))
  # 下三角：列 b 行 b 為 1、列 c 行 b 是 (b,c) 係數；上三角（列 b 行 c）留空
  expect_identical(m$b[2], "1")
  expect_identical(unname(m$b[3]), sprintf("%.3f", res$tables$correlation$相關係數[3]))
  expect_identical(unname(m$c[2]), "")
  expect_identical(m$c[3], "1")
  expect_length(res$plots, 3L)
  expect_length(res$methods, 4L)
})

test_that("lung：十對相關係數／檢定選擇／n 與參考值一致", {
  .skip_unless_dataset("lung_raw", "肺癌")
  ref_path <- .find_repo_file("spec", "reference_values.yaml")
  skip_if(is.na(ref_path), "找不到 reference_values.yaml")
  ref <- yaml::read_yaml(ref_path)$lung$correlation$tests
  ho <- zs_read_handoff(.find_repo_file("data", "clean"))
  vars <- c("age", "ph.karno", "pat.karno", "meal.cal", "wt.loss")
  res <- zs_correlation(ho$data, list(vars = vars))
  tab <- res$tables$correlation
  expect_identical(nrow(tab), length(ref))
  for (i in seq_len(nrow(tab))) {
    key <- paste(tab$變數1[i], tab$變數2[i], sep = "_")
    r <- ref[[key]]
    expect_identical(tab$n[i], r$n, label = paste(key, "n"))
    expect_match(tab$檢定[i], r$test, ignore.case = TRUE, label = paste(key, "test"))
    expect_equal(tab$相關係數[i], r$r, tolerance = 1e-6, label = paste(key, "r"))
    if (!is.null(r$p)) expect_equal(tab$p值[i], r$p, tolerance = 1e-6)
    if (!is.null(r$ci_lower)) {
      expect_equal(tab$`95% CI 下限`[i], r$ci_lower, tolerance = 1e-6)
      expect_equal(tab$`95% CI 上限`[i], r$ci_upper, tolerance = 1e-6)
    }
  }
  expect_length(res$warnings, 0L)
})
