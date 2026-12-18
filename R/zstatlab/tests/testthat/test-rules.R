# SPDX-License-Identifier: MIT
# P1-06：規則引擎——每條規則至少一個觸發測試、tests 覆寫生效、門檻由檔案讀取。

# testthat 以 chdir=TRUE 載入測試檔（執行時工作目錄＝tests/testthat），
# 故以候選位置解析規則集路徑，不依賴執行時的工作目錄。
.find_rules_path <- function() {
  candidates <- c(
    file.path("..", "..", "..", "..", "spec", "test_selection_rules.yaml"),
    file.path("spec", "test_selection_rules.yaml")
  )
  hit <- candidates[vapply(candidates, file.exists, logical(1))]
  if (length(hit) == 0L) {
    stop("找不到規則集檔，候選位置：", paste(candidates, collapse = "、"))
  }
  hit[[1L]]
}

rules <- zs_load_rules(.find_rules_path())

test_that("偏態實作與 scipy/e1071 type-2 參考值一致（1e-12）", {
  expect_equal(zs_skewness(c(1, 2, 3, 4, 100)), 2.232395911636458, tolerance = 1e-12)
  expect_equal(zs_skewness(1:10), 0, tolerance = 1e-12)
  expect_equal(zs_skewness(c(10, 10, 10, 12, 13, 14, 15, 20, 30, 60)),
               2.4000059854417843, tolerance = 1e-12)
})

test_that("C1：任一組 n < 10 → 無母數（軌跡含 n 與門檻）", {
  set.seed(1)
  x <- c(rnorm(8), rnorm(100))
  g <- factor(c(rep("A", 8), rep("B", 100)))
  sel <- zs_select_test(x, g, rules, "independent_2")
  expect_identical(sel$test, "wilcoxon_rank_sum")
  expect_match(sel$trace, "n = 8 < 10")
  expect_identical(sel$summary, "median_iqr")
})

test_that("C2：偏態 ≥ 1 → 無母數（軌跡含偏態值）", {
  # 兩組各 n=100（避開 C1/C3），一組右偏（對數常態）
  set.seed(2)
  x <- c(rlnorm(100, 0, 1.2), rlnorm(100, 0.1, 1.2))
  g <- factor(rep(c("A", "B"), each = 100))
  sel <- zs_select_test(x, g, rules, "independent_2")
  expect_identical(sel$test, "wilcoxon_rank_sum")
  expect_match(sel$trace, "偏態")
})

test_that("C2：離群值 > 5% → 無母數", {
  set.seed(3)
  # B 組 6/50 = 12% 離群（左右對稱放置 → 偏態近似 0，證明由離群值比例觸發）
  x <- c(rnorm(50), rnorm(44), c(rep(-100, 3), rep(100, 3)))
  g <- factor(rep(c("A", "B"), each = 50))
  sel <- zs_select_test(x, g, rules, "independent_2")
  expect_identical(sel$test, "wilcoxon_rank_sum")
  expect_match(sel$trace, "離群值")
})

test_that("C3：n<30 且 Shapiro-Wilk 顯著 → 無母數", {
  set.seed(4)
  # 雙峰對稱分布：偏態≈0、無 IQR 離群值（避開 C2），但非常態 → Shapiro-Wilk 拒絕
  x <- c(sample(c(-2, 2), 15, replace = TRUE), sample(c(-2, 2), 15, replace = TRUE))
  g <- factor(rep(c("A", "B"), each = 15))
  sel <- zs_select_test(x, g, rules, "independent_2")
  expect_identical(sel$test, "wilcoxon_rank_sum")
  expect_match(sel$trace, "Shapiro-Wilk")
})

test_that("C4：對稱大樣本 → Welch t（平均±標準差）", {
  set.seed(5)
  x <- c(rnorm(100, 10, 2), rnorm(100, 10.2, 2))
  g <- factor(rep(c("A", "B"), each = 100))
  sel <- zs_select_test(x, g, rules, "independent_2")
  expect_identical(sel$test, "welch_t")
  expect_identical(sel$summary, "mean_sd")
  expect_match(sel$trace, "分布近似對稱")
})

test_that("三組以上：C4 → Welch ANOVA；C2 → Kruskal-Wallis", {
  set.seed(6)
  # n=150：IQR 抽樣雜訊小，等尺度偏態組不會誤觸 C2V
  g <- factor(rep(c("A", "B", "C"), each = 150))
  x <- c(rnorm(150), rnorm(150, 0.1), rnorm(150, -0.1))
  expect_identical(zs_select_test(x, g, rules, "independent_k")$test, "welch_anova")
  x2 <- c(rlnorm(150, 0, 1.5), rlnorm(150, 0, 1.5) + 1, rlnorm(150, 0, 1.5))
  expect_identical(zs_select_test(x2, g, rules, "independent_k")$test, "kruskal_wallis")
})

test_that("配對設計：C4 → 配對 t；C1 → 符號秩（x 傳入配對差值）", {
  set.seed(7)
  d_ok <- rnorm(100)          # 差值對稱大樣本
  d_small <- rnorm(8)         # 差值 n<10
  expect_identical(zs_select_test(d_ok, NULL, rules, "paired")$test, "paired_t")
  expect_identical(zs_select_test(d_small, NULL, rules, "paired")$test, "wilcoxon_signed_rank")
})

test_that("tests 覆寫：強制指定檢定，軌跡寫「設定檔指定」", {
  set.seed(8)
  x <- c(rnorm(100), rnorm(100))
  g <- factor(rep(c("A", "B"), each = 100))
  sel <- zs_select_test(x, g, rules, "independent_2", override = "wilcoxon_rank_sum")
  expect_identical(sel$test, "wilcoxon_rank_sum")
  expect_identical(sel$trace, "設定檔指定")
  expect_identical(sel$summary, "median_iqr")
})

test_that("門檻由檔案讀取：改 min_n 後同一筆資料換規則", {
  tmp <- tempfile(fileext = ".yaml")
  lines <- readLines(.find_rules_path(), encoding = "UTF-8")
  writeLines(sub("min_n: 10", "min_n: 200", lines), tmp, useBytes = TRUE)
  rules2 <- zs_load_rules(tmp)
  set.seed(9)
  x <- c(rnorm(100), rnorm(100))
  g <- factor(rep(c("A", "B"), each = 100))
  expect_identical(zs_select_test(x, g, rules)$test, "welch_t")        # 原門檻 → C4
  expect_identical(zs_select_test(x, g, rules2)$test, "wilcoxon_rank_sum") # 提高 min_n → C1
})

test_that("K1：期望次數充足 → 卡方（Yates 旗標傳遞）", {
  tab <- matrix(c(40, 60, 50, 50), nrow = 2, dimnames = list(c("a", "b"), c("A", "B")))
  sel <- zs_select_categorical(tab, rules, yates = TRUE)
  expect_identical(sel$test, "chisq")
  expect_true(sel$yates)
  expect_match(sel$trace, "最小期望次數")
  expect_identical(zs_select_categorical(tab, rules, yates = FALSE)$yates, FALSE)
})

test_that("K2：任一期望次數 < 5 → Fisher；大表 → 模擬版", {
  # 列合計 10/90、欄合計 40/60 → 最小期望次數 = 10×40/100 = 4 < 5
  tab22 <- matrix(c(2, 8, 38, 52), nrow = 2)
  expect_identical(zs_select_categorical(tab22, rules)$test, "fisher_exact")
  tab33 <- matrix(c(1, 8, 8, 8, 8, 8, 8, 8, 8), nrow = 3)
  sel <- zs_select_categorical(tab33, rules, design = "larger")
  expect_identical(sel$test, "fisher_simulated")
})

test_that("C2V：偏態×變異數比 > 2 → Welch t（軌跡含變異數比）", {
  set.seed(20)
  # 兩組皆右偏（會觸發 C2），但 B 組尺度 ×2 → 穩健變異數比 ≈ 4 > 2
  x <- c(rlnorm(100, 0, 1.2), rlnorm(100, 0, 1.2) * 2)
  g <- factor(rep(c("A", "B"), each = 100))
  sel <- zs_select_test(x, g, rules, "independent_2")
  expect_identical(sel$test, "welch_t")
  expect_identical(sel$summary, "mean_sd")
  expect_match(sel$trace, "變異數比")
})

test_that("C2V 不觸發：等變異數偏態 → 仍走 C2 無母數", {
  set.seed(21)
  x <- c(rlnorm(100, 0, 1.2), rlnorm(100, 0, 1.2))
  g <- factor(rep(c("A", "B"), each = 100))
  sel <- zs_select_test(x, g, rules, "independent_2")
  expect_identical(sel$test, "wilcoxon_rank_sum")
})

test_that("C2V 門檻由檔案讀取：改 variance_ratio_max 後同資料換規則", {
  set.seed(22)
  x <- c(rlnorm(100, 0, 1.2), rlnorm(100, 0, 1.2) * 2)
  g <- factor(rep(c("A", "B"), each = 100))
  tmp <- tempfile(fileext = ".yaml")
  lines <- readLines(.find_rules_path(), encoding = "UTF-8")
  writeLines(sub("variance_ratio_max: 2.0", "variance_ratio_max: 100.0", lines),
             tmp, useBytes = TRUE)
  rules2 <- zs_load_rules(tmp)
  expect_identical(zs_select_test(x, g, rules)$test, "welch_t")        # v0.5 → C2V
  expect_identical(zs_select_test(x, g, rules2)$test, "wilcoxon_rank_sum")  # 放寬 → C2
})

test_that("n < 10 且變異數比大 → C1 優先（仍無母數）", {
  set.seed(23)
  x <- c(rlnorm(8, 0, 1.2), rlnorm(8, 0, 1.2) * 2)
  g <- factor(rep(c("A", "B"), each = 8))
  sel <- zs_select_test(x, g, rules, "independent_2")
  expect_identical(sel$test, "wilcoxon_rank_sum")
  expect_match(sel$trace, "n = 8 < 10")
})

test_that("zs_test_label：未知 id 原樣回傳", {
  expect_identical(zs_test_label("welch_t"), "Welch t 檢定")
  expect_identical(zs_test_label("custom_thing"), "custom_thing")
})

test_that("R1：兩變數對稱且無離群值 → Pearson", {
  set.seed(10)
  x <- rnorm(120)
  y <- 0.6 * x + rnorm(120, 0, 0.8)
  sel <- zs_select_correlation(x, y, rules)
  expect_identical(sel$test, "pearson")
  expect_match(sel$trace, "Pearson")
})

test_that("R2：任一變數偏態 ≥ 1 → Spearman", {
  set.seed(11)
  x <- rlnorm(120, 0, 1.2)          # 右偏
  y <- 0.6 * log(x) + rnorm(120, 0, 0.5)
  sel <- zs_select_correlation(x, y, rules)
  expect_identical(sel$test, "spearman")
  expect_match(sel$trace, "Spearman")
})

test_that("相關規則覆寫與門檻由檔案讀取", {
  set.seed(12)
  x <- rnorm(120)
  y <- 0.6 * x + rnorm(120, 0, 0.8)
  # 覆寫生效
  expect_identical(zs_select_correlation(x, y, rules, override = "spearman")$trace,
                   "設定檔指定")
  # 降低 skew_abs_max 門檻後，同一筆資料改判 Spearman
  tmp <- tempfile(fileext = ".yaml")
  lines <- readLines(.find_rules_path(), encoding = "UTF-8")
  writeLines(sub("skew_abs_max: 1.0", "skew_abs_max: 0.01", lines), tmp, useBytes = TRUE)
  rules2 <- zs_load_rules(tmp)
  expect_identical(zs_select_correlation(x, y, rules)$test, "pearson")
  expect_identical(zs_select_correlation(x, y, rules2)$test, "spearman")
})
