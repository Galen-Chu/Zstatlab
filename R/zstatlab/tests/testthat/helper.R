# SPDX-License-Identifier: MIT
# 測試共用：repo 檔案定位＋依目前交接檔的資料集跳過（lung／pbc 測試互不干擾）。

.find_repo_file <- function(...) {
  parts <- as.list(c(...))
  candidates <- c(do.call(file.path, parts),
                  do.call(file.path, c(list("..", "..", "..", ".."), parts)))
  hit <- candidates[vapply(candidates, file.exists, logical(1))]
  if (length(hit) == 0L) NA_character_ else hit[[1L]]
}

#' 目前 data/clean 的原始資料路徑是否含指定關鍵字（找不到交接檔→NA→跳過）
.handoff_matches <- function(pattern) {
  hd <- .find_repo_file("data", "clean")
  if (is.na(hd)) return(FALSE)
  cfg <- jsonlite::fromJSON(file.path(hd, "config.resolved.json"),
                            simplifyVector = FALSE)
  grepl(pattern, cfg$data$path)
}

.skip_unless_dataset <- function(pattern, label) {
  skip_if(is.na(.find_repo_file("data", "clean")),
          "data/clean 不存在（尚未執行步驟 1）")
  skip_if(!.handoff_matches(pattern),
          sprintf("目前 data/clean 不是 %s（最後執行的設定檔不同）", label))
  invisible(TRUE)
}
