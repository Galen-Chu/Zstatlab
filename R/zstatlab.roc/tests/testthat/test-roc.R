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

test_that("結構與警示：設限排除、時間相依未啟用時無 td 表", {
  set.seed(302)
  n <- 80
  d <- data.frame(
    y = factor(rbinom(n, 1, 0.4)),
    p1 = rnorm(n), x1 = rnorm(n)
  )
  d$y[1:5] <- NA  # 固定時間點前設限
  spec <- list(outcome = "y", predictors = "p1", model = "x1",
               time_dependent = list(enabled = FALSE))
  res <- zs_roc(d, spec)
  expect_setequal(names(res), c("tables", "plots", "warnings", "methods"))
  expect_true(any(grepl("5 筆缺值", res$warnings)))
  expect_null(res$tables$td_auc)
  expect_null(res$plots$td_auc)
  expect_identical(res$tables$auc$n, rep(75L, 2L))
  expect_s3_class(res$plots$roc, "ggplot")
  expect_match(as.character(res$plots$roc$labels$caption), "樣本內估計")
})

test_that("時間相依 ROC：與 timeROC 直算一致、CI＝AUC±1.96SE、反向指標自動反轉", {
  set.seed(303)
  n <- 200
  tt <- pmax(rexp(n, 0.004), 1)
  ev <- rbinom(n, 1, 0.7)
  mk <- log(tt) + rnorm(n, 0, 0.8)   # 與風險正相關
  d <- data.frame(time = tt, event = ev, mk = mk, neg = -mk,
                  y = factor(as.integer(tt < 365)), z = rnorm(n))
  spec <- list(outcome = "y", predictors = c("mk", "neg"), model = "z",
               time_dependent = list(enabled = TRUE, time = "time",
                                     event = "event", at = c(365)))
  res <- zs_roc(d, spec)
  td <- res$tables$td_auc
  expect_identical(nrow(td), 3L)
  expect_identical(td$n, rep(as.integer(n), 3L))
  # 直算對照（t=0 前導元素已略）。注意：mk＝log(存活時間) 與「365 日前事件」負相關，
  # 原始 tdAUC < 0.5，模組依 auto 定向慣例反轉 mk、保留 neg 原始方向
  tr <- timeROC::timeROC(T = tt, delta = ev, marker = mk, cause = 1,
                         times = 365, weighting = "marginal", iid = TRUE)
  raw <- unname(tr$AUC)[2]
  expect_lt(raw, 0.5)
  expect_match(td$方向[td$指標 == "mk"], "已反轉")
  expect_equal(td$AUC[td$指標 == "mk"], 1 - raw, tolerance = 1e-10)
  expect_equal(td$標準誤[td$指標 == "mk"], unname(tr$inference$vect_sd_1)[2],
               tolerance = 1e-10)
  expect_equal(td$CI_95下限[td$指標 == "mk"],
               td$AUC[td$指標 == "mk"] - qnorm(0.975) * td$標準誤[td$指標 == "mk"],
               tolerance = 1e-12)
  expect_match(td$方向[td$指標 == "neg"], "原始")
  expect_equal(td$AUC[td$指標 == "neg"], 1 - raw, tolerance = 1e-10)
  expect_gt(td$AUC[td$指標 == "neg"], 0.5)
  expect_s3_class(res$plots$td_auc, "ggplot")
})

test_that("時間相依 ROC：評估時間點超過最大觀測時間 → 繁中錯誤", {
  d <- data.frame(time = c(10, 20, 30, 40, 100, 200), event = c(1, 1, 0, 1, 0, 0),
                  mk = 1:6, y = factor(c(1, 1, 0, 1, 0, 0)), z = rnorm(6))
  expect_error(
    zs_roc(d, list(outcome = "y", predictors = "mk", model = "z",
                   time_dependent = list(enabled = TRUE, time = "time",
                                         event = "event", at = 300))),
    "小於最大觀測時間")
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

test_that("lung：時間相依 ROC（365 日）AUC／SE 與參考值一致", {
  skip_if_not_installed("zstatlab")
  skip_if_not_installed("yaml")
  hd <- .find_repo_file_roc("data", "clean")
  skip_if(is.na(hd), "data/clean 不存在（尚未執行步驟 1）")
  cfg <- jsonlite::fromJSON(file.path(hd, "config.resolved.json"),
                            simplifyVector = FALSE)
  skip_if(!grepl("lung_raw", cfg$data$path),
          "目前 data/clean 不是肺癌（最後執行的設定檔不同）")
  ref <- yaml::read_yaml(.find_repo_file_roc("spec", "reference_values.yaml"))$lung$roc

  ho <- zstatlab::zs_read_handoff(hd)
  res <- zs_roc(ho$data, list(
    outcome = "death_1y", predictors = "ph.karno",
    model = c("age", "sex", "ecog_grp", "ph.karno"),
    time_dependent = list(enabled = TRUE, time = "time", event = "event", at = 365)
  ))
  td <- res$tables$td_auc
  expect_identical(td$n, rep(226L, 2L))   # IPCW：納入全體（含設限者）
  expect_match(td$方向[td$指標 == "ph.karno"], "已反轉")
  expect_equal(td$AUC[td$指標 == "ph.karno"], ref$td_auc_karnofsky, tolerance = 1e-6)
  expect_equal(td$標準誤[td$指標 == "ph.karno"], ref$td_se_karnofsky, tolerance = 1e-6)
  expect_equal(td$AUC[grepl("模型", td$指標)], ref$td_auc_model, tolerance = 1e-6)
  expect_equal(td$標準誤[grepl("模型", td$指標)], ref$td_se_model, tolerance = 1e-6)
})

test_that("pbc：時間相依 ROC（365／1095 日）與參考值一致", {
  skip_if_not_installed("zstatlab")
  skip_if_not_installed("yaml")
  hd <- .find_repo_file_roc("data", "clean")
  skip_if(is.na(hd), "data/clean 不存在（尚未執行步驟 1）")
  cfg <- jsonlite::fromJSON(file.path(hd, "config.resolved.json"),
                            simplifyVector = FALSE)
  skip_if(!grepl("pbc_raw", cfg$data$path),
          "目前 data/clean 不是 pbc（最後執行的設定檔不同）")
  ref <- yaml::read_yaml(.find_repo_file_roc("spec", "reference_values.yaml"))$pbc_tdroc
  ho <- zstatlab::zs_read_handoff(hd)
  res <- zs_roc(ho$data, list(
    outcome = "death_1y", predictors = "bili",
    model = c("age", "sex", "bili", "albumin"),
    time_dependent = list(enabled = TRUE, time = "time", event = "event",
                          at = c(365, 1095))
  ))
  td <- res$tables$td_auc
  expect_identical(nrow(td), 4L)
  expect_identical(td$n, rep(312L, 4L))
  b <- td$指標 == "bili"
  expect_equal(td$AUC[b & td$時間點 == 365], ref$bili_365$auc, tolerance = 1e-6)
  expect_equal(td$標準誤[b & td$時間點 == 365], ref$bili_365$se, tolerance = 1e-6)
  expect_equal(td$AUC[b & td$時間點 == 1095], ref$bili_1095$auc, tolerance = 1e-6)
  m <- grepl("模型", td$指標)
  expect_equal(td$AUC[m & td$時間點 == 365], ref$model_365$auc, tolerance = 1e-6)
  expect_equal(td$AUC[m & td$時間點 == 1095], ref$model_1095$auc, tolerance = 1e-6)
  expect_true(all(td$方向 == "原始"))   # bili 越高風險越高，無需反轉
})
