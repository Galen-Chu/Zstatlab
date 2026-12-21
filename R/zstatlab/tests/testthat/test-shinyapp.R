# SPDX-License-Identifier: MIT
# P4-05 Shiny for R（FR-14）：app 物件建構、server 邏輯（testServer 無瀏覽器）、分組切換重算。

test_that("Shiny app：建構與 server 切換分組後 Table 1 重算", {
  skip_if_not_installed("shiny")
  hd <- .find_repo_file("data", "clean")
  skip_if(is.na(hd), "data/clean 不存在（尚未執行步驟 1）")
  app_path <- .find_repo_file("apps", "shiny_r", "app.R")
  skip_if(is.na(app_path), "找不到 apps/shiny_r/app.R")

  # 在隔離環境載入 app（交接檔目錄由環境變數指向測試用 handoff）
  app_env <- new.env(parent = globalenv())
  Sys.setenv(ZSTATLAB_CLEAN_DIR = hd)
  on.exit(Sys.unsetenv("ZSTATLAB_CLEAN_DIR"), add = TRUE)
  source(app_path, local = app_env)
  expect_s3_class(app_env$app, "shiny.appobj")

  fac_cols <- names(app_env$d)[vapply(app_env$d, is.factor, logical(1))]
  num_cols <- setdiff(names(app_env$d)[vapply(app_env$d, is.numeric, logical(1))],
                      fac_cols)
  g1 <- app_env$default_group
  v1 <- utils::head(num_cols, 2)

  shiny::testServer(app_env$server, {
    session$setInputs(group = g1, vars = v1, show_p = TRUE, show_smd = TRUE)
    r <- res_t1()
    expect_false(is.null(r))
    expect_gt(nrow(r$tables$table_one), 0L)
    expect_true(any(grepl("檢定", names(r$tables$table_one))))

    # 切換到另一個類別欄 → 重新分析成功
    other <- setdiff(fac_cols, g1)
    if (length(other) > 0L) {
      session$setInputs(group = other[1])
      r2 <- res_t1()
      expect_false(is.null(r2))
      expect_gt(nrow(r2$tables$table_one), 0L)
    }
  })
})
