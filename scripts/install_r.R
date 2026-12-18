# SPDX-License-Identifier: MIT
# 安裝三個本地 R 套件到 renv 專案庫（zstatlab 核心、zstatlab.km、zstatlab.roc）。
# 用法：Rscript scripts/install_r.R
args <- commandArgs(trailingOnly = FALSE)
root <- normalizePath(file.path(dirname(sub("^--file=", "", grep("^--file=", args, value = TRUE))), ".."), mustWork = FALSE)

lib <- .libPaths()[1]
dir.create(lib, showWarnings = FALSE, recursive = TRUE)
for (pkg in c("zstatlab", "zstatlab.km", "zstatlab.roc")) {
  message(sprintf("安裝 %s → %s", pkg, lib))
  install.packages(file.path(root, "R", pkg), lib = lib, repos = NULL, type = "source")
}
message("三個套件安裝完成")
