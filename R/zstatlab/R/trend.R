# SPDX-License-Identifier: MIT
# P3-04 M9 趨勢（FR-12）：時間序列折線＋置中移動平均，回傳 list(tables, plots, warnings, methods)。

#' 趨勢分析（FR-12）
#'
#' 對 \code{spec$date}（日期）與 \code{spec$value}（數值）畫時間序列折線，
#' 並疊加置中移動平均（視窗 \code{spec$moving_average}，預設 3；k 為偶數時
#' 左側多取一格）。\code{spec$group} 可選，指定後各組獨立計算與繪製。
#' 日期中斷（間隔明顯大於典型間隔）處不移動平均不跨越，重新起算。
#'
#' @param data 分析資料（data.frame）
#' @param spec config.resolved.json 的 modules.trend 區塊（date、value、group、moving_average）
#' @return list(tables, plots, warnings, methods)
#' @export
zs_trend <- function(data, spec) {
  date_v <- spec$date
  value_v <- spec$value
  group_v <- if (is.null(spec$group)) NULL else spec$group
  k <- if (is.null(spec$moving_average)) 3L else as.integer(spec$moving_average)
  if (k < 2L) stop("moving_average 需 ≥ 2。", call. = FALSE)

  need <- c(date_v, value_v, if (!is.null(group_v)) group_v)
  miss <- setdiff(need, names(data))
  if (length(miss)) {
    stop("趨勢分析找不到欄位：", paste(miss, collapse = "、"), call. = FALSE)
  }

  d <- data[, need, drop = FALSE]
  dt <- .zs_parse_dates(d[[date_v]])
  warn <- character(0)
  bad_date <- is.na(dt)
  if (any(bad_date)) {
    warn <- c(warn, sprintf("趨勢分析排除 %d 筆無法解析為日期的列。", sum(bad_date)))
  }
  d <- d[!bad_date, , drop = FALSE]
  dt <- dt[!bad_date]
  if (!is.numeric(d[[value_v]])) {
    stop("趨勢分析的數值欄位必須是連續數值：", value_v, call. = FALSE)
  }
  ok <- !is.na(d[[value_v]])
  if (any(!ok)) {
    warn <- c(warn, sprintf("趨勢分析排除 %d 筆數值缺值的列。", sum(!ok)))
    d <- d[ok, , drop = FALSE]
    dt <- dt[ok]
  }
  if (nrow(d) == 0L) stop("趨勢分析沒有可用的觀測。", call. = FALSE)

  if (!is.null(group_v)) {
    g <- if (is.factor(d[[group_v]])) d[[group_v]] else factor(d[[group_v]])
    d <- split(d, g)
    dates <- split(dt, g)
  } else {
    d <- list(無分組 = d)
    dates <- list(無分組 = dt)
  }

  ma_name <- sprintf("移動平均（k=%d）", k)
  series <- list()
  summary <- list()
  breaks_total <- 0L
  for (nm in names(d)) {
    s <- d[[nm]][, value_v]
    dt_g <- dates[[nm]]
    ord <- order(dt_g)
    dt_g <- dt_g[ord]
    s <- s[ord]
    runs <- .zs_date_runs(dt_g)
    breaks_total <- breaks_total + sum(runs[-1])
    ma <- .zs_centered_ma(s, runs, k)
    df <- data.frame(
      日期 = format(dt_g, "%Y-%m-%d"),
      數值 = s,
      stringsAsFactors = FALSE, check.names = FALSE
    )
    if (!is.null(group_v)) df$組別 <- nm
    df[[ma_name]] <- ma
    series[[length(series) + 1L]] <- df
    summary[[length(summary) + 1L]] <- data.frame(
      組別 = nm,
      觀測數 = length(s),
      期間起 = format(min(dt_g), "%Y-%m-%d"),
      期間訖 = format(max(dt_g), "%Y-%m-%d"),
      平均值 = round(mean(s), 4),
      最小值 = min(s),
      最大值 = max(s),
      stringsAsFactors = FALSE, check.names = FALSE
    )
  }
  series_tab <- do.call(rbind, series)
  summary_tab <- do.call(rbind, summary)
  rownames(series_tab) <- NULL
  rownames(summary_tab) <- NULL
  if (is.null(group_v)) summary_tab$組別 <- NULL

  pd <- series_tab
  pd$日期 <- as.Date(pd$日期)
  p <- ggplot2::ggplot(pd, ggplot2::aes(x = .data[["日期"]], y = .data[["數值"]])) +
    ggplot2::geom_line(linewidth = 0.5, colour = "grey45") +
    ggplot2::geom_point(size = 0.9, colour = "grey45") +
    ggplot2::geom_line(ggplot2::aes(y = .data[[ma_name]]),
                       linewidth = 0.9, colour = "firebrick", na.rm = TRUE) +
    ggplot2::labs(x = NULL, y = value_v, colour = NULL,
                  title = sprintf("%s 的時間序列與%s", value_v, ma_name)) +
    ggplot2::theme_minimal(base_size = 11)
  if (!is.null(group_v)) {
    p <- p + ggplot2::aes(colour = .data[["組別"]]) +
      ggplot2::theme(legend.position = "bottom")
  }

  if (breaks_total > 0L) {
    warn <- c(warn, sprintf(
      "偵測到 %d 處日期中斷（間隔明顯大於典型間隔），移動平均於中斷處重新起算。",
      breaks_total))
  }

  list(
    tables = list(series = series_tab, summary = summary_tab),
    plots = list(trend = p),
    warnings = warn,
    methods = c(
      sprintf("時間序列以折線呈現，並疊加置中移動平均（視窗 k = %d；k 為偶數時左側多取一格），視窗由設定檔 moving_average 指定。", k),
      "移動平均僅於日期連續段內計算：相鄰日期間隔大於典型間隔（中位數）1.5 倍視為中斷，中斷處重新起算，兩端不足一個視窗者留空。",
      sprintf("分組變數：%s。", if (is.null(group_v)) "無（整體序列）" else group_v),
      "月份摘要表列出各組觀測數、期間與數值範圍，供快速檢核。"
    )
  )
}

#' 日期字串安全解析：無法解析者 NA（as.Date 對非標準字串會直接錯誤）（內部）
.zs_parse_dates <- function(x) {
  x <- as.character(x)
  ok <- vapply(x, function(z) {
    !is.na(z) && inherits(tryCatch(as.Date(z), error = function(e) NULL), "Date")
  }, logical(1))
  parsed <- rep(NA_character_, length(x))
  if (any(ok)) parsed[ok] <- format(as.Date(x[ok]), "%Y-%m-%d")
  as.Date(parsed)
}

#' 日期連續段標記：TRUE＝新段起點（內部）
.zs_date_runs <- function(dt) {
  n <- length(dt)
  if (n == 1L) return(TRUE)
  gap <- as.numeric(diff(dt))
  typical <- stats::median(gap)
  brk <- gap > 1.5 * typical
  c(TRUE, brk)
}

#' 置中移動平均（僅於連續段內；兩端不足視窗者 NA）（內部）
.zs_centered_ma <- function(x, runs, k) {
  m <- k %/% 2L
  right <- if (k %% 2L == 1L) m else m - 1L   # 偶數視窗：左多一格
  seg <- cumsum(runs)
  out <- rep(NA_real_, length(x))
  for (s in unique(seg)) {
    idx <- which(seg == s)
    for (j in seq_along(idx)) {
      t <- idx[j]
      lo <- t - m
      hi <- t + right
      if (lo >= min(idx) && hi <= max(idx)) {
        out[t] <- mean(x[lo:hi])
      }
    }
  }
  out
}
