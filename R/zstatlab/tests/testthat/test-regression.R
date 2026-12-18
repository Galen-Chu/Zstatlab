# SPDX-License-Identifier: MIT
# P3-02/P3-03 zs_linear／zs_logistic：與 lm()/glm() 直算交叉、假設檢查、警示、結構。

test_that("線性迴歸：係數／CI／R² 與 lm() 一致", {
  set.seed(11)
  d <- data.frame(
    y = rnorm(150),
    x1 = rnorm(150),
    x2 = rnorm(150),
    g = factor(rep(c("A", "B", "C"), 50))
  )
  d$y <- 1.5 + 0.8 * d$x1 - 0.4 * d$x2 + c(0, 0.5, 1.2)[as.integer(d$g)] + rnorm(150, 0, 0.4)
  res <- zs_linear(d, list(type = "linear", outcome = "y", covariates = c("x1", "x2", "g")))
  fit <- lm(y ~ x1 + x2 + g, data = d)
  s <- summary(fit)
  ci <- confint(fit)
  expect_setequal(names(res$tables),
                 c("coefficients", "model_summary", "assumption_checks", "vif"))
  expect_equal(res$tables$coefficients$係數B, unname(coef(fit)), tolerance = 1e-10)
  expect_equal(res$tables$coefficients$標準誤, unname(s$coefficients[, "Std. Error"]), tolerance = 1e-10)
  expect_equal(res$tables$coefficients$`95% CI 下限`, unname(ci[, 1]), tolerance = 1e-10)
  expect_equal(res$tables$coefficients$`95% CI 上限`, unname(ci[, 2]), tolerance = 1e-10)
  expect_equal(res$tables$coefficients$p值, unname(s$coefficients[, "Pr(>|t|)"]), tolerance = 1e-10)
  expect_equal(as.numeric(res$tables$model_summary$值[res$tables$model_summary$項目 == "R²"]),
               round(s$r.squared, 6), tolerance = 1e-9)
  expect_length(res$plots, 3L)
  expect_true(all(vapply(res$plots, inherits, logical(1), "ggplot")))
})

test_that("VIF：與 1/(1-r²) 一致；共線情境觸發警示", {
  set.seed(12)
  x1 <- rnorm(200)
  d <- data.frame(y = rnorm(200), x1 = x1, x2 = 2 * x1 + rnorm(200, 0, 0.25))
  res <- zs_linear(d, list(type = "linear", outcome = "y", covariates = c("x1", "x2")))
  r2 <- summary(lm(x2 ~ x1, data = d))$r.squared
  expect_equal(res$tables$vif$vif[1], round(1 / (1 - r2), 4), tolerance = 1e-6)
  expect_equal(res$tables$vif$vif[1], res$tables$vif$vif[2], tolerance = 1e-12)
  expect_true(any(grepl("VIF", res$warnings)))
  expect_identical(res$tables$assumption_checks$判定[3], "未通過")
})

test_that("Breusch-Pagan：同質情境檢定大小接近名目（模擬）；異質情境觸發警示", {
  set.seed(13)
  n <- 120
  reps <- 1000
  rej <- 0L
  for (i in seq_len(reps)) {
    x <- rnorm(n)
    e <- rnorm(n)
    y <- 0.3 * x + e
    fit <- lm(y ~ x)
    bp <- zstatlab:::.zs_bp_test(fit)
    rej <- rej + (bp$p.value <= 0.05)
  }
  expect_gt(rej / reps, 0.02)
  expect_lt(rej / reps, 0.09)

  # 異質變異數：變異數隨 x 放大
  x <- runif(300, 1, 5)
  d <- data.frame(x = x, y = 1 + 0.5 * x + rnorm(300, 0, x))
  res <- zs_linear(d, list(type = "linear", outcome = "y", covariates = "x"))
  expect_identical(res$tables$assumption_checks$判定[2], "未通過")
  expect_true(any(grepl("Breusch-Pagan", res$warnings)))
  # 單共變數時 VIF 定為 1
  expect_equal(res$tables$vif$vif, 1)
})

test_that("線性迴歸：缺值排除計入 warnings；欄位錯誤訊息繁中", {
  d <- data.frame(y = c(rnorm(50), NA), x = rnorm(51))
  res <- zs_linear(d, list(type = "linear", outcome = "y", covariates = "x"))
  expect_match(res$warnings[1], "排除 1 筆")
  expect_error(zs_linear(d, list(type = "linear", outcome = "y", covariates = "nope")),
               "找不到欄位")
  expect_error(zs_linear(d, list(type = "linear", outcome = NULL, covariates = "x")),
               "需要 outcome")
})

test_that("邏輯迴歸：OR／CI／p 與 glm() 一致；類別共變數展開", {
  set.seed(14)
  n <- 300
  x1 <- rnorm(n)
  g <- factor(rep(c("A", "B"), n / 2))
  lp <- -0.5 + 0.9 * x1 + ifelse(g == "B", 0.7, 0)
  d <- data.frame(x1 = x1, g = g, y = rbinom(n, 1, plogis(lp)))
  res <- zs_logistic(d, list(type = "logistic", outcome = "y", covariates = c("x1", "g")))
  fit <- glm(y ~ x1 + g, family = binomial(), data = d)
  s <- summary(fit)
  ci <- confint.default(fit)
  expect_equal(res$tables$coefficients$係數B, unname(coef(fit)), tolerance = 1e-10)
  expect_equal(res$tables$coefficients$勝算比OR, unname(exp(coef(fit))), tolerance = 1e-10)
  expect_equal(res$tables$coefficients$`OR 95% CI 下限`, unname(exp(ci[, 1])), tolerance = 1e-10)
  expect_equal(res$tables$coefficients$`OR 95% CI 上限`, unname(exp(ci[, 2])), tolerance = 1e-10)
  expect_equal(res$tables$coefficients$p值, unname(s$coefficients[, "Pr(>|z|)"]), tolerance = 1e-10)
  expect_equal(as.numeric(res$tables$model_summary$值[
    res$tables$model_summary$項目 == "事件數（y = 1）"]), sum(d$y))
  expect_length(res$plots, 2L)
})

test_that("邏輯迴歸：完美分離與 EPV 不足警示", {
  set.seed(15)
  x <- c(rnorm(40, -2, 0.5), rnorm(40, 2, 0.5))
  y <- rep(0:1, each = 40)   # x 完全決定 y
  d <- data.frame(x = x, y = y, z1 = rnorm(80), z2 = rnorm(80))
  # 分離資料 glm 會印「擬合機率趨近 0/1」訊息，屬預期
  res <- suppressWarnings(zs_logistic(d, list(type = "logistic", outcome = "y",
                                              covariates = c("x", "z1", "z2"))))
  expect_true(any(grepl("完全分離", res$warnings)))
  expect_match(res$tables$model_summary$值[res$tables$model_summary$項目 == "完全分離偵測"],
               "疑似分離")

  # EPV：5 個事件、5 個係數 → EPV=1
  d2 <- data.frame(
    y = c(rep(1L, 5L), rep(0L, 95L)),
    v1 = rnorm(100), v2 = rnorm(100), v3 = rnorm(100), v4 = rnorm(100), v5 = rnorm(100)
  )
  res2 <- zs_logistic(d2, list(type = "logistic", outcome = "y",
                               covariates = c("v1", "v2", "v3", "v4", "v5")))
  expect_true(any(grepl("EPV", res2$warnings)))
})

test_that("邏輯迴歸：非 0/1 結果變數 → 繁中錯誤", {
  d <- data.frame(y = c(0, 1, 2, 0, 1, 0, 1, 1), x = rnorm(8))
  expect_error(zs_logistic(d, list(type = "logistic", outcome = "y", covariates = "x")),
               "必須是 0／1")
})

test_that("lung 線性迴歸：係數／R²／假設檢查與參考值一致", {
  .skip_unless_dataset("lung_raw", "肺癌")
  ref_path <- .find_repo_file("spec", "reference_values.yaml")
  skip_if(is.na(ref_path), "找不到 reference_values.yaml")
  ref <- yaml::read_yaml(ref_path)$lung$regression_linear
  ho <- zs_read_handoff(.find_repo_file("data", "clean"))
  res <- zs_linear(ho$data, list(type = "linear", outcome = "ph.karno",
                                 covariates = c("age", "sex", "ecog_grp")))
  cf <- res$tables$coefficients
  expect_identical(nrow(cf), length(ref$coef))
  for (i in seq_len(nrow(cf))) {
    expect_equal(cf$係數B[i], ref$coef[[cf$term[i]]]$b, tolerance = 1e-6,
                 label = paste(cf$term[i], "B"))
  }
  expect_equal(as.numeric(res$tables$model_summary$值[
    res$tables$model_summary$項目 == "R²"]), ref$r_squared, tolerance = 1e-6)
  expect_equal(as.numeric(res$tables$model_summary$值[
    res$tables$model_summary$項目 == "樣本數"]), ref$n)
  ac <- res$tables$assumption_checks
  expect_equal(ac$p值[1], ref$shapiro_resid_p, tolerance = 1e-6)
  expect_equal(ac$p值[2], ref$bp_p, tolerance = 1e-6)
  expect_equal(ac$統計量[3], ref$vif_max, tolerance = 1e-4)
  expect_identical(ac$判定[1], "未通過")   # 殘差非常態（有界 Karnofsky 分數）
})

test_that("lung 邏輯迴歸：OR／事件數／AIC 與參考值一致", {
  .skip_unless_dataset("lung_raw", "肺癌")
  ref_path <- .find_repo_file("spec", "reference_values.yaml")
  skip_if(is.na(ref_path), "找不到 reference_values.yaml")
  ref <- yaml::read_yaml(ref_path)$lung$regression_logistic
  ho <- zs_read_handoff(.find_repo_file("data", "clean"))
  res <- zs_logistic(ho$data, list(type = "logistic", outcome = "death_1y",
                                   covariates = c("age", "sex", "ph.karno")))
  cf <- res$tables$coefficients
  expect_identical(nrow(cf), length(ref$coef))
  for (i in seq_len(nrow(cf))) {
    expect_equal(cf$勝算比OR[i], ref$coef[[cf$term[i]]]$or, tolerance = 1e-6,
                 label = paste(cf$term[i], "OR"))
  }
  ms <- res$tables$model_summary
  expect_equal(as.numeric(ms$值[ms$項目 == "樣本數"]), ref$n)
  expect_equal(as.numeric(ms$值[ms$項目 == "事件數（y = 1）"]), ref$events)
  expect_equal(as.numeric(ms$值[ms$項目 == "AIC"]), ref$aic, tolerance = 1e-4)
  expect_identical(ms$值[ms$項目 == "完全分離偵測"], "未偵測到")
})
