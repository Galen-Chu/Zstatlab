# SPDX-License-Identifier: MIT
# P1-12 zs_run：讀交接檔、依 config 啟用模組、存 output/results/<模組>.rds 與 index.json。

#' 執行步驟 2：R 端分析
#'
#' 讀取 data/clean 交接檔，依 config.resolved.json 的 modules 區塊依序執行
#' 分析模組，結果存為 <out_dir>/<模組>.rds，並寫出 <out_dir>/index.json。
#' 擴充套件未安裝時略過該模組並在 index 註明。
#'
#' @param clean_dir 交接檔目錄（data/clean）
#' @param out_dir 結果目錄（output/results）
#' @return invisible(list(模組 = 結果))
#' @export
zs_run <- function(clean_dir = "data/clean", out_dir = "output/results") {
  ho <- zs_read_handoff(clean_dir)
  data <- ho$data
  cfg <- ho$config
  mods <- cfg$modules
  stats_cfg <- cfg$statistics
  seed <- cfg$project$seed
  if (is.null(mods)) {
    stop("設定檔缺少 modules 區塊（config.resolved.json）。", call. = FALSE)
  }

  # 報告（步驟 3）只讀 output/results：把專案標題、資料雜湊與清理紀錄一併放入 index
  data_file <- if (file.exists(file.path(clean_dir, "analysis.csv"))) {
    "analysis.csv"
  } else if (file.exists(file.path(clean_dir, "analysis.parquet"))) {
    "analysis.parquet"
  } else {
    stop("交接檔目錄缺少 analysis.csv／analysis.parquet：", clean_dir, call. = FALSE)
  }
  data_sha <- digest::digest(file.path(clean_dir, data_file), algo = "sha256", file = TRUE)
  clean_log <- NULL
  if (file.exists(file.path(clean_dir, "clean_log.csv"))) {
    clean_log <- utils::read.csv(file.path(clean_dir, "clean_log.csv"),
                                 fileEncoding = "UTF-8", stringsAsFactors = FALSE)
  }
  health_check <- NULL
  if (file.exists(file.path(clean_dir, "health_check.csv"))) {
    health_check <- utils::read.csv(file.path(clean_dir, "health_check.csv"),
                                    fileEncoding = "UTF-8", stringsAsFactors = FALSE)
  }

  plan <- list()
  add <- function(name, spec, fn, available = TRUE, unavailable_msg = NULL) {
    plan[[length(plan) + 1L]] <<- list(name = name, spec = spec, fn = fn,
                                       available = available,
                                       unavailable_msg = unavailable_msg)
  }

  if (!is.null(mods$table_one)) {
    to <- mods$table_one
    add("table_one", list(
      group = to$group,
      vars = unlist(to$vars),
      paired = isTRUE(to$paired),
      pair_id = to$pair_id,
      show_p = isTRUE(to$show_p),
      show_smd = isTRUE(to$show_smd),
      tests = if (is.null(to$tests)) list() else unlist(to$tests),
      chisq_yates = if (is.null(stats_cfg$chisq_yates)) TRUE else isTRUE(stats_cfg$chisq_yates),
      seed = seed
    ), zs_table_one)
  }

  if (!is.null(mods$correlation)) {
    add("correlation", list(
      vars = unlist(mods$correlation$vars)
    ), zs_correlation)
  }

  if (!is.null(mods$survival)) {
    add("survival", list(
      time = mods$survival$time,
      event = mods$survival$event,
      group = mods$survival$group  # 允許 NULL：僅整體 KM
    ), zs_survival)
  }

  if (!is.null(mods$cox)) {
    time_v <- if (is.null(mods$cox$time)) mods$survival$time else mods$cox$time
    event_v <- if (is.null(mods$cox$event)) mods$survival$event else mods$cox$event
    if (is.null(time_v) || is.null(event_v)) {
      stop("Cox 模組需要 time／event（modules.cox 或 modules.survival 擇一提供）。", call. = FALSE)
    }
    add("cox", list(
      time = time_v, event = event_v,
      covariates = unlist(mods$cox$covariates),
      strata = if (is.null(mods$cox$strata)) character(0) else unlist(mods$cox$strata)
    ), zs_cox)
  }

  if (!is.null(mods$regression)) {
    rg <- mods$regression
    add("regression", list(
      type = rg$type,
      outcome = rg$outcome,
      covariates = unlist(rg$covariates)
    ), function(data, spec) {
      switch(spec$type,
             linear = zs_linear(data, spec),
             logistic = zs_logistic(data, spec),
             stop("未支援的迴歸類型（type）：", spec$type, call. = FALSE))
    })
  }

  if (!is.null(mods$roc)) {
    add("roc", list(
      outcome = mods$roc$outcome,
      predictors = unlist(mods$roc$predictors),
      model = unlist(mods$roc$model),
      time_dependent = mods$roc$time_dependent,
      cross_validation = mods$roc$cross_validation,
      seed = seed
    ), function(data, spec) zstatlab.roc::zs_roc(data, spec),
      available = requireNamespace("zstatlab.roc", quietly = TRUE),
      unavailable_msg = "未安裝 zstatlab.roc，ROC 分析已停用。")
  }

  if (!is.null(mods$trend)) {
    add("trend", list(
      date = mods$trend$date,
      value = mods$trend$value,
      group = mods$trend$group,
      moving_average = mods$trend$moving_average
    ), zs_trend)
  }

  invisible(.zs_execute_plan(plan, data, out_dir, meta = list(
    zstatlab_version = as.character(utils::packageVersion("zstatlab")),
    title = if (is.null(cfg$project$title)) "分析報告" else cfg$project$title,
    data_file = data_file,
    data_sha256 = data_sha,
    clean_log = clean_log,
    health_check = health_check
  )))
}

#' 依計畫執行模組並寫出結果檔與 index.json（內部）
.zs_execute_plan <- function(plan, data, out_dir, meta = list()) {
  dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
  results <- list()
  entries <- list()
  for (p in plan) {
    if (!isTRUE(p$available)) {
      message(p$unavailable_msg)
      entries[[length(entries) + 1L]] <- list(
        name = p$name, file = NA_character_, status = "skipped",
        reason = p$unavailable_msg
      )
      next
    }
    t0 <- proc.time()[["elapsed"]]
    res <- tryCatch(
      p$fn(data, p$spec),
      error = function(e) stop(sprintf("模組 %s 執行失敗：%s", p$name, conditionMessage(e)), call. = FALSE)
    )
    f <- file.path(out_dir, paste0(p$name, ".rds"))
    saveRDS(res, f)
    entries[[length(entries) + 1L]] <- list(
      name = p$name, file = basename(f), status = "ok",
      seconds = round(proc.time()[["elapsed"]] - t0, 3)
    )
    results[[p$name]] <- res
  }
  index <- utils::modifyList(
    list(
      generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"),
      n = nrow(data),
      modules = entries
    ),
    meta
  )
  jsonlite::write_json(index, file.path(out_dir, "index.json"),
                       auto_unbox = TRUE, pretty = TRUE, na = "null")
  invisible(results)
}
