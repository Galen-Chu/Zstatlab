# SPDX-License-Identifier: MIT
# 依序對三個本地 R 套件跑 testthat（zstatlab 核心、zstatlab.km、zstatlab.roc），任一失敗即非零結束。
# 資料集參考值測試只驗「目前 data/clean」所屬的資料集（其餘略過），
# 因此 CI 會對每份參考設定檔先跑 run.py 步驟 1–2，再呼叫本腳本一次。
# 前置：已執行 scripts/install_r.R（三個套件都先裝好，避免核心測試因 km／roc 未安裝而略過）。
# 用法：Rscript scripts/test_r.R（於 repo 根目錄執行）
.libPaths(c(renv::paths$library(), .libPaths()))
library(testthat)

for (pkg in c("zstatlab", "zstatlab.km", "zstatlab.roc")) {
  library(pkg, character.only = TRUE)
  cat(sprintf("== testthat: %s ==\n", pkg))
  test_dir(file.path("R", pkg, "tests", "testthat"), stop_on_failure = TRUE)
}
