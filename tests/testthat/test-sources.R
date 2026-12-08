# ggfast_source(): layers read DuckDB / Arrow data in batches, and give the
# same layer data, legends and pictures as the plot of the collected data.

skip_if_no_duckdb <- function() {
  for (p in c("duckdb", "DBI", "dplyr", "dbplyr")) skip_if_not_installed(p)
}

src_data <- function(n = 6000, seed = 1) {
  set.seed(seed)
  d <- data.frame(
    x = rnorm(n), y = rnorm(n), t = seq_len(n),
    v = cumsum(rnorm(n)),
    g = sample(c("a", "b", "c"), n, TRUE),
    k = sample(1:4, n, TRUE),
    f = factor(sample(c("u", "v"), n, TRUE), levels = c("v", "u")),
    lg = sample(c(TRUE, FALSE, NA), n, TRUE),
    w = runif(n),
    wi = sample(1:3, n, TRUE),
    stringsAsFactors = FALSE)
  d$x[c(3, n %/% 3, n - 2)] <- NA
  d$y[17] <- Inf
  d$v[c(10, 11, 12, n %/% 2, n - 1)] <- NA
  d$v[n %/% 2 + 7] <- -Inf
  d$tu <- sample(d$t)            # unsorted run axis
  d$tt <- round(d$t / 7)         # ties on the run axis
  d
}

duck_src <- function(d, batch_size = 997) {
  con <- DBI::dbConnect(duckdb::duckdb())
  withr::defer(DBI::dbDisconnect(con, shutdown = TRUE), envir = parent.frame())
  DBI::dbWriteTable(con, "t", d)
  tb <- dplyr::tbl(con, "t")
  list(src = ggfast_source(tb, batch_size = batch_size),
       df = as.data.frame(dplyr::collect(tb)), tbl = tb)
}

# Messages and warnings of building `p`, and its layer data.
build_msgs <- function(p, i = 1L) {
  msgs <- character()
  warns <- character()
  ld <- withCallingHandlers(layer_data(p, i),
    message = function(m) {
      msgs <<- c(msgs, conditionMessage(m))
      invokeRestart("muffleMessage")
    },
    warning = function(w) {
      warns <<- c(warns, conditionMessage(w))
      invokeRestart("muffleWarning")
    })
  list(data = ld, messages = msgs, warnings = warns)
}

# Same layer data, warnings and messages as the plot of the collected data,
# and the source read in batches (no "reads all rows" message).
# `tol`: NULL for identical layer data; else the tolerance for sums of
# non-integer weights, which are added in another order.
expect_source_same <- function(p_src, p_df, tol = NULL) {
  compat_reset()
  a <- build_msgs(p_src)
  compat_reset()
  b <- build_msgs(p_df)
  # without nanoarrow, DuckDB results are fetched whole, which is said once
  a$messages <- a$messages[!grepl("nanoarrow", a$messages)]
  expect_false(any(grepl("reads all rows", a$messages)))
  if (is.null(tol)) {
    expect_identical(a$data, b$data)
  } else {
    expect_equal(a$data, b$data, tolerance = tol)
  }
  expect_identical(a$warnings, b$warnings)
  expect_identical(a$messages, b$messages)
}

expect_same_png <- function(p_src, p_df) {
  skip_if_not_installed("ragg")
  skip_if_not_installed("png")
  f1 <- withr::local_tempfile(fileext = ".png")
  f2 <- withr::local_tempfile(fileext = ".png")
  suppressWarnings(render_png(p_src, f1, 500, 350))
  suppressWarnings(render_png(p_df, f2, 500, 350))
  expect_identical(png::readPNG(f1), png::readPNG(f2))
}

test_that("ggfast_source() wraps lazy tables and passes through ggplot()", {
  skip_if_no_duckdb()
  s <- duck_src(src_data(200))
  expect_s3_class(s$src, "ggfast_source")
  expect_identical(ggfast_source(s$src), s$src)
  expect_output(print(s$src), "Columns: x <numeric>")
  p <- ggplot2::ggplot(s$src, ggplot2::aes(x))
  expect_s3_class(p@data, "ggfast_source")
  expect_error(ggfast_source(1:3), "lazy table")
  expect_error(ggfast_source(tempfile(fileext = ".parquet")), "does not exist")
  expect_error(ggfast_source(s$tbl, batch_size = 0), "positive")
})

test_that("the histogram family reads a DuckDB source in batches", {
  skip_if_no_duckdb()
  s <- duck_src(src_data())
  library(ggplot2)
  for (with in list(
    function(d) ggplot(d, aes(x)) + geom_histogram_fast(bins = 40),
    function(d) ggplot(d, aes(x, fill = g)) + geom_histogram_fast(binwidth = 0.25) + facet_wrap(~k),
    function(d) ggplot(d, aes(x, colour = f)) + geom_freqpoly_fast(bins = 25) +
      facet_grid(lg ~ ., scales = "free_y"),
    function(d) ggplot(d, aes(y = x)) + geom_histogram_fast(bins = 30) + scale_y_reverse(),
    function(d) ggplot(d, aes(x = 10^x)) + geom_histogram_fast(bins = 30) + scale_x_log10(),
    function(d) ggplot(d, aes(x, y)) + geom_bin_2d_fast(bins = 20),
    function(d) ggplot(d, aes(x, y)) + geom_bin_2d_fast(bins = 15, drop = FALSE) + facet_wrap(~g),
    function(d) ggplot(d, aes(x, y, weight = wi)) + geom_bin_2d_fast(bins = 15)
  )) {
    expect_source_same(with(s$src), with(s$df))
  }
  p <- ggplot(s$src, aes(x)) + geom_histogram_fast(bins = 40)
  b <- suppressWarnings(ggplot_build(p))
  st <- bins_last_build(p@layers[[1]])
  expect_identical(st$mode, "reduced")
  expect_identical(st$n_in, nrow(s$df))
  # weights that are not integers: sums in another order
  expect_source_same(ggplot(s$src, aes(x, weight = w)) + geom_histogram_fast(bins = 40),
                     ggplot(s$df, aes(x, weight = w)) + geom_histogram_fast(bins = 40),
                     tol = 1e-12)
  expect_same_png(ggplot(s$src, aes(x, fill = g)) + geom_histogram_fast(bins = 40),
                  ggplot(s$df, aes(x, fill = g)) + geom_histogram_fast(bins = 40))
})

test_that("hexagons read a DuckDB source in batches", {
  skip_if_no_duckdb()
  skip_if_not_installed("hexbin")
  s <- duck_src(src_data())
  library(ggplot2)
  expect_source_same(ggplot(s$src, aes(x, y)) + geom_hex_fast(bins = 20),
                     ggplot(s$df, aes(x, y)) + geom_hex_fast(bins = 20))
  expect_source_same(ggplot(s$src, aes(x, y, weight = wi)) + geom_hex_fast(bins = 12) +
                       facet_wrap(~f),
                     ggplot(s$df, aes(x, y, weight = wi)) + geom_hex_fast(bins = 12) +
                       facet_wrap(~f))
})

test_that("bars and counts read a DuckDB source in one pass", {
  skip_if_no_duckdb()
  s <- duck_src(src_data())
  library(ggplot2)
  for (with in list(
    function(d) ggplot(d, aes(g)) + geom_bar_fast(),
    function(d) ggplot(d, aes(k, fill = g)) + geom_bar_fast(),
    function(d) ggplot(d, aes(lg, fill = f)) + geom_bar_fast(position = "dodge") + facet_wrap(~g),
    function(d) ggplot(d, aes(y = f)) + geom_bar_fast(),
    function(d) ggplot(d, aes(k, weight = wi)) + geom_bar_fast(),
    function(d) ggplot(d, aes(k, g)) + geom_count_fast(),
    function(d) ggplot(d, aes(round(x), g)) + geom_count_fast()
  )) {
    expect_source_same(with(s$src), with(s$df))
  }
  expect_source_same(ggplot(s$src, aes(g, weight = w)) + geom_bar_fast(),
                     ggplot(s$df, aes(g, weight = w)) + geom_bar_fast(), tol = 1e-12)
  expect_same_png(ggplot(s$src, aes(k, fill = g)) + geom_bar_fast(),
                  ggplot(s$df, aes(k, fill = g)) + geom_bar_fast())
})

test_that("geom_point_fast() count images read a DuckDB source in batches", {
  skip_if_no_duckdb()
  s <- duck_src(src_data())
  library(ggplot2)
  for (with in list(
    function(d) ggplot(d, aes(x, y)) + geom_point_fast(),
    function(d) ggplot(d, aes(x, y)) + geom_point_fast() + facet_wrap(~g),
    function(d) ggplot(d, aes(x, y)) + geom_point_fast() + facet_grid(f ~ k),
    function(d) ggplot(d, aes(x, y, colour = g)) + geom_point_fast(),
    function(d) ggplot(d, aes(x, y, colour = f)) + geom_point_fast() + facet_wrap(~k),
    function(d) ggplot(d, aes(x, y, colour = lg)) + geom_point_fast(),
    function(d) ggplot(d, aes(x, y)) + geom_point_fast(bins = c(30, 20))
  )) {
    expect_source_same(with(s$src), with(s$df))
    expect_same_png(with(s$src), with(s$df))
  }
})

test_that("geom_line_fast() and geom_step_fast() keep the same M4 rows from batches", {
  skip_if_no_duckdb()
  s <- duck_src(src_data(), batch_size = 701)
  library(ggplot2)
  for (xv in c("t", "tu", "tt")) {
    for (with in list(
      function(d) ggplot(d, aes(.data[[xv]], v)) + geom_line_fast(raster = FALSE, n_bins = 300),
      function(d) ggplot(d, aes(.data[[xv]], v, colour = g)) +
        geom_line_fast(raster = FALSE, n_bins = 200) + facet_wrap(~k, scales = "free_x"),
      function(d) ggplot(d, aes(.data[[xv]], v)) + geom_step_fast(raster = FALSE, n_bins = 100) +
        coord_cartesian(xlim = c(500, 4000)),
      function(d) ggplot(d, aes(v, .data[[xv]])) +
        geom_line_fast(raster = FALSE, n_bins = 150, orientation = "y")
    )) {
      expect_source_same(with(s$src), with(s$df))
    }
  }
  p <- ggplot(s$src, aes(t, v)) + geom_line_fast(raster = FALSE, n_bins = 300)
  invisible(ggplot_build(p))
  expect_identical(p@layers[[1]]$last_reduction$n_in, nrow(s$df))
  expect_same_png(ggplot(s$src, aes(t, v, colour = g)) + geom_line_fast(raster = FALSE),
                  ggplot(s$df, aes(t, v, colour = g)) + geom_line_fast(raster = FALSE))
})

test_that("layers without a batch-wise path read all rows, with one message", {
  skip_if_no_duckdb()
  s <- duck_src(src_data())
  library(ggplot2)
  compat_reset()
  expect_message(a <- suppressWarnings(layer_data(ggplot(s$src, aes(x)) + geom_density_fast())),
                 "reads all rows")
  expect_identical(a, suppressWarnings(layer_data(ggplot(s$df, aes(x)) + geom_density_fast())))
  compat_reset()
  expect_message(a <- layer_data(ggplot(s$src, aes(t, v)) + geom_line_fast()),
                 "raster = NA")
  expect_identical(a, layer_data(ggplot(s$df, aes(t, v)) + geom_line_fast()))
  compat_reset()
  # x - mean(x) depends on every row
  expect_message(a <- suppressWarnings(
    layer_data(ggplot(s$src, aes(y - mean(y))) + geom_histogram_fast())),
    "may depend on other rows")
  b <- suppressWarnings(suppressMessages(
    layer_data(ggplot(s$df, aes(y - mean(y))) + geom_histogram_fast())))
  expect_identical(a, b)
  compat_reset()
  expect_message(a <- layer_data(ggplot(s$src, aes(x, y, size = w)) + geom_point_fast()),
                 "draws every point")
  # per-layer data: a lazy table given directly
  compat_reset()
  p <- ggplot() + geom_histogram_fast(aes(x), data = s$tbl, bins = 20)
  expect_s3_class(p@layers[[1]]$data, "ggfast_source")
  expect_identical(suppressWarnings(layer_data(p)),
                   suppressWarnings(layer_data(ggplot() +
                     geom_histogram_fast(aes(x), data = s$df, bins = 20))))
})

test_that("ggplot2's own layers cannot read a source and say so", {
  skip_if_no_duckdb()
  s <- duck_src(src_data(100))
  library(ggplot2)
  expect_error(ggplot_build(ggplot(s$src, aes(x, y)) + geom_point()),
               "Only ggfast's fast layers")
  # a stock layer with its own data next to a fast layer reading the source
  p <- ggplot(s$src, aes(x, y)) + geom_point_fast() +
    geom_point(data = data.frame(x = 0, y = 0), colour = "red")
  expect_no_error(suppressWarnings(ggplot_build(p)))
})

test_that("source_rowwise() accepts only row-by-row expressions", {
  cols <- c("x", "y", "g")
  k <- 2
  v <- 1:10
  rw <- function(q) source_rowwise(q, cols)
  expect_true(rw(rlang::quo(x)))
  expect_true(rw(rlang::quo(log10(x) + 2 * y)))
  expect_true(rw(rlang::quo(.data$x / k)))
  expect_true(rw(rlang::quo(ifelse(is.na(g), "none", g))))
  expect_true(rw(rlang::quo(paste0(g, "-", x))))
  expect_false(rw(rlang::quo(x - mean(x))))
  expect_false(rw(rlang::quo(factor(g))))
  expect_false(rw(rlang::quo(x + v)))
  expect_false(rw(rlang::quo(paste(g, collapse = ""))))
  expect_false(rw(rlang::quo(cut(x, 3))))
})

test_that("Arrow tables, datasets, readers and files work as sources", {
  skip_if_not_installed("arrow")
  library(ggplot2)
  d <- src_data(5000)
  pq <- withr::local_tempfile(fileext = ".parquet")
  arrow::write_parquet(d, pq, chunk_size = 1500)
  srcs <- list(
    table = ggfast_source(arrow::arrow_table(d), batch_size = 1000),
    dataset = ggfast_source(arrow::open_dataset(pq), batch_size = 1000),
    reader = suppressMessages(ggfast_source(
      arrow::as_record_batch_reader(arrow::arrow_table(d)), batch_size = 1000)),
    path = ggfast_source(pq, engine = "arrow", batch_size = 1000))
  for (nm in names(srcs)) {
    s <- srcs[[nm]]
    expect_source_same(ggplot(s, aes(x, fill = g)) + geom_histogram_fast(bins = 30),
                       ggplot(d, aes(x, fill = g)) + geom_histogram_fast(bins = 30))
    expect_source_same(ggplot(s, aes(f)) + geom_bar_fast(), ggplot(d, aes(f)) + geom_bar_fast())
    expect_source_same(ggplot(s, aes(x, y, colour = f)) + geom_point_fast() + facet_wrap(~g),
                       ggplot(d, aes(x, y, colour = f)) + geom_point_fast() + facet_wrap(~g))
    expect_source_same(ggplot(s, aes(tu, v)) + geom_line_fast(raster = FALSE, n_bins = 100),
                       ggplot(d, aes(tu, v)) + geom_line_fast(raster = FALSE, n_bins = 100))
  }
  expect_message(ggfast_source(arrow::as_record_batch_reader(arrow::arrow_table(d))),
                 "read only once")
})

test_that("a Parquet path is read with DuckDB", {
  skip_if_no_duckdb()
  library(ggplot2)
  d <- src_data(3000)
  s <- duck_src(d)
  pq <- withr::local_tempfile(fileext = ".parquet")
  con <- dbplyr::remote_con(s$tbl)
  DBI::dbExecute(con, paste0("COPY t TO '", pq, "' (FORMAT parquet)"))
  src <- ggfast_source(pq, engine = "duckdb", batch_size = 500)
  expect_output(print(src), "duckdb")
  expect_source_same(ggplot(src, aes(x, y)) + geom_bin_2d_fast(bins = 25),
                     ggplot(s$df, aes(x, y)) + geom_bin_2d_fast(bins = 25))
  expect_source_same(ggplot(src, aes(x, y)) + geom_point_fast() + facet_wrap(~g),
                     ggplot(s$df, aes(x, y)) + geom_point_fast() + facet_wrap(~g))
})

test_that("the count image works under coord_flip(); non-linear coords read all rows", {
  skip_if_no_duckdb()
  s <- duck_src(src_data())
  library(ggplot2)
  expect_source_same(ggplot(s$src, aes(x, y)) + geom_point_fast() + coord_flip(),
                     ggplot(s$df, aes(x, y)) + geom_point_fast() + coord_flip())
  expect_same_png(ggplot(s$src, aes(x, y, colour = g)) + geom_point_fast() + coord_flip(),
                  ggplot(s$df, aes(x, y, colour = g)) + geom_point_fast() + coord_flip())
  compat_reset()
  expect_message(suppressWarnings(layer_data(ggplot(s$src, aes(x, y)) + geom_point_fast() +
                                               coord_radial())),
                 "non-linear coord")
})

test_that("boxplots, violins and summaries read all rows of a source, with a message", {
  skip_if_no_duckdb()
  s <- duck_src(src_data())
  library(ggplot2)
  for (with in list(
    function(d) ggplot(d, aes(g, y)) + geom_boxplot_fast(),
    function(d) ggplot(d, aes(g, y)) + geom_violin_fast(),
    function(d) ggplot(d, aes(g, y)) + stat_summary_fast()
  )) {
    compat_reset()
    expect_message(a <- suppressWarnings(layer_data(with(s$src))), "reads all rows")
    compat_reset()
    b <- suppressWarnings(suppressMessages(layer_data(with(s$df))))
    expect_identical(a, b)
  }
})
