# SPDX-License-Identifier: MIT
# P4-06 Shiny for Python 橋接（FR-14，§11 已決：Python 版以 Rscript 呼叫 R 分析模組並快取）。
# 由 apps/shiny_py/bridge.py 以子程序呼叫；結果寫成 UTF-8 JSON 或 PNG，避免主控台編碼問題。
# 用法：
#   Rscript bridge.R meta   <clean_dir> <out_json>
#   Rscript bridge.R table1 <clean_dir> <out_json> <group> <vars 以 | 分隔> <show_p 0|1> <show_smd 0|1> <seed>
#   Rscript bridge.R km     <clean_dir> <out_png> <group 或空字串> <width> <height>

args <- commandArgs(trailingOnly = TRUE)
mode <- args[1]
clean_dir <- args[2]
out_path <- args[3]

# 從 repo 根目錄執行（.Rprofile 啟用 renv）；載入核心套件
suppressPackageStartupMessages(library(zstatlab))

ho <- zs_read_handoff(clean_dir)
d <- ho$data
cfg <- ho$config
seed <- if (is.null(cfg$project$seed)) 2026L else as.integer(cfg$project$seed)

write_json_utf8 <- function(x, path) {
  jsonlite::write_json(x, path, auto_unbox = TRUE, pretty = FALSE,
                       na = "null", encodeJSONObject = "unicode")
}

if (mode == "meta") {
  factor_cols <- names(d)[vapply(d, is.factor, logical(1))]
  numeric_cols <- setdiff(names(d)[vapply(d, is.numeric, logical(1))], factor_cols)
  n_levels <- vapply(factor_cols, function(v) length(levels(droplevels(d[[v]]))), integer(1))
  surv <- cfg$modules$survival
  km_ok <- !is.null(surv) &&
    requireNamespace("zstatlab.km", quietly = TRUE) &&
    all(c(surv$time, surv$event) %in% names(d))
  out <- list(
    title = if (is.null(cfg$project$title)) "ZStat Lab 互動分析" else cfg$project$title,
    n = nrow(d),
    factor_cols = factor_cols,
    numeric_cols = numeric_cols,
    n_levels = stats::setNames(as.list(n_levels), factor_cols),
    km_available = km_ok,
    km_time = if (!is.null(surv)) surv$time else NULL,
    km_event = if (!is.null(surv)) surv$event else NULL
  )
  write_json_utf8(out, out_path)
  quit(status = 0)
}

if (mode == "table1") {
  group <- args[4]
  vars <- strsplit(args[5], "|", fixed = TRUE)[[1]]
  show_p <- args[6] == "1"
  show_smd <- args[7] == "1"
  seed_arg <- if (is.na(args[8]) || args[8] == "") seed else as.integer(args[8])
  res <- zs_table_one(d, list(
    group = group, vars = vars, paired = FALSE, pair_id = NULL,
    show_p = show_p, show_smd = show_smd,
    tests = list(), chisq_yates = TRUE, seed = seed_arg
  ))
  tab <- res$tables$table_one
  # data.frame → 列式 JSON（保留欄名）
  rows <- lapply(seq_len(nrow(tab)), function(i) as.list(tab[i, ]))
  out <- list(rows = rows, columns = names(tab), warnings = res$warnings)
  write_json_utf8(out, out_path)
  quit(status = 0)
}

if (mode == "km") {
  group <- args[4]
  width <- as.numeric(args[5])
  height <- as.numeric(args[6])
  surv <- cfg$modules$survival
  dd <- data.frame(
    tm = as.numeric(d[[surv$time]]),
    ev = as.integer(as.character(d[[surv$event]])),
    stringsAsFactors = FALSE
  )
  if (nzchar(group)) dd$grp <- droplevels(d[[group]])
  p <- if ("grp" %in% names(dd)) {
    zstatlab.km::zs_km_plot(dd, time = "tm", event = "ev", group = "grp")
  } else {
    zstatlab.km::zs_km_plot(dd, time = "tm", event = "ev", group = NULL)
  }
  grDevices::png(out_path, width = width, height = height, units = "px",
                 res = 110, type = "cairo")
  tryCatch(print(p), finally = grDevices::dev.off())
  quit(status = 0)
}

stop("未支援的模式：", mode, call. = FALSE)
