# SPDX-License-Identifier: GPL-3.0-or-later
# P1-11：zs_roc——完美／反向預測指標、模型比較、結構與警示、lung 參考值。

.find_repo_file_roc <- function(...) {
  parts <- as.list(c(...))
  candidates <- c(do.call(file.path, parts),
                  do.call(file.path, c(list("..", "..", "..", ".."), parts)))
  hit <- candidates[vapply(candidates, file.exists, logical(1))]
  if (length(hit) == 0L) NA_character_ else hit[[1L]]
}

test_that("完美分離指標：AUC = 1；反向指標 auto 定向後 AUC = 1", {
  set.seed(301)
  d <- data.frame(
    y = factor(rep(c(1, 1, 1, 1, 1, 0, 0, 0, 0, 0))),
    good = c(9, 8, 7, 6, 5, 1, 2, 3, 4, 2.5),
    bad = c(1, 2, 3, 4, 2.5, 9, 8, 7, 6, 5),
    x = rnorm(10)
  )
  spec <- list(outcome = "y", predictors = c("good", "bad"), model = c("x"),
               time_dependent = list(enabled = FALSE))
  res <- zs_roc(d, spec)
  tab <- res$tables$auc
  expect_identical(nrow(tab), 3L)  # 兩個指標＋模型
  expect_equal(tab$AUC[tab$指標 == "good"], 1, tolerance = 1e-12)
  expect_equal(tab$AUC[tab$指標 == "bad"], 1, tolerance = 1e-12)  # auto 反轉
  expect_false(is.na(tab$`DeLong p（與模型比較）`[tab$指標 == "good"]))
})

test_that("結構與警示：設限排除、時間相依提示", {
  set.seed(302)
  n <- 80
  d <- data.frame(
    y = factor(rbinom(n, 1, 0.4)),
    p1 = rnorm(n), x1 = rnorm(n)
  )
  d$y[1:5] <- NA  # 固定時間點前設限
  spec <- list(outcome = "y", predictors = "p1", model = "x1",
               time_dependent = list(enabled = TRUE, at = 365))
  res <- zs_roc(d, spec)
  expect_setequal(names(res), c("tables", "plots", "warnings", "methods"))
  expect_true(any(grepl("5 筆缺值", res$warnings)))
  expect_true(any(grepl("階段 3", res$warnings)))
  expect_identical(res$tables$auc$n, rep(75L, 2L))
  expect_s3_class(res$plots$roc, "ggplot")
  expect_match(as.character(res$plots$roc$labels$caption), "樣本內估計")
})

test_that("缺欄位 → 繁中錯誤", {
  d <- data.frame(y = factor(c(1, 0, 1, 0)), x = 1:4)
  expect_error(zs_roc(d, list(outcome = "y", predictors = "nope", model = "x")),
               "找不到欄位")
})

test_that("lung：n=184、AUC 0.602069／0.670394（1e-6）、DeLong p（版本差 1e-2）", {
  skip_if_not_installed("zstatlab")
  skip_if_not_installed("yaml")
  hd <- .find_repo_file_roc("data", "clean")
  skip_if(is.na(hd), "data/clean 不存在（尚未執行步驟 1）")
  cfg <- jsonlite::fromJSON(file.path(hd, "config.resolved.json"),
                            simplifyVector = FALSE)
  skip_if(!grepl("lung_raw", cfg$data$path),
          "目前 data/clean 不是肺癌（最後執行的設定檔不同）")
  ref_path <- .find_repo_file_roc("spec", "reference_values.yaml")
  ref <- yaml::read_yaml(ref_path)$lung$roc

  ho <- zstatlab::zs_read_handoff(hd)
  res <- zs_roc(ho$data, list(
    outcome = "death_1y", predictors = "ph.karno",
    model = c("age", "sex", "ecog_grp", "ph.karno"),
    time_dependent = list(enabled = TRUE, time = "time", event = "event", at = 365)
  ))
  tab <- res$tables$auc
  expect_identical(tab$n, rep(184L, 2L))
  expect_equal(tab$AUC[tab$類型 == "單一指標"], ref$auc_karnofsky, tolerance = 1e-6)
  expect_equal(tab$AUC[tab$類型 == "多變數模型"], ref$auc_model, tolerance = 1e-6)
  # 參考值以 pROC 1.18.5 實測；本機 1.19.1 的 DeLong 比較略有差異（OPEN_QUESTIONS）
  expect_equal(tab$`DeLong p（與模型比較）`[tab$類型 == "單一指標"],
               ref$delong_p, tolerance = 1e-2)
})
