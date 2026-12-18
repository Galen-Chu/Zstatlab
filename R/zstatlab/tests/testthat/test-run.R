# SPDX-License-Identifier: MIT
# P1-12：zs_run——模組依序執行、rds＋index.json、擴充未安裝略過、模組錯誤中文。

.write_mini_clean <- function(dir) {
  dir.create(dir, recursive = TRUE, showWarnings = FALSE)
  set.seed(401)
  n <- 80
  df <- data.frame(
    age = round(rnorm(n, 62, 9), 1),
    sex = factor(rep(c("女", "男"), each = n / 2)),
    t = rexp(n, 0.04),
    e = rbinom(n, 1, 0.65),
    stringsAsFactors = FALSE
  )
  utils::write.csv(df, file.path(dir, "analysis.csv"),
                   row.names = FALSE, fileEncoding = "UTF-8")
  schema <- list(
    row_count = n,
    columns = list(
      age = list(type = "continuous", label = "年齡", source = "raw"),
      sex = list(type = "categorical", label = "性別", levels = c("女", "男"), source = "raw"),
      t = list(type = "continuous", label = "時間", source = "raw"),
      e = list(type = "categorical", label = "事件", levels = c("0", "1"), source = "raw")
    )
  )
  jsonlite::write_json(schema, file.path(dir, "schema.json"), auto_unbox = TRUE)
  cfg <- list(
    project = list(title = "迷你", seed = 2026L),
    handoff = list(format = "csv"),
    statistics = list(chisq_yates = TRUE),
    modules = list(
      table_one = list(group = "sex", vars = list("age"),
                       show_p = TRUE, show_smd = TRUE, tests = NULL),
      survival = list(time = "t", event = "e", group = "sex")
    )
  )
  jsonlite::write_json(cfg, file.path(dir, "config.resolved.json"),
                       auto_unbox = TRUE)
  invisible(TRUE)
}

test_that("zs_run：兩個模組執行、rds 與 index.json 齊備", {
  clean <- file.path(tempdir(), "mini_clean")
  out <- file.path(tempdir(), "mini_out")
  .write_mini_clean(clean)
  utils::write.csv(data.frame(step = c("讀入", "清理"), rows = c(80L, 80L)),
                   file.path(clean, "clean_log.csv"), row.names = FALSE,
                   fileEncoding = "UTF-8")
  utils::write.csv(
    data.frame(column = c("age", "sex"), type = c("continuous", "categorical"),
               missing = c(0L, 1L), missing_pct = c(0, 1.2),
               outliers = c(2, ""), outlier_pct = c(2.5, ""),
               skewness = c(0.31, "")),
    file.path(clean, "health_check.csv"), row.names = FALSE, fileEncoding = "UTF-8")
  res <- zs_run(clean, out)
  expect_setequal(names(res), c("table_one", "survival"))
  expect_true(file.exists(file.path(out, "table_one.rds")))
  expect_true(file.exists(file.path(out, "survival.rds")))
  idx <- jsonlite::fromJSON(file.path(out, "index.json"), simplifyVector = FALSE)
  expect_identical(vapply(idx$modules, function(m) m$name, character(1)),
                   c("table_one", "survival"))
  expect_true(all(vapply(idx$modules, function(m) m$status == "ok", logical(1))))
  expect_equal(idx$n, 80)
  # 報告所需欄位：標題、資料雜湊、清理紀錄、版本
  expect_match(idx$title, "迷你")
  expect_match(idx$data_sha256, "^[0-9a-f]{64}$")
  expect_identical(idx$data_file, "analysis.csv")
  expect_identical(vapply(idx$clean_log, function(r) r$step, character(1)),
                   c("讀入", "清理"))
  # 健檢表併入 index（P2-03）
  hc <- idx$health_check
  expect_identical(vapply(hc, function(r) r$column, character(1)),
                   c("age", "sex"))
  expect_identical(hc[[1]]$missing, 0L)
  expect_equal(hc[[2]]$missing_pct, 1.2)
  expect_match(idx$zstatlab_version, "^0\\.")
  r <- readRDS(file.path(out, "survival.rds"))
  expect_setequal(names(r), c("tables", "plots", "warnings", "methods"))
})

test_that("模組錯誤：訊息含模組名稱（繁中）", {
  clean <- file.path(tempdir(), "mini_clean2")
  out <- file.path(tempdir(), "mini_out2")
  .write_mini_clean(clean)
  # 把 survival 的 time 欄位改成不存在的名稱
  cfg_path <- file.path(clean, "config.resolved.json")
  cfg <- jsonlite::fromJSON(cfg_path, simplifyVector = FALSE)
  cfg$modules$survival$time <- "nope"
  jsonlite::write_json(cfg, cfg_path, auto_unbox = TRUE)
  expect_error(zs_run(clean, out), "模組 survival 執行失敗")
})

test_that("模組計畫：available=false 略過並寫入 index（擴充未安裝情境）", {
  plan <- list(list(
    name = "roc", spec = list(), fn = function(data, spec) stop("不可執行"),
    available = FALSE, unavailable_msg = "未安裝 zstatlab.roc，ROC 分析已停用。"
  ))
  out <- file.path(tempdir(), "skip_out")
  res <- zstatlab:::.zs_execute_plan(plan, data.frame(x = 1:3), out)
  expect_identical(length(res), 0L)
  idx <- jsonlite::fromJSON(file.path(out, "index.json"), simplifyVector = FALSE)
  expect_identical(idx$modules[[1]]$status, "skipped")
  expect_match(idx$modules[[1]]$reason, "未安裝 zstatlab.roc")
  expect_false(file.exists(file.path(out, "roc.rds")))
})

test_that("lung：zs_run 四模組全跑、index n=227", {
  cands <- c(file.path("data", "clean"),
             file.path("..", "..", "..", "..", "data", "clean"))
  hit <- cands[vapply(cands, file.exists, logical(1))]
  hd <- if (length(hit) == 0L) NA_character_ else hit[[1L]]
  skip_if(is.na(hd), "data/clean 不存在（尚未執行步驟 1）")
  skip_if_not_installed("zstatlab.roc")
  out <- file.path(tempdir(), "lung_out")
  res <- zs_run(hd, out)
  expect_setequal(names(res), c("table_one", "survival", "cox", "roc"))
  idx <- jsonlite::fromJSON(file.path(out, "index.json"), simplifyVector = FALSE)
  expect_equal(idx$n, 227)
  for (m in idx$modules) expect_identical(m$status, "ok")
})
