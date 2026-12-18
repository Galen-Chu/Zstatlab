# SPDX-License-Identifier: MIT
# P1-09：zs_survival——手算案例、結構、KM 圖擴充、lung 參考值。

.find_repo_file2 <- function(...) {
  parts <- as.list(c(...))
  candidates <- c(do.call(file.path, parts),
                  do.call(file.path, c(list("..", "..", "..", ".."), parts)))
  hit <- candidates[vapply(candidates, file.exists, logical(1))]
  if (length(hit) == 0L) NA_character_ else hit[[1L]]
}

spec_sv <- list(time = "t", event = "e", group = "g")

test_that("手算案例：A 全事件、B 全設限 → chisq = 3、p = pchisq(3,1)", {
  d <- data.frame(
    t = c(1, 2, 3, 1, 2, 3),
    e = c(1, 1, 1, 0, 0, 0),
    g = factor(c("A", "A", "A", "B", "B", "B"))
  )
  res <- zs_survival(d, spec_sv)
  lr <- res$tables$logrank
  expect_equal(lr$統計量, 3, tolerance = 1e-8)
  expect_identical(lr$自由度, 1L)
  expect_equal(lr$p值, stats::pchisq(3, 1, lower.tail = FALSE), tolerance = 1e-8)
})

test_that("中位存活期：每組 11 人全事件 → S 嚴格跨越 0.5，中位數 = 6", {
  # S(5) = 6/11 > 0.5、S(6) = 5/11 < 0.5 → 中位數落在 6（避免套件對
  # S(t)=0.5 恰等時的內插行為，斷言較不脆弱）
  d <- data.frame(
    t = rep(1:11, 2),
    e = rep(1L, 22),
    g = factor(rep(c("A", "B"), each = 11))
  )
  res <- zs_survival(d, spec_sv)
  med <- res$tables$median_survival
  expect_identical(nrow(med), 3L)  # 兩組＋整體
  expect_true(all(med$`中位存活期（月）` == 6))
  expect_equal(med$`中位存活期（日，月×30.4375）`[med$組別 == "整體"],
               6 * 30.4375, tolerance = 1e-9)
  expect_identical(med$人數[med$組別 == "整體"], 22L)
  expect_identical(med$事件數[med$組別 == "整體"], 22L)
})

test_that("結構：tables/plots/warnings/methods；缺值列排除並警示", {
  d <- data.frame(
    t = c(1:6, NA),
    e = c(1, 0, 1, 1, 0, 1, 1),
    g = factor(c("A", "A", "A", "B", "B", "B", "A"))
  )
  res <- zs_survival(d, spec_sv)
  expect_setequal(names(res), c("tables", "plots", "warnings", "methods"))
  expect_setequal(names(res$tables), c("median_survival", "logrank"))
  expect_true(any(grepl("排除 1 筆", res$warnings)))
  med <- res$tables$median_survival
  expect_identical(med$人數[med$組別 == "整體"], 6L)
})

test_that("事件非 0/1 → 繁中錯誤", {
  d <- data.frame(t = 1:6, e = c(1, 2, 1, 2, 1, 2),
                  g = factor(rep(c("A", "B"), 3)))
  expect_error(zs_survival(d, spec_sv), "事件欄位必須是 0／1")
})

test_that("安裝 zstatlab.km 時：plots 含分組與整體 KM 圖", {
  skip_if_not_installed("zstatlab.km")
  d <- data.frame(
    t = c(1:8, 2:9),
    e = rep(c(1, 0, 1, 1), 4),
    g = factor(rep(c("A", "B"), each = 8))
  )
  res <- zs_survival(d, spec_sv)
  expect_setequal(names(res$plots), c("km_grouped", "km_overall"))
  expect_s3_class(res$plots$km_grouped$plot, "ggplot")
})

test_that("group = NULL：僅整體 KM，無 log-rank 表", {
  d <- data.frame(t = rep(1:11, 2), e = rep(1L, 22))
  res <- zs_survival(d, list(time = "t", event = "e", group = NULL))
  expect_setequal(names(res$tables), "median_survival")
  expect_identical(nrow(res$tables$median_survival), 1L)
  expect_identical(res$tables$median_survival$組別, "整體")
  skip_if_not_installed("zstatlab.km")  # CI 逐套件安裝時，跑 zstatlab 測試當下 km 可能尚未安裝
  expect_setequal(names(res$plots), "km_overall")
  expect_true(any(grepl("未設定分組", res$methods)))
})

test_that("lung：中位 310／426／270 日、chisq 10.008174、p 0.00155847（tol 1e-8）", {
  hd <- .find_repo_file2("data", "clean")
  skip_if(is.na(hd), "data/clean 不存在（尚未執行步驟 1）")
  ho <- zs_read_handoff(hd)
  res <- zs_survival(ho$data, list(time = "time_month", event = "event", group = "sex"))
  med <- res$tables$median_survival
  days <- med$`中位存活期（日，月×30.4375）`
  names(days) <- med$組別
  expect_equal(days[["整體"]], 310, tolerance = 1e-6)
  expect_equal(days[["女"]], 426, tolerance = 1e-6)
  expect_equal(days[["男"]], 270, tolerance = 1e-6)
  expect_identical(med$人數[med$組別 == "整體"], 227L)
  expect_identical(med$事件數[med$組別 == "女"], 53L)
  expect_identical(med$事件數[med$組別 == "男"], 111L)
  expect_identical(med$事件數[med$組別 == "整體"], 164L)
  lr <- res$tables$logrank
  expect_equal(lr$統計量, 10.008174, tolerance = 1e-6)
  expect_equal(lr$p值, 0.00155847, tolerance = 1e-8)
})
