# SPDX-License-Identifier: MIT
# M5 前置：讀取 data/clean/ 交接檔（zs_read_handoff）。R 只讀檔案，不解析 config.yml。

#' 讀取交接檔
#'
#' 依 config.resolved.json 的 handoff.format 讀取 analysis.csv 或 analysis.parquet，
#' 並依 schema.json 還原欄位型態（類別→factor、levels 順序＝報告顯示順序）。
#'
#' @param dir data/clean 目錄
#' @return list(data=, config=, schema=)
#' @export
zs_read_handoff <- function(dir = "data/clean") {
  config_path <- file.path(dir, "config.resolved.json")
  if (!file.exists(config_path)) {
    stop("找不到交接檔：", config_path, "；請先執行步驟 1（python -m zstatlab.pipeline）", call. = FALSE)
  }
  config <- jsonlite::fromJSON(config_path, simplifyVector = FALSE)
  schema <- jsonlite::fromJSON(file.path(dir, "schema.json"), simplifyVector = FALSE)

  fmt <- config$handoff$format
  if (identical(fmt, "parquet")) {
    engine <- config$handoff$parquet_engine
    if (identical(engine, "arrow")) {
      if (!requireNamespace("arrow", quietly = TRUE)) {
        stop("handoff.parquet_engine = arrow 但未安裝 arrow 套件", call. = FALSE)
      }
      data <- arrow::read_parquet(file.path(dir, "analysis.parquet"))
    } else {
      data <- nanoparquet::read_parquet(file.path(dir, "analysis.parquet"))
    }
  } else {
    data <- utils::read.csv(
      file.path(dir, "analysis.csv"),
      fileEncoding = "UTF-8",
      stringsAsFactors = FALSE,
      check.names = FALSE,
    )
  }
  data <- .apply_schema(data, schema)
  list(data = data, config = config, schema = schema)
}

# 依 schema 還原型態：categorical→factor（levels 順序）、date→Date、continuous→numeric
.apply_schema <- function(data, schema) {
  cols <- schema$columns
  for (name in names(cols)) {
    if (!name %in% names(data)) next
    spec <- cols[[name]]
    type <- spec$type
    if (identical(type, "categorical")) {
      levels <- vapply(spec$levels, as.character, character(1))
      # 未知值（不在 levels 中）保持 NA 並警告，不默默丟棄
      vals <- as.character(data[[name]])
      unknown <- setdiff(unique(vals[!is.na(vals)]), levels)
      if (length(unknown) > 0) {
        warning("欄位 ", name, " 有 schema levels 以外的值：",
                paste(unknown, collapse = "、"), call. = FALSE)
      }
      data[[name]] <- factor(vals, levels = levels)
    } else if (identical(type, "date")) {
      data[[name]] <- as.Date(data[[name]])
    } else if (identical(type, "continuous")) {
      data[[name]] <- suppressWarnings(as.numeric(data[[name]]))
    }
    # id／text 維持字元向量
  }
  data
}
