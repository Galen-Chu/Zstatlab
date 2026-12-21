# SPDX-License-Identifier: MIT
# P4-05 Shiny for R 互動模式（FR-14）：讀 data/clean 交接檔，切換分組與變數後重新分析。
# 啟動方式（repo 根目錄）：Rscript -e 'shiny::runApp("apps/shiny_r")'
# 交接檔目錄可用環境變數 ZSTATLAB_CLEAN_DIR 覆寫（預設 data/clean）。

suppressPackageStartupMessages({
  library(shiny)
  library(zstatlab)
})

clean_dir <- Sys.getenv("ZSTATLAB_CLEAN_DIR", "data/clean")
ho <- tryCatch(zs_read_handoff(clean_dir), error = function(e) NULL)
if (is.null(ho)) {
  stop("找不到交接檔，請先執行步驟 1（python -m zstatlab.pipeline --config config.yml）：",
       clean_dir, call. = FALSE)
}
d <- ho$data
cfg <- ho$config
title_txt <- if (is.null(cfg$project$title)) "ZStat Lab 互動分析" else cfg$project$title
seed <- if (is.null(cfg$project$seed)) 2026L else as.integer(cfg$project$seed)

factor_cols <- Filter(function(v) is.factor(d[[v]]), names(d))
numeric_cols <- setdiff(names(d)[vapply(d, is.numeric, logical(1))], factor_cols)
# 預設分組：第一個層級數 2–5 的類別欄
default_group <- {
  cand <- factor_cols[vapply(factor_cols, function(v) {
    k <- length(levels(droplevels(d[[v]])))
    k >= 2L && k <= 5L
  }, logical(1))]
  if (length(cand)) cand[1] else factor_cols[1]
}

surv_cfg <- cfg$modules$survival
km_available <- !is.null(surv_cfg) &&
  requireNamespace("zstatlab.km", quietly = TRUE) &&
  !is.null(surv_cfg$time) && !is.null(surv_cfg$event) &&
  all(c(surv_cfg$time, surv_cfg$event) %in% names(d))

ui <- fluidPage(
  titlePanel(paste0(title_txt, "：互動分析")),
  sidebarLayout(
    sidebarPanel(
      selectInput("group", "分組變數", choices = factor_cols,
                  selected = default_group),
      selectInput("vars", "分析變數（Table 1，可多選）",
                  choices = c(numeric_cols, factor_cols),
                  selected = utils::head(numeric_cols, 3), multiple = TRUE),
      checkboxInput("show_p", "顯示 p 值（含 BH q）", value = TRUE),
      checkboxInput("show_smd", "顯示 SMD", value = TRUE),
      hr(),
      if (km_available) tagList(
        strong("KM 曲線（存活分析）"),
        selectInput("km_group", "KM 分組",
                    choices = c("(整體，不分組)" = "", factor_cols),
                    selected = "")
      ) else helpText("此資料未設定存活模組（或未安裝 zstatlab.km），KM 分頁停用。"),
      helpText("分析結果由 zstatlab 套件即時計算；方法說明同靜態報告。")
    ),
    mainPanel(
      tabsetPanel(
        tabPanel("Table 1",
                 tableOutput("t1"),
                 h4("警示"),
                 verbatimTextOutput("t1_warn")),
        tabPanel("分布圖", uiOutput("dist_slot")),
        tabPanel("KM 曲線",
                 if (km_available) plotOutput("km", height = 520)
                 else helpText("未啟用。"),
                 textOutput("km_note"))
      )
    )
  )
)

server <- function(input, output, session) {
  res_t1 <- reactive({
    req(input$group)
    req(length(input$vars) > 0)
    tryCatch(
      zs_table_one(d, list(
        group = input$group, vars = input$vars,
        paired = FALSE, pair_id = NULL,
        show_p = isTRUE(input$show_p), show_smd = isTRUE(input$show_smd),
        tests = list(), chisq_yates = TRUE, seed = seed
      )),
      error = function(e) NULL
    )
  })

  output$t1 <- renderTable({
    r <- res_t1()
    if (is.null(r)) return(NULL)
    r$tables$table_one
  }, striped = TRUE, bordered = TRUE, spacing = "s")

  output$t1_warn <- renderText({
    r <- res_t1()
    if (is.null(r)) return("分析失敗：請檢查分組／變數選擇。")
    if (length(r$warnings) == 0L) return("無警示。")
    paste(r$warnings, collapse = "\n")
  })

  # 分布圖：模組回傳的具名圖清單 → 動態 plotOutput
  output$dist_slot <- renderUI({
    r <- res_t1()
    if (is.null(r) || length(r$plots) == 0L) return(helpText("無圖可顯示。"))
    nms <- names(r$plots)
    # 兩欄排版
    tags$div(
      lapply(seq_along(nms), function(i) {
        tags$div(style = "display:inline-block;width:49%;vertical-align:top;",
                 plotOutput(paste0("dist_", i), height = 260))
      })
    )
  })
  observe({
    r <- res_t1()
    if (is.null(r)) return()
    for (i in seq_along(r$plots)) {
      local({
        idx <- i
        output[[paste0("dist_", idx)]] <-
          renderPlot(plot(r$plots[[idx]]))
      })
    }
  })

  output$km <- renderPlot({
    if (!km_available) return(NULL)
    grp <- input$km_group
    dd <- data.frame(
      tm = as.numeric(d[[surv_cfg$time]]),
      ev = as.integer(as.character(d[[surv_cfg$event]])),
      stringsAsFactors = FALSE
    )
    if (!identical(grp, "") && !is.null(grp)) dd$grp <- droplevels(d[[grp]])
    # 與 zs_survival 相同的呼叫形態（ zs_km_plot 內部以 do.call 內嵌公式與資料）
    if ("grp" %in% names(dd)) {
      print(zstatlab.km::zs_km_plot(dd, time = "tm", event = "ev", group = "grp"))
    } else {
      print(zstatlab.km::zs_km_plot(dd, time = "tm", event = "ev", group = NULL))
    }
  })
  output$km_note <- renderText({
    if (!km_available) return("此資料未設定存活模組。")
    sprintf("時間＝%s、事件＝%s（同 config 之 survival 設定）；KM 圖由 zstatlab.km（survminer）繪製。",
            surv_cfg$time, surv_cfg$event)
  })
}

app <- shinyApp(ui = ui, server = server)
