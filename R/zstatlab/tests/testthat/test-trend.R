# SPDX-License-Identifier: MIT
# P3-04 M9 趨勢：置中移動平均（奇偶視窗、端點 NA、日期中斷）、分組、錯誤訊息、ldeaths 參考值。

test_that("置中移動平均：奇數視窗與手算一致、兩端 NA", {
  d <- data.frame(
    date = sprintf("2020-%02d-01", rep(1:12, length.out = 12)),
    v = c(1, 3, 5, 7, 9, 11, 13, 15, 17, 19, 21, 23)
  )
  res <- zs_trend(d, list(date = "date", value = "v", group = NULL, moving_average = 3L))
  s <- res$tables$series
  expect_identical(nrow(s), 12L)
  expect_true(is.na(s$`移動平均（k=3）`[1]))
  expect_true(is.na(s$`移動平均（k=3）`[12]))
  expect_equal(s$`移動平均（k=3）`[2], 3)
  expect_equal(s$`移動平均（k=3）`[6], 11)
  expect_equal(s$`移動平均（k=3）`[11], 21)
})

test_that("偶數視窗：左多取一格（k=4 → t-2..t+1）", {
  v <- c(2, 4, 6, 8, 10, 12, 100)
  d <- data.frame(date = sprintf("2021-%02d-01", 1:7), v = v)
  res <- zs_trend(d, list(date = "date", value = "v", group = NULL, moving_average = 4L))
  ma <- res$tables$series$`移動平均（k=4）`
  # 位置 3 的視窗＝1..4 列；位置 4＝2..5；位置 6＝4..7
  expect_equal(ma[3], mean(v[1:4]))
  expect_equal(ma[4], mean(v[2:5]))
  expect_equal(ma[6], mean(v[4:7]))
  expect_true(all(is.na(ma[c(1, 2, 7)])))
})

test_that("日期中斷：不跨越計算並警示；未排序輸入先排序", {
  dates <- c(sprintf("2020-%02d-01", 1:9), "2021-03-01", "2021-04-01")
  v <- 1:11
  d <- data.frame(date = dates, v = v)
  d <- d[c(2, 1, 3:11), ]   # 打亂前兩列，模組應先依日期排序
  res <- zs_trend(d, list(date = "date", value = "v", group = NULL, moving_average = 3L))
  expect_identical(res$tables$series$日期[1], "2020-01-01")
  expect_true(any(grepl("日期中斷", res$warnings)))
  ma <- res$tables$series$`移動平均（k=3）`
  # 中斷前後各端點為 NA；第 9 列（2020-09）右側無鄰居 → NA；第 10 列（2021-03）左側無鄰居 → NA
  expect_true(is.na(ma[9]))
  expect_true(is.na(ma[10]))
  expect_equal(ma[2], 2)   # mean(1,2,3) 未受打亂與中斷影響
})

test_that("分組：各組獨立計算；摘要表依組列出", {
  make <- function(g, off) data.frame(
    date = sprintf("2022-%02d-01", 1:6),
    v = off + (1:6),
    g = g
  )
  d <- rbind(make("A", 0), make("B", 100))
  res <- zs_trend(d, list(date = "date", value = "v", group = "g", moving_average = 3L))
  s <- res$tables$series
  expect_identical(nrow(s), 12L)
  a2 <- s$`移動平均（k=3）`[s$組別 == "A"][2]
  b2 <- s$`移動平均（k=3）`[s$組別 == "B"][2]
  expect_equal(a2, 2)
  expect_equal(b2, 102)
  sm <- res$tables$summary
  expect_setequal(sm$組別, c("A", "B"))
  expect_equal(sm$平均值[sm$組別 == "B"], 103.5)   # mean(101:106)
  expect_s3_class(res$plots$trend, "ggplot")
})

test_that("錯誤與缺值：欄位錯誤、非數值、moving_average < 2、壞日期排除", {
  d <- data.frame(date = sprintf("2023-%02d-01", 1:6), v = 1:6, g = "x")
  expect_error(zs_trend(d, list(date = "nope", value = "v", group = NULL)), "找不到欄位")
  expect_error(zs_trend(d, list(date = "date", value = "g", group = NULL)), "連續數值")
  expect_error(zs_trend(d, list(date = "date", value = "v", group = NULL, moving_average = 1L)),
               "≥ 2")
  d2 <- data.frame(date = c("not-a-date", sprintf("2023-%02d-01", 1:5)), v = 1:6)
  res <- zs_trend(d2, list(date = "date", value = "v", group = NULL))
  expect_identical(nrow(res$tables$series), 5L)
  expect_true(any(grepl("無法解析為日期", res$warnings)))
})

test_that("ldeaths：72 個月、首年末端移動平均與參考值一致", {
  ref_path <- .find_repo_file("spec", "reference_values.yaml")
  skip_if(is.na(ref_path), "找不到 reference_values.yaml")
  ref <- yaml::read_yaml(ref_path)$ldeaths$trend
  d <- data.frame(
    date = format(as.Date(sprintf("%d-%02d-01",
                                  floor(time(datasets::ldeaths)),
                                  cycle(datasets::ldeaths))), "%Y-%m-%d"),
    deaths = as.numeric(datasets::ldeaths)
  )
  res <- zs_trend(d, list(date = "date", value = "deaths", group = NULL, moving_average = 3L))
  s <- res$tables$series
  expect_identical(nrow(s), ref$"n")
  expect_equal(s$`移動平均（k=3）`[2], ref$ma_1974_02, tolerance = 1e-6)
  expect_equal(s$`移動平均（k=3）`[12], ref$ma_1974_12, tolerance = 1e-6)
  expect_equal(s$`移動平均（k=3）`[71], ref$ma_1979_11, tolerance = 1e-6)
  expect_true(is.na(s$`移動平均（k=3）`[1]))
  expect_true(is.na(s$`移動平均（k=3）`[72]))   # 序列末端不足視窗
  expect_length(res$warnings, 0L)
})

test_that("UKDriverDeaths：192 個月、k=12 跨年視窗與手算一致", {
  ref_path <- .find_repo_file("spec", "reference_values.yaml")
  skip_if(is.na(ref_path), "找不到 reference_values.yaml")
  ref <- yaml::read_yaml(ref_path)$ukdriverdeaths$trend
  ud <- datasets::UKDriverDeaths
  v <- as.numeric(ud)
  d <- data.frame(
    date = format(as.Date(sprintf("%d-%02d-01", floor(time(ud)), cycle(ud))), "%Y-%m-%d"),
    deaths = v
  )
  res <- zs_trend(d, list(date = "date", value = "deaths", group = NULL, moving_average = 12L))
  s <- res$tables$series
  ma <- s$`移動平均（k=12）`
  expect_identical(nrow(s), ref$"n")
  expect_identical(which(!is.na(ma))[1], ref$first_ma_idx)
  expect_equal(ma[13], mean(v[7:18]), tolerance = 1e-10)
  expect_equal(ma[13], ref$ma_1970_01, tolerance = 1e-6)
  expect_equal(ma[186], mean(v[180:191]), tolerance = 1e-10)
  expect_equal(ma[186], ref$ma_1984_06, tolerance = 1e-6)
  expect_length(res$warnings, 0L)
})
