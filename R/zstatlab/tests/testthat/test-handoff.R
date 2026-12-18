# SPDX-License-Identifier: MIT
# P1-05：zs_read_handoff——CSV 與 Parquet 讀出相同、依 schema 建 factor 與 levels 順序。

.write_mini_handoff <- function(dir, format = c("csv", "parquet")) {
  format <- match.arg(format)
  dir.create(dir, recursive = TRUE, showWarnings = FALSE)
  df <- data.frame(
    age = c(60, 61, 62, 63, 64, 65, 66),
    sex = c("女", "男", "女", "男", "女", "男", "女"),
    ecog_grp = c("0", "1", "1", "≥2", "0", "1", "≥2"),
    visit = c("2026-01-05", "2026-01-06", "2026-01-07", "2026-01-08",
              "2026-01-09", "2026-01-10", "2026-01-11"),
    stringsAsFactors = FALSE
  )
  schema <- list(
    row_count = 7L,
    columns = list(
      age = list(type = "continuous", label = "年齡", source = "raw"),
      sex = list(type = "categorical", label = "性別", levels = c("女", "男"), source = "raw"),
      ecog_grp = list(type = "categorical", label = "ECOG", levels = c("0", "1", "≥2"), source = "derived"),
      visit = list(type = "date", label = "visit", source = "raw")
    )
  )
  config <- list(
    project = list(title = "迷你", seed = 2026L),
    handoff = list(format = format, parquet_engine = "nanoparquet"),
    statistics = list(chisq_yates = TRUE)
  )
  if (format == "csv") {
    utils::write.csv(df, file.path(dir, "analysis.csv"), row.names = FALSE, fileEncoding = "UTF-8")
  } else {
    nanoparquet::write_parquet(df, file.path(dir, "analysis.parquet"))
  }
  jsonlite::write_json(schema, file.path(dir, "schema.json"), auto_unbox = TRUE)
  jsonlite::write_json(config, file.path(dir, "config.resolved.json"), auto_unbox = TRUE)
  invisible(TRUE)
}

test_that("CSV：依 schema 建 factor、連續為數值、日期為 Date", {
  dir <- file.path(tempdir(), "handoff_csv")
  .write_mini_handoff(dir, "csv")
  h <- zs_read_handoff(dir)
  expect_s3_class(h$data$sex, "factor")
  expect_identical(levels(h$data$sex), c("女", "男"))
  expect_s3_class(h$data$ecog_grp, "factor")
  expect_identical(levels(h$data$ecog_grp), c("0", "1", "≥2"))
  expect_type(h$data$age, "double")
  expect_s3_class(h$data$visit, "Date")
  expect_equal(nrow(h$data), 7L)
  expect_equal(h$config$project$seed, 2026L)
})

test_that("Parquet 與 CSV 讀出的資料相同", {
  dir_csv <- file.path(tempdir(), "handoff_csv2")
  dir_pq <- file.path(tempdir(), "handoff_pq")
  .write_mini_handoff(dir_csv, "csv")
  .write_mini_handoff(dir_pq, "parquet")
  a <- zs_read_handoff(dir_csv)$data
  b <- zs_read_handoff(dir_pq)$data
  expect_equal(as.data.frame(a), as.data.frame(b))
})

test_that("levels 以外的值 → NA 並警告", {
  dir <- file.path(tempdir(), "handoff_bad")
  .write_mini_handoff(dir, "csv")
  path <- file.path(dir, "analysis.csv")
  lines <- readLines(path, encoding = "UTF-8")
  lines[2] <- sub('"女"', '"F"', lines[2], fixed = TRUE)
  writeLines(lines, path, useBytes = TRUE)
  expect_warning(h <- zs_read_handoff(dir), "levels 以外")
  expect_true(is.na(h$data$sex[1]))
})

test_that("缺少交接檔時錯誤訊息指向步驟 1", {
  expect_error(zs_read_handoff(tempdir()), "步驟 1")
})
