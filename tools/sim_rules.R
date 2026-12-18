# SPDX-License-Identifier: MIT
# 規則集模擬驗證（spec/test_selection_rules.yaml 的 acceptance 區塊；P1-07 建立、P2-02 修訂後重跑）
#
# 做法：向量化 R 模擬——每情境 10,000 次，比較「規則集選檢定」的第一類錯誤率與檢定力，
# 對照「一律 Welch t」與「一律 Wilcoxon 秩和」兩個基準。
# 門檻只從 spec/test_selection_rules.yaml 讀取，本程式不修改任何門檻；
# 未達驗收標準的情境記入 OPEN_QUESTIONS.md（依 AGENTS.md 工作流程）。
#
# 執行：Rscript tools/sim_rules.R
# 輸出：docs/p1-07_rules_simulation.md（結果表與結論）

suppressPackageStartupMessages(library(zstatlab))

rules <- zs_load_rules("spec/test_selection_rules.yaml")
th <- rules$thresholds
acc <- rules$acceptance

NSIM <- 10000L
SEED <- 2026L          # spec/config.example.yml 的 project.seed
SHIFT <- 0.5           # H1 位移（組 A 標準差單位）；檢定力採相對比較，位移只需固定
ALPHA <- acc$type1_error$nominal

set.seed(SEED)

# ── 分布工廠：標準化為平均 0、SD 1，回傳 NSIM×n 矩陣 ─────────────────────
draw <- function(dist, nsim, n) {
  m <- matrix(0, nsim, n)
  if (dist == "normal") {
    m[] <- rnorm(nsim * n)
  } else if (dist == "lognormal") {          # σ=0.8，解析標準化
    s <- 0.8
    mu <- exp(s^2 / 2)
    sd_ <- sqrt((exp(s^2) - 1) * exp(s^2))
    m[] <- (rlnorm(nsim * n, 0, s) - mu) / sd_
  } else if (dist == "exponential") {        # Exp(1) 平移即平均 0、SD 1
    m[] <- rexp(nsim * n) - 1
  } else if (dist == "t_df3") {              # t(3) 乘 1/sqrt(3) 使變異數 1
    m[] <- rt(nsim * n, df = 3) / sqrt(3)
  } else if (dist == "outlier") {            # 92.5% N(0,1) + 7.5% N(0,1)+8，解析標準化
    p <- 0.075
    z <- rnorm(nsim * n)
    cont <- runif(nsim * n) < p
    raw <- ifelse(cont, z + 8, z)
    m[] <- (raw - p * 8) / sqrt(1 + p * (1 - p) * 64)
  } else {
    stop("未知分布：", dist)
  }
  m
}

# ── 向量化資料性質（與 zs_select_test 的計算一致）─────────────────────────
v_skew <- function(M) {                        # type-2 偏態，逐列
  n <- ncol(M)
  mu <- rowMeans(M)
  dc <- M - mu
  m2 <- rowMeans(dc^2)
  m3 <- rowMeans(dc^3)
  g1 <- m3 / m2^1.5
  g1 * sqrt(n * (n - 1)) / (n - 2)
}

v_outlier <- function(M, k) {                  # IQR 離群值比例，逐列
  q <- t(apply(M, 1, quantile, probs = c(0.25, 0.75)))
  iqr <- q[, 2] - q[, 1]
  lo <- q[, 1] - k * iqr
  hi <- q[, 2] + k * iqr
  rowMeans(M < lo | M > hi)                    # lo/hi 長度＝列數，逐行回收正確
}

v_shapiro <- function(M) {                     # 僅 n < small_n 時呼叫
  apply(M, 1, function(r) shapiro.test(r)$p.value)
}

# 依 C1–C4 向量化決策（two-group independent 設計；與 zs_select_test 等價）
v_decide <- function(X, Y) {
  sk <- pmax(abs(v_skew(X)), abs(v_skew(Y)))
  ou <- pmax(v_outlier(X, th$outlier_iqr_k), v_outlier(Y, th$outlier_iqr_k))
  v_iqr <- function(M) {
    q <- t(apply(M, 1, quantile, probs = c(0.25, 0.75)))
    q[, 2] - q[, 1]
  }
  ix <- v_iqr(X); iy <- v_iqr(Y)
  vr <- (pmax(ix, iy) / pmin(pmax(ix, 1e-12), pmax(iy, 1e-12)))^2  # 變異數尺度
  n <- ncol(X)
  if (n >= th$small_n) {
    sh <- rep(1, nrow(X))                      # C3 前件不成立，不需 Shapiro
  } else {
    sh <- pmin(v_shapiro(X), v_shapiro(Y))
  }
  # 注意：R 的 ifelse 輸出長度跟著 test 走，外層條件為純量會塌成長度 1；
  # 故以向量條件組合（C1 → C2V → C2/C3 → C4 的先後已內建於條件互斥）
  c1 <- n < th$min_n
  c2v <- !c1 & vr > th$variance_ratio_max
  c23 <- !c1 & !c2v &
    (sk >= th$skew_abs_max | ou > th$outlier_prop_max |
       (n < th$small_n & sh <= th$shapiro_alpha))
  ifelse(c1 | c23, "wilcoxon_rank_sum", "welch_t")
}

# ── p 值：welch_t 向量化；wilcoxon 逐列呼叫（與正式版同一 stats 函式）────
p_welch <- function(X, Y) {
  n <- ncol(X)
  mx <- rowMeans(X); my <- rowMeans(Y)
  vx <- rowSums((X - mx)^2) / (n - 1)
  vy <- rowSums((Y - my)^2) / (n - 1)
  se2 <- vx / n + vy / n
  tstat <- (my - mx) / sqrt(se2)
  df <- se2^2 / ((vx / n)^2 / (n - 1) + (vy / n)^2 / (n - 1))
  2 * pt(-abs(tstat), df)
}

p_wilcox <- function(X, Y) {
  out <- numeric(nrow(X))
  for (i in seq_len(nrow(X))) out[i] <- wilcox.test(X[i, ], Y[i, ])$p.value
  out
}

# ── 忠實度抽查：v_decide 與 zs_select_test 逐筆一致（各情境抽 60 筆）──────
fidelity_check <- function(X, Y, dist, n, vr) {
  idx <- sample(seq_len(nrow(X)), 60)
  ok <- vapply(idx, function(i) {
    sel <- zs_select_test(c(X[i, ], Y[i, ]),
                          factor(rep(c("A", "B"), each = ncol(X))), rules,
                          "independent_2")
    identical(sel$test, decision[i])
  }, logical(1))
  if (!all(ok)) stop(sprintf("向量化決策與 zs_select_test 不一致：%s n=%d vr=%d", dist, n, vr))
}

# ── 主迴圈 ────────────────────────────────────────────────────────────────
dists <- c("normal", "lognormal", "exponential", "t_df3", "outlier")
ns <- c(8L, 15L, 30L, 100L)
vrs <- c(1, 4)                                 # 變異數比（組 B SD ＝ 組 A SD × sqrt(vr)）

rows <- list()
for (dist in dists) {
  for (n in ns) {
    for (vr in vrs) {
      sb <- sqrt(vr)
      # H0：兩組同分布（組 B 乘 sb → 平均仍 0）
      X0 <- draw(dist, NSIM, n); Y0 <- draw(dist, NSIM, n) * sb
      # H1：組 B 平移 SHIFT（組 A SD 單位）
      X1 <- draw(dist, NSIM, n); Y1 <- draw(dist, NSIM, n) * sb + SHIFT
      for (hyp in c("H0", "H1")) {
        X <- if (hyp == "H0") X0 else X1
        Y <- if (hyp == "H0") Y0 else Y1
        decision <- v_decide(X, Y)
        if (hyp == "H0") fidelity_check(X, Y, dist, n, vr)
        pw <- p_welch(X, Y)
        pr <- p_wilcox(X, Y)
        p_rule <- ifelse(decision == "welch_t", pw, pr)
        rows[[length(rows) + 1L]] <- data.frame(
          distribution = dist, n_per_group = n, variance_ratio = vr,
          hypothesis = hyp,
          pct_wilcoxon = mean(decision == "wilcoxon_rank_sum"),
          type1_or_power = mean(p_rule <= ALPHA),
          power_always_welch = mean(pw <= ALPHA),
          power_always_wilcox = mean(pr <= ALPHA)
        )
      }
      cat(sprintf("完成 %s n=%d vr=%d\n", dist, n, vr))
    }
  }
}

res <- do.call(rbind, rows)

# ── 驗收判定 ──────────────────────────────────────────────────────────────
h0 <- res[res$hypothesis == "H0", ]
h1 <- res[res$hypothesis == "H1", ]
h0$type1_ok <- h0$type1_or_power >= acc$type1_error$lower &
  h0$type1_or_power <= acc$type1_error$upper
h1$power_ok <- h1$type1_or_power >=
  pmax(h1$power_always_welch, h1$power_always_wilcox) - 0.05

con <- file("docs/p1-07_rules_simulation.md", open = "wt", encoding = "UTF-8")
sink(con)
cat("# 規則集模擬驗證結果\n\n")
cat(sprintf("規則集版本：v%s；產出時間：%s；模擬次數／情境：%d；seed：%d；H1 位移：%.1f SD\n\n",
            rules$version, format(Sys.time()), NSIM, SEED, SHIFT))
cat("規則集 v0.5（2026-12-18 D2 決策）新增 C2V：組間穩健變異數比 > 2 時即使偏態也改用 Welch t。\n\n")
cat("驗收標準（spec/test_selection_rules.yaml acceptance）：\n\n")
cat(sprintf("- 第一類錯誤率：名目 %.2f，允許區間 [%.2f, %.2f]\n",
            ALPHA, acc$type1_error$lower, acc$type1_error$upper))
cat("- 檢定力：不低於「一律 Welch t」與「一律 Wilcoxon」較佳者減 0.05\n\n")
cat("## 第一類錯誤率（H0）\n\n")
cat("| 分布 | 每組 n | 變異數比 | 規則集 | 一律 Welch | 一律 Wilcox | 選 Wilcox 比例 | 達標 |\n")
cat("|---|---|---|---|---|---|---|---|\n")
for (i in seq_len(nrow(h0))) {
  cat(sprintf("| %s | %d | %d | %.4f | %.4f | %.4f | %.1f%% | %s |\n",
              h0$distribution[i], h0$n_per_group[i], h0$variance_ratio[i],
              h0$type1_or_power[i], h0$power_always_welch[i],
              h0$power_always_wilcox[i], 100 * h0$pct_wilcoxon[i],
              ifelse(h0$type1_ok[i], "✓", "✗")))
}
cat("\n## 檢定力（H1，位移 0.5 SD）\n\n")
cat("| 分布 | 每組 n | 變異數比 | 規則集 | 一律 Welch | 一律 Wilcox | 較佳基準 | 達標 |\n")
cat("|---|---|---|---|---|---|---|---|\n")
for (i in seq_len(nrow(h1))) {
  best <- max(h1$power_always_welch[i], h1$power_always_wilcox[i])
  cat(sprintf("| %s | %d | %d | %.4f | %.4f | %.4f | %.4f | %s |\n",
              h1$distribution[i], h1$n_per_group[i], h1$variance_ratio[i],
              h1$type1_or_power[i], h1$power_always_welch[i],
              h1$power_always_wilcox[i], best,
              ifelse(h1$power_ok[i], "✓", "✗")))
}
cat(sprintf("\n## 摘要\n\n- 第一類錯誤率達標情境：%d／%d\n- 檢定力達標情境：%d／%d\n",
            sum(h0$type1_ok), nrow(h0), sum(h1$power_ok), nrow(h1)))
sink()
close(con)

write.csv(res, "docs/p1-07_rules_simulation.csv", row.names = FALSE, fileEncoding = "UTF-8")
cat("結果已寫入 docs/p1-07_rules_simulation.md 與 .csv\n")
