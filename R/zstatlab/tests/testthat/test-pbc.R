# SPDX-License-Identifier: MIT
# P2-07 關卡 2：pbc 資料集（只改 config-pbc.yml＋derive_pbc.py）交叉驗證。

test_that("pbc：人數 312（RCT 組）、事件數、中位存活與直接 R 呼叫一致", {
  .skip_unless_dataset("pbc_raw", "pbc")
  ho <- zs_read_handoff(.find_repo_file("data", "clean"))
  d <- ho$data
  expect_identical(nrow(d), 312L)

  res <- zs_survival(d, list(time = "time", event = "event", group = "trt"))
  med <- res$tables$median_survival
  expect_identical(med$人數[med$組別 == "整體"], 312L)
  # 與直接 survfit 對照（抽取正確性）
  fit <- survival::survfit(survival::Surv(time, as.integer(as.character(event))) ~ 1, data = d)
  expect_equal(med$`中位存活期（月）`[med$組別 == "整體"],
               unname(summary(fit)$table["median"]), tolerance = 1e-10)
  lr <- res$tables$logrank
  sd0 <- survival::survdiff(survival::Surv(time, as.integer(as.character(event))) ~ trt, data = d)
  expect_equal(lr$統計量, unname(sd0$chisq), tolerance = 1e-10)
  # 組別為清理後的中文標籤
  expect_setequal(as.character(med$組別), c("標準治療", "青黴胺", "整體"))
})

test_that("pbc：Cox 與直接 coxph 一致（age、sex、bili、albumin、stage）", {
  .skip_unless_dataset("pbc_raw", "pbc")
  ho <- zs_read_handoff(.find_repo_file("data", "clean"))
  res <- zs_cox(ho$data, list(time = "time", event = "event",
                              covariates = c("age", "sex", "bili", "albumin", "stage")))
  covs <- c("age", "sex", "bili", "albumin", "stage")
  fit <- survival::coxph(
    as.formula(paste("Surv(time, as.integer(as.character(event))) ~",
                     paste0("`", covs, "`", collapse = " + "))),
    data = ho$data)
  s <- summary(fit)
  expect_equal(res$tables$hr$HR, unname(s$conf.int[, 1]), tolerance = 1e-10)
  ms <- res$tables$model_summary
  expect_equal(unname(ms$值[ms$項目 == "樣本數"]),
               nrow(stats::model.frame(fit)))
  expect_gt(unname(ms$值[ms$項目 == "事件數／係數數（EPV）"]), 10)
})

test_that("pbc：ROC 死亡一年內（death_1y 由衍生變數定義）可計算", {
  .skip_unless_dataset("pbc_raw", "pbc")
  skip_if_not_installed("zstatlab.roc")
  ho <- zs_read_handoff(.find_repo_file("data", "clean"))
  res <- zstatlab.roc::zs_roc(ho$data, list(
    outcome = "death_1y", predictors = "bili",
    model = c("age", "sex", "bili", "albumin"),
    time_dependent = list(enabled = FALSE)
  ))
  tab <- res$tables$auc
  expect_true(all(tab$AUC >= 0.5 & tab$AUC <= 1))
  expect_identical(tab$n[[1]], sum(!is.na(ho$data$death_1y)))
})
