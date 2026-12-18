# SPDX-License-Identifier: MIT
# P3-06 關卡 3：birthwt（MASS）第二參考資料集——去重後 n=184、相關／線性／邏輯／ROC
# 與直接 R 呼叫一致。僅引用 MASS::birthwt 的資料事實（CSV 夾具），未連結其程式碼。

test_that("birthwt：去重 189→184、衍生類別正確", {
  .skip_unless_dataset("birthwt_raw", "birthwt")
  ho <- zs_read_handoff(.find_repo_file("data", "clean"))
  d <- ho$data
  expect_identical(nrow(d), 184L)
  expect_setequal(levels(d$race_grp), c("白人", "黑人", "其他"))
  expect_setequal(levels(d$smoke_grp), c("不吸菸", "吸菸"))
})

test_that("birthwt：相關分析與 cor.test 直算一致", {
  .skip_unless_dataset("birthwt_raw", "birthwt")
  ho <- zs_read_handoff(.find_repo_file("data", "clean"))
  d <- ho$data
  res <- zs_correlation(d, list(vars = c("age", "lwt", "bwt")))
  tab <- res$tables$correlation
  expect_identical(nrow(tab), 3L)
  # 獨立對照
  for (i in seq_len(3L)) {
    tt <- suppressWarnings(
      stats::cor.test(d[[tab$變數1[i]]], d[[tab$變數2[i]]],
                      method = if (grepl("Pearson", tab$檢定[i])) "pearson" else "spearman"))
    expect_equal(tab$相關係數[i], unname(tt$estimate), tolerance = 1e-10)
  }
  lwt_bwt <- tab[tab$變數1 == "lwt" & tab$變數2 == "bwt", ]
  expect_match(lwt_bwt$檢定, "Spearman")
})

test_that("birthwt：線性與邏輯迴歸和直接 lm()/glm() 一致", {
  .skip_unless_dataset("birthwt_raw", "birthwt")
  ho <- zs_read_handoff(.find_repo_file("data", "clean"))
  d <- ho$data
  covs <- c("age", "lwt", "race_grp", "smoke_grp", "ht", "ui")
  r2 <- zs_linear(d, list(type = "linear", outcome = "bwt", covariates = covs))
  fit <- lm(bwt ~ age + lwt + race_grp + smoke_grp + ht + ui, data = d)
  expect_equal(r2$tables$coefficients$係數B, unname(coef(fit)), tolerance = 1e-10)
  expect_equal(as.numeric(r2$tables$model_summary$值[
    r2$tables$model_summary$項目 == "R²"]), round(summary(fit)$r.squared, 6), tolerance = 1e-9)

  r3 <- zs_logistic(d, list(type = "logistic", outcome = "low", covariates = covs))
  fit3 <- glm(low ~ age + lwt + race_grp + smoke_grp + ht + ui,
              family = binomial(), data = d)
  expect_equal(r3$tables$coefficients$勝算比OR, unname(exp(coef(fit3))), tolerance = 1e-10)
  expect_equal(as.numeric(r3$tables$model_summary$值[
    r3$tables$model_summary$項目 == "事件數（y = 1）"]),
    sum(as.integer(as.character(d$low))))   # low 為 0/1 整數編碼→factor
  # 已知方向：吸菸與高血壓提高低體重風險
  or <- r3$tables$coefficients
  expect_gt(or$勝算比OR[or$term == "smoke_grp吸菸"], 1)
  expect_gt(or$勝算比OR[or$term == "ht1"], 1)
})

test_that("birthwt：ROC 單一指標與模型 AUC 與參考值一致", {
  .skip_unless_dataset("birthwt_raw", "birthwt")
  skip_if_not_installed("zstatlab.roc")
  ref_path <- .find_repo_file("spec", "reference_values.yaml")
  skip_if(is.na(ref_path), "找不到 reference_values.yaml")
  ref <- yaml::read_yaml(ref_path)$birthwt$roc
  ho <- zs_read_handoff(.find_repo_file("data", "clean"))
  res <- zstatlab.roc::zs_roc(ho$data, list(
    outcome = "low", predictors = "lwt",
    model = c("age", "lwt", "race_grp", "smoke_grp", "ht", "ui"),
    time_dependent = list(enabled = FALSE)
  ))
  tab <- res$tables$auc
  expect_identical(tab$n, rep(184L, 2L))
  expect_equal(tab$AUC[tab$類型 == "單一指標"], ref$auc_lwt, tolerance = 1e-6)
  expect_equal(tab$AUC[tab$類型 == "多變數模型"], ref$auc_model, tolerance = 1e-6)
})
