library(ggplot2)

test_that("same bars as geom_histogram() for the binning arguments", {
  d <- bins_awkward()
  base <- ggplot(d, aes(x))
  args <- list(
    list(),                                           # default bins = 30, with message
    list(bins = 7),
    list(bins = 1),
    list(bins = 2),
    list(binwidth = 0.5),                             # many values on edges
    list(binwidth = 0.5, boundary = 0),
    list(binwidth = 0.5, boundary = 0, closed = "left"),
    list(binwidth = 1, center = 0),
    list(binwidth = 0.1, center = 0.05),
    list(binwidth = 0.3, boundary = -0.1, pad = TRUE),
    list(bins = 12, drop = "all"),
    list(bins = 40, drop = "extremes"),
    list(bins = 12, drop = TRUE),
    list(breaks = c(-3, -1, 0, 0.5, 2, 8)),
    list(breaks = c(-1, 0, 1)),                       # data outside the breaks
    list(breaks = c(2, -3, 0, 8), closed = "left"))   # unsorted breaks
  for (a in args) {
    expect_bins_same(base, do.call(geom_histogram, a), do.call(geom_histogram_fast, a))
  }
})

test_that("a single distinct value, negative values and tiny data", {
  one <- data.frame(x = rep(-2.5, 50))
  expect_bins_same(ggplot(one, aes(x)), geom_histogram(bins = 5), geom_histogram_fast(bins = 5))
  expect_bins_same(ggplot(one, aes(x)), geom_histogram(binwidth = 1), geom_histogram_fast(binwidth = 1))
  neg <- data.frame(x = -c(1e-9, 1, 2, 2, 3, 1e6))
  expect_bins_same(ggplot(neg, aes(x)), geom_histogram(bins = 4), geom_histogram_fast(bins = 4))
  expect_bins_same(ggplot(data.frame(x = 1), aes(x)), geom_histogram(bins = 3),
                   geom_histogram_fast(bins = 3))
  # only missing values: the stat gets nothing, as in ggplot2
  na <- data.frame(x = c(NA, NaN, NA))
  a <- bins_build(ggplot(na, aes(x)) + geom_histogram(bins = 3))
  b <- bins_build(ggplot(na, aes(x)) + geom_histogram_fast(bins = 3))
  expect_identical(b, a)
})

test_that("integer, Date and date-time x", {
  set.seed(5)
  di <- data.frame(x = sample(-5:20, 500, TRUE))
  expect_bins_same(ggplot(di, aes(x)), geom_histogram(binwidth = 1), geom_histogram_fast(binwidth = 1))
  expect_bins_same(ggplot(di, aes(x)), geom_histogram(bins = 9), geom_histogram_fast(bins = 9))
  dd <- data.frame(x = as.Date("2024-01-01") + sample(0:400, 500, TRUE))
  expect_bins_same(ggplot(dd, aes(x)), geom_histogram(bins = 13), geom_histogram_fast(bins = 13))
  expect_bins_same(ggplot(dd, aes(x)), geom_histogram(binwidth = 30), geom_histogram_fast(binwidth = 30))
  dt <- data.frame(x = as.POSIXct("2024-03-30 12:00:00", tz = "UTC") + sample(0:86400, 500, TRUE) * 3)
  expect_bins_same(ggplot(dt, aes(x)), geom_histogram(bins = 24), geom_histogram_fast(bins = 24))
  expect_bins_same(ggplot(dt, aes(x)) + scale_x_datetime(), geom_histogram(binwidth = 3600),
                   geom_histogram_fast(binwidth = 3600))
})

test_that("weights: integer weights exact, double weights to 1e-12", {
  d <- bins_awkward()
  expect_bins_same(ggplot(d, aes(x, weight = wi)), geom_histogram(bins = 9),
                   geom_histogram_fast(bins = 9))
  # sums of doubles: ggplot2 adds in tapply() order (extended precision on
  # x86), Rust per thread chunk, so only near-equality is expected
  expect_bins_same(ggplot(d, aes(x, weight = w)), geom_histogram(bins = 9),
                   geom_histogram_fast(bins = 9), tolerance = 1e-12)
  expect_bins_same(ggplot(d, aes(x, weight = w, fill = g)), geom_histogram(bins = 9),
                   geom_histogram_fast(bins = 9), tolerance = 1e-12)
  # missing weights count as 0 in ggplot2: not reduced, still counted in Rust
  d$wn <- d$wi; d$wn[c(3, 50, 70)] <- NA
  expect_bins_same(ggplot(d, aes(x, weight = wn)), geom_histogram(bins = 9),
                   geom_histogram_fast(bins = 9), mode = "full")
  # infinite weights: ggplot2's code
  d$winf <- d$wi; d$winf[5] <- Inf
  r <- expect_bins_same(ggplot(d, aes(x, weight = winf)), geom_histogram(bins = 9),
                        geom_histogram_fast(bins = 9), mode = "full", stock_groups = 1L)
  expect_identical(ggfast:::.ggfast_state[["informed_bins_stock_geom_histogram_fast_weights"]], TRUE)
})

test_that("transformed scales", {
  d <- bins_awkward()
  pos <- d[is.finite(d$x) & d$x > 0, , drop = FALSE]
  expect_bins_same(ggplot(pos, aes(x)) + scale_x_log10(), geom_histogram(bins = 10),
                   geom_histogram_fast(bins = 10))
  expect_bins_same(ggplot(pos, aes(x)) + scale_x_sqrt(), geom_histogram(binwidth = 0.25),
                   geom_histogram_fast(binwidth = 0.25))
  expect_bins_same(ggplot(d, aes(x)) + scale_x_reverse(), geom_histogram(bins = 10),
                   geom_histogram_fast(bins = 10))
  # zeros and negatives under log10: same warnings, same removed rows
  expect_bins_same(ggplot(d, aes(x)) + scale_x_log10(), geom_histogram(bins = 10),
                   geom_histogram_fast(bins = 10))
  # breaks are given in data units and transformed, as in ggplot2
  expect_bins_same(ggplot(pos, aes(x)) + scale_x_log10(),
                   geom_histogram(breaks = c(0.1, 1, 3, 10)),
                   geom_histogram_fast(breaks = c(0.1, 1, 3, 10)))
})

test_that("groups and fill with stack, dodge, identity and fill positions", {
  d <- bins_awkward()
  for (pos in c("stack", "dodge", "identity", "fill")) {
    expect_bins_same(ggplot(d, aes(x, fill = g)), geom_histogram(bins = 8, position = pos),
                     geom_histogram_fast(bins = 8, position = pos))
  }
  expect_bins_same(ggplot(d, aes(x, fill = k, colour = g)), geom_histogram(bins = 8),
                   geom_histogram_fast(bins = 8))
  expect_bins_same(ggplot(d, aes(x, group = f, fill = g)), geom_histogram(bins = 8),
                   geom_histogram_fast(bins = 8))
  # a constant group (stored in the mapping as a number, not a quosure)
  expect_bins_same(ggplot(d, aes(x, fill = g, group = 1)), geom_histogram(bins = 8),
                   geom_histogram_fast(bins = 8))
  expect_bins_same(ggplot(d, aes(x, fill = g)), geom_histogram(bins = 8, fill = "grey40"),
                   geom_histogram_fast(bins = 8, fill = "grey40"))
  # legends and labels are the same objects
  p <- ggplot(d, aes(x, fill = g)) + geom_histogram(bins = 8)
  q <- ggplot(d, aes(x, fill = g)) + geom_histogram_fast(bins = 8)
  bp <- suppressWarnings(ggplot_build(p)); bq <- suppressWarnings(ggplot_build(q))
  expect_identical(bq$plot@labels, bp$plot@labels)
  expect_identical(get_guide_data(bq, "fill"), get_guide_data(bp, "fill"))
})

test_that("facets with fixed and free scales, grid and margins", {
  d <- bins_awkward()
  base <- ggplot(d, aes(x, fill = g))
  expect_bins_same(base + facet_wrap(~f), geom_histogram(bins = 6), geom_histogram_fast(bins = 6))
  expect_bins_same(base + facet_wrap(~f, scales = "free_x"), geom_histogram(bins = 6),
                   geom_histogram_fast(bins = 6))
  expect_bins_same(base + facet_grid(k ~ f, scales = "free"), geom_histogram(binwidth = 0.7),
                   geom_histogram_fast(binwidth = 0.7))
  expect_bins_same(base + facet_grid(k ~ f, margins = TRUE), geom_histogram(bins = 6),
                   geom_histogram_fast(bins = 6))
  # a facet variable the layer data does not have: the layer is repeated
  other <- data.frame(x = 1:3, f = c("p", "q", "q"))
  expect_bins_same(ggplot(other, aes(x)) + facet_wrap(~f) + geom_point(aes(y = x)),
                   geom_histogram(data = d[, c("x", "g")], bins = 6),
                   geom_histogram_fast(data = d[, c("x", "g")], bins = 6))
})

test_that("orientation y and coords", {
  d <- bins_awkward()
  expect_bins_same(ggplot(d, aes(y = x)), geom_histogram(bins = 9), geom_histogram_fast(bins = 9))
  expect_bins_same(ggplot(d, aes(x)), geom_histogram(bins = 9, orientation = "x"),
                   geom_histogram_fast(bins = 9, orientation = "x"))
  expect_bins_same(ggplot(d, aes(x)) + coord_flip(), geom_histogram(bins = 9),
                   geom_histogram_fast(bins = 9))
  expect_bins_same(ggplot(d, aes(x)) + coord_cartesian(xlim = c(-1, 1)), geom_histogram(bins = 9),
                   geom_histogram_fast(bins = 9))
  expect_bins_same(ggplot(d, aes(x)) + coord_polar(), geom_histogram(bins = 9),
                   geom_histogram_fast(bins = 9))
  expect_bins_same(ggplot(d, aes(x, y = after_stat(density))), geom_histogram(bins = 9),
                   geom_histogram_fast(bins = 9))
})

test_that("cases that are not reduced still match: limits, functions, stage, continuous aesthetics", {
  d <- bins_awkward()
  expect_bins_same(ggplot(d, aes(x)) + xlim(-1, 2), geom_histogram(bins = 9),
                   geom_histogram_fast(bins = 9), mode = "full")
  expect_bins_same(ggplot(d, aes(x)) + scale_x_continuous(na.value = 0), geom_histogram(bins = 9),
                   geom_histogram_fast(bins = 9), mode = "full")
  expect_bins_same(ggplot(d, aes(x)), geom_histogram(binwidth = function(x) diff(range(x)) / 7),
                   geom_histogram_fast(binwidth = function(x) diff(range(x)) / 7), mode = "full")
  expect_bins_same(ggplot(d, aes(x)), geom_histogram(bins = ~ 5 + 1),
                   geom_histogram_fast(bins = ~ 5 + 1), mode = "full")
  expect_bins_same(ggplot(d, aes(x)), geom_histogram(breaks = function(x) c(-5, 0, 10)),
                   geom_histogram_fast(breaks = function(x) c(-5, 0, 10)), mode = "full")
  expect_bins_same(ggplot(d, aes(stage(x, after_stat = x))), geom_histogram(bins = 9),
                   geom_histogram_fast(bins = 9), mode = "full")
  # a continuous fill: ggplot2 warns that it was dropped, and so does the layer
  expect_bins_same(ggplot(d, aes(x, fill = w)), geom_histogram(bins = 9),
                   geom_histogram_fast(bins = 9), mode = "full")
  expect_bins_same(ggplot(d, aes(x)) + scale_x_binned(), geom_histogram(bins = 9),
                   geom_histogram_fast(bins = 9), mode = "full")
})

test_that("ggplot2's errors stay ggplot2's", {
  d <- bins_awkward()
  for (a in list(list(bins = 2.5), list(breaks = c(0, 1, 1, 2)), list(binwidth = -1),
                 list(binwidth = 1, center = 0, boundary = 0), list(binwidth = 1e-9))) {
    expect_bins_same(ggplot(d, aes(x)), do.call(geom_histogram, a),
                     do.call(geom_histogram_fast, a), rust = FALSE)
  }
  expect_error(layer_data(ggplot(d, aes(x, y)) + geom_histogram_fast()), "must only have")
  expect_error(layer_data(ggplot(d, aes(g)) + geom_histogram_fast()), "continuous")
})

test_that("the reduction keeps few rows and frees its values after the build", {
  set.seed(1)
  d <- data.frame(x = rnorm(1e4), g = sample(c("a", "b"), 1e4, TRUE))
  l <- geom_histogram_fast(bins = 20)
  invisible(layer_data(ggplot(d, aes(x, fill = g)) + l))
  st <- ggfast:::bins_last_build(l)
  expect_identical(st$mode, "reduced")
  expect_lte(st$n_out, 2L * 3L)
  expect_identical(st$rust, 2L)
  expect_null(l$ggfast_bins$vals)
  expect_null(l$ggfast_bins$perm)
  # the plot builds again (and the same) from scratch
  expect_identical(layer_data(ggplot(d, aes(x, fill = g)) + l),
                   layer_data(ggplot(d, aes(x, fill = g)) + geom_histogram(bins = 20)))
})

test_that("draws the same pixels as geom_histogram()", {
  skip_if_not_installed("ragg")
  d <- bins_awkward()
  png_of <- function(p) {
    f <- tempfile(fileext = ".png"); on.exit(unlink(f))
    ragg::agg_png(f, 400, 300); suppressWarnings(print(p)); grDevices::dev.off()
    readBin(f, "raw", file.size(f))
  }
  expect_identical(png_of(ggplot(d, aes(x, fill = g)) + geom_histogram_fast(bins = 15)),
                   png_of(ggplot(d, aes(x, fill = g)) + geom_histogram(bins = 15)))
})

test_that("large data: parallel counts equal ggplot2's", {
  skip_on_cran()
  set.seed(7)
  n <- 2e6
  d <- data.frame(x = round(rnorm(n), 2), g = sample(c("a", "b", "c"), n, TRUE))
  expect_bins_same(ggplot(d, aes(x, fill = g)), geom_histogram(binwidth = 0.05),
                   geom_histogram_fast(binwidth = 0.05))
})
