# SPDX-License-Identifier: MIT
# P1-10：zs_cox——抽取正確性、EPV 警示、結構、lung 參考值（n=226、HR、C、zph）。

.find_repo_file3 <- function(...) {
  parts <- as.list(c(...))
  candidates <- c(do.call(file.path, parts),
                  do.call(file.path, c(list("..", "..", "..", ".."), parts)))
  hit <- candidates[vapply(candidates, file.exists, logical(1))]
  if (length(hit) == 0L) NA_character_ else hit[[1L]]
}

test_that("抽取正確性：HR/CI/p 與直接呼叫 coxph 一致", {
  set.seed(201)
  d <- data.frame(
    t = rexp(120, 0.05),
    e = rbinom(120, 1, 0.7),
    x1 = rnorm(120),
    g = factor(rep(c("A", "B"), 60))
  )
  spec <- list(time = "t", event = "e", covariates = c("x1", "g"), strata = NULL)
  res <- zs_cox(d, spec)
  fit <- survival::coxph(Surv(t, e) ~ x1 + g, data = d)
  s <- summary(fit)
  expect_setequal(names(res$tables), c("hr", "model_summary", "zph"))
  expect_equal(res$tables$hr$HR, unname(s$conf.int[, 1]), tolerance = 1e-10)
  expect_equal(res$tables$hr$CI_95下限, unname(s$conf.int[, 3]), tolerance = 1e-10)
  expect_equal(res$tables$hr$CI_95上限, unname(s$conf.int[, 4]), tolerance = 1e-10)
  expect_equal(res$tables$hr$p值, unname(s$coefficients[, ncol(s$coefficients)]),
               tolerance = 1e-10)
  expect_equal(unname(res$tables$model_summary$值[res$tables$model_summary$項目 == "Concordance（C）"]),
               round(unname(fit$concordance[["concordance"]]), 6), tolerance = 1e-9)
  expect_s3_class(res$plots$forest, "ggplot")
})

test_that("EPV < 10 產生警示", {
  set.seed(202)
  d <- data.frame(
    t = c(rexp(60, 0.02), rexp(60, 0.05)),
    e = c(rep(0L, 57), 1L, 1L, 1L, rep(0L, 60)),   # 僅 3 個事件
    x1 = rnorm(120), x2 = rnorm(120), x3 = rnorm(120),
    x4 = rnorm(120), x5 = rnorm(120)
  )
  res <- zs_cox(d, list(time = "t", event = "e",
                        covariates = c("x1", "x2", "x3", "x4", "x5")))
  expect_true(any(grepl("EPV", res$warnings)))
})

test_that("缺 time/event → 繁中錯誤；缺欄位 → 繁中錯誤", {
  d <- data.frame(t = 1:6, e = c(1, 0, 1, 1, 0, 1), x = rnorm(6))
  expect_error(zs_cox(d, list(covariates = "x")), "time／event")
  expect_error(zs_cox(d, list(time = "t", event = "e", covariates = "nope")),
               "找不到欄位")
})

test_that("lung：n=226、events=163、五個 HR、C=0.632476、zph=0.124925", {
  hd <- .find_repo_file3("data", "clean")
  skip_if(is.na(hd), "data/clean 不存在（尚未執行步驟 1）")
  ref_path <- .find_repo_file3("spec", "reference_values.yaml")
  skip_if(is.na(ref_path), "找不到 reference_values.yaml")
  ref <- yaml::read_yaml(ref_path)$lung$cox

  ho <- zs_read_handoff(hd)
  res <- zs_cox(ho$data, list(time = "time_month", event = "event",
                              covariates = c("age", "sex", "ecog_grp", "ph.karno")))
  ms <- res$tables$model_summary
  expect_equal(unname(ms$值[ms$項目 == "樣本數"]), 226)
  expect_equal(unname(ms$值[ms$項目 == "事件數"]), 163)
  expect_equal(unname(ms$值[ms$項目 == "Concordance（C）"]), ref$concordance,
               tolerance = 1e-6)
  expect_equal(unname(ms$值[ms$項目 == "比例風險假設全域 p"]), ref$zph_global_p,
               tolerance = 1e-6)

  # 參考值鍵為原型英文標籤；本管線清理後層級為中文（sex男、ecog_grp≥2）
  term_map <- c(age = "age", "sex男" = "sex_male", "ecog_grp1" = "ecog_1",
                "ecog_grp≥2" = "ecog_ge2", "ph.karno" = "ph_karno")
  hr <- res$tables$hr
  expect_setequal(term_map[hr$term], names(ref$hr))
  for (r in names(ref$hr)) {
    i <- which(term_map[hr$term] == r)
    expect_equal(hr$HR[i], ref$hr[[r]]$est, tolerance = 1e-6, label = paste(r, "HR"))
    expect_equal(hr$CI_95下限[i], ref$hr[[r]]$lower, tolerance = 1e-6,
                 label = paste(r, "CI 下限"))
    expect_equal(hr$CI_95上限[i], ref$hr[[r]]$upper, tolerance = 1e-6,
                 label = paste(r, "CI 上限"))
  }
})
