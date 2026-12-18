# SPDX-License-Identifier: MIT
# P1-08：zs_table_one——結構、檢定選擇、p/q/SMD 欄位開關、覆寫、lung 人數驗證。

.find_repo_file <- function(...) {
  parts <- as.list(c(...))
  candidates <- c(do.call(file.path, parts),
                  do.call(file.path, c(list("..", "..", "..", ".."), parts)))
  hit <- candidates[vapply(candidates, file.exists, logical(1))]
  if (length(hit) == 0L) NA_character_ else hit[[1L]]
}

.mini_data <- function() {
  set.seed(101)
  n <- 60
  data.frame(
    grp = factor(rep(c("A", "B"), each = n / 2)),
    sym = c(1:(n / 2), 11:(10 + n / 2)),          # 對稱、無離群 → Welch t
    skewy = c(rexp(n / 2), rexp(n / 2) + 0.5),    # 右偏 → Wilcoxon
    cat_ok = factor(rep(c("u", "v"), times = n / 2)),  # 期望次數充足 → 卡方
    # 8／60 為 v（兩組各 4）→ 最小期望次數 4 < 5 → Fisher
    cat_sparse = factor(rep(c("v", "u", "u", "u", "u", "u", "u", "u"),
                            length.out = n)),
    stringsAsFactors = FALSE
  )
}

spec_mini <- list(
  group = "grp", vars = c("sym", "skewy", "cat_ok", "cat_sparse"),
  show_p = TRUE, show_smd = TRUE, tests = list(),
  chisq_yates = TRUE, seed = 2026L
)

test_that("結構：四欄位齊全、表格欄位與列數", {
  res <- zs_table_one(.mini_data(), spec_mini)
  expect_setequal(names(res), c("tables", "plots", "warnings", "methods"))
  expect_type(res$warnings, "character")
  expect_type(res$methods, "character")
  tab <- res$tables$table_one
  # sym、skewy 各 1 列；cat_ok、cat_sparse 各 2 層級
  expect_identical(nrow(tab), 6L)
  expect_setequal(names(tab),
                  c("變數", "分類", "總計", "A", "B", "p 值", "q 值（BH）",
                    "檢定", "規則", "SMD"))
})

test_that("FR-15 分布圖：連續＝直方圖＋箱形圖、類別＝長條圖", {
  res <- zs_table_one(.mini_data(), spec_mini)
  expect_setequal(names(res$plots), c("hist_sym", "box_sym", "hist_skewy",
                                      "box_skewy", "bar_cat_ok", "bar_cat_sparse"))
  for (p in res$plots) expect_s3_class(p, "ggplot")
})

test_that("檢定選擇：對稱→Welch t、右偏→Wilcoxon、期望充足→卡方、稀疏→Fisher", {
  res <- zs_table_one(.mini_data(), spec_mini)
  tab <- res$tables$table_one
  expect_match(tab$檢定[tab$變數 == "sym"], "Welch t 檢定")
  expect_match(tab$規則[tab$變數 == "sym"], "分布近似對稱")
  expect_match(tab$檢定[tab$變數 == "skewy"], "Wilcoxon 秩和")
  expect_match(tab$檢定[tab$變數 == "cat_ok" & tab$分類 == "u"], "卡方檢定")
  expect_match(tab$檢定[tab$變數 == "cat_sparse" & tab$分類 == "u"], "Fisher 精確檢定")
})

test_that("SMD 數值：等距平移的合併變異數 SMD 可手算", {
  # A = 1..30、B = 11..40：樣本變異數恆為 30×899/12/29 = 77.5，
  # SMD = (15.5 − 25.5)/sqrt(77.5) = −10/sqrt(77.5)（A − B 方向）
  res <- zs_table_one(.mini_data(), spec_mini)
  tab <- res$tables$table_one
  expect_identical(tab$SMD[tab$變數 == "sym"],
                   sprintf("%.3f", -10 / sqrt(77.5)))
})

test_that("SMD > 0.1 產生不平衡警示", {
  res <- zs_table_one(.mini_data(), spec_mini)
  expect_true(any(grepl("組間不平衡", res$warnings)))
})

test_that("show_p=false：無 p/q 欄；show_smd=false：無 SMD 欄", {
  d <- .mini_data()
  no_p <- zs_table_one(d, list(group = "grp", vars = c("sym"),
                               show_p = FALSE, show_smd = TRUE, tests = list()))
  expect_false(any(grepl("p 值|q 值", names(no_p$tables$table_one))))
  no_smd <- zs_table_one(d, list(group = "grp", vars = c("sym"),
                                 show_p = TRUE, show_smd = FALSE, tests = list()))
  expect_false("SMD" %in% names(no_smd$tables$table_one))
})

test_that("tests 覆寫：指定 wilcoxon_rank_sum，規則欄寫「設定檔指定」", {
  d <- .mini_data()
  res <- zs_table_one(d, list(group = "grp", vars = c("sym"), show_p = TRUE,
                              show_smd = FALSE,
                              tests = list(sym = "wilcoxon_rank_sum")))
  tab <- res$tables$table_one
  expect_match(tab$檢定, "Wilcoxon 秩和")
  expect_identical(tab$規則, "設定檔指定")
})

test_that("三組：Welch ANOVA 與類別卡方、SMD 標（最大）", {
  # 三組各為等距數列（對稱、無離群值、n=30 不查 Shapiro）→ 確定走 C4
  d3 <- data.frame(
    grp = factor(rep(c("A", "B", "C"), each = 30)),
    sym = c(1:30, 11:40, 5:34),
    catv = factor(rep(c("u", "v"), times = 45)),
    stringsAsFactors = FALSE
  )
  res <- zs_table_one(d3, list(group = "grp", vars = c("sym", "catv"),
                               show_p = TRUE, show_smd = TRUE, tests = list()))
  tab <- res$tables$table_one
  expect_match(tab$檢定[tab$變數 == "sym"], "Welch ANOVA")
  expect_match(tab$SMD[tab$變數 == "sym"], "（最大）")
})

test_that("缺值：連續變數含 NA 產生警示", {
  d <- .mini_data()
  d$sym[1] <- NA
  res <- zs_table_one(d, spec_mini)
  expect_true(any(grepl("sym 有 1 筆缺值", res$warnings)))
})

test_that("paired=true：產生配對警示（規格未定義配對識別）", {
  res <- zs_table_one(.mini_data(), list(group = "grp", vars = c("sym"),
                                         show_p = FALSE, show_smd = FALSE,
                                         tests = list(), paired = TRUE))
  expect_true(any(grepl("配對", res$warnings)))
})

test_that("lung（若已產出 data/clean）：ecog_grp 人數合計 227＝女 90＋男 137、age 走 Welch t", {
  hd <- .find_repo_file("data", "clean")
  skip_if(is.na(hd), "data/clean 不存在（尚未執行步驟 1）")
  ho <- zs_read_handoff(hd)
  res <- zs_table_one(ho$data, list(
    group = "sex", vars = c("age", "ecog_grp", "ph.karno", "pat.karno",
                            "meal.cal", "wt.loss"),
    show_p = TRUE, show_smd = TRUE, tests = list(),
    chisq_yates = TRUE, seed = 2026L
  ))
  tab <- res$tables$table_one
  ecog <- tab[tab$變數 == "ecog_grp", ]
  num <- function(col) as.integer(sub(" \\(.*$", "", ecog[[col]]))
  expect_identical(sum(num("總計")), 227L)
  expect_identical(sum(num("女")), 90L)
  expect_identical(sum(num("男")), 137L)
  expect_match(tab$檢定[tab$變數 == "age"], "Welch t 檢定")
})
