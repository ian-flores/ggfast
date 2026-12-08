library(ggplot2)

# geom_freqpoly_fast() against geom_freqpoly() (stat_bin() with pad = TRUE,
# drawn with geom_path()), over the cases of test-histogram-fast.R.

fp_same <- function(base, args, ...) {
  expect_bins_same(base, do.call(geom_freqpoly, args), do.call(geom_freqpoly_fast, args), ...)
}

test_that("same lines as geom_freqpoly() for the binning arguments", {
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
    list(binwidth = 0.3, boundary = -0.1, pad = FALSE),
    list(bins = 12, drop = "all"),
    list(bins = 40, drop = "extremes"),
    list(breaks = c(-3, -1, 0, 0.5, 2, 8)),
    list(breaks = c(-1, 0, 1)),                       # data outside the breaks
    list(breaks = c(2, -3, 0, 8), closed = "left"))   # unsorted breaks
  for (a in args) fp_same(base, a)
  # geom_freqpoly() pads by default: the first and last rows are zero bins
  ld <- suppressWarnings(layer_data(base + geom_freqpoly_fast(bins = 7)))
  expect_identical(nrow(ld), 9L)
  expect_identical(ld$count[c(1, 9)], c(0, 0))
})

test_that("a single distinct value, negative values, tiny and missing-only data", {
  one <- data.frame(x = rep(-2.5, 50))
  fp_same(ggplot(one, aes(x)), list(bins = 5))
  fp_same(ggplot(one, aes(x)), list(binwidth = 1))
  neg <- data.frame(x = -c(1e-9, 1, 2, 2, 3, 1e6))
  fp_same(ggplot(neg, aes(x)), list(bins = 4))
  fp_same(ggplot(data.frame(x = 1), aes(x)), list(bins = 3))
  na <- data.frame(x = c(NA, NaN, NA))
  expect_identical(bins_build(ggplot(na, aes(x)) + geom_freqpoly_fast(bins = 3)),
                   bins_build(ggplot(na, aes(x)) + geom_freqpoly(bins = 3)))
})

test_that("integer, Date and date-time x", {
  set.seed(5)
  di <- data.frame(x = sample(-5:20, 500, TRUE))
  fp_same(ggplot(di, aes(x)), list(binwidth = 1))
  dd <- data.frame(x = as.Date("2024-01-01") + sample(0:400, 500, TRUE))
  fp_same(ggplot(dd, aes(x)), list(bins = 13))
  fp_same(ggplot(dd, aes(x)), list(binwidth = 30))
  dt <- data.frame(x = as.POSIXct("2024-03-30 12:00:00", tz = "UTC") + sample(0:86400, 500, TRUE) * 3)
  fp_same(ggplot(dt, aes(x)), list(bins = 24))
  fp_same(ggplot(dt, aes(x)) + scale_x_datetime(), list(binwidth = 3600))
})

test_that("weights: integer weights exact, double weights to 1e-12", {
  d <- bins_awkward()
  fp_same(ggplot(d, aes(x, weight = wi)), list(bins = 9))
  # sums of doubles: the order of additions differs from ggplot2's (and R
  # adds in extended precision on x86), so only near-equality is expected
  fp_same(ggplot(d, aes(x, weight = w)), list(bins = 9), tolerance = 1e-12)
  fp_same(ggplot(d, aes(x, weight = w, colour = g)), list(bins = 9), tolerance = 1e-12)
  d$wn <- d$wi; d$wn[c(3, 50, 70)] <- NA
  fp_same(ggplot(d, aes(x, weight = wn)), list(bins = 9), mode = "full")
  d$winf <- d$wi; d$winf[5] <- Inf
  ggfast:::compat_reset()
  fp_same(ggplot(d, aes(x, weight = winf)), list(bins = 9), mode = "full", stock_groups = 1L)
  # the fallback message names this layer
  expect_identical(ggfast:::.ggfast_state[["informed_bins_stock_geom_freqpoly_fast_weights"]], TRUE)
  ggfast:::compat_reset()
})

test_that("transformed scales", {
  d <- bins_awkward()
  pos <- d[is.finite(d$x) & d$x > 0, , drop = FALSE]
  fp_same(ggplot(pos, aes(x)) + scale_x_log10(), list(bins = 10))
  fp_same(ggplot(pos, aes(x)) + scale_x_sqrt(), list(binwidth = 0.25))
  fp_same(ggplot(d, aes(x)) + scale_x_reverse(), list(bins = 10))
  fp_same(ggplot(d, aes(x)) + scale_x_log10(), list(bins = 10))
  fp_same(ggplot(pos, aes(x)) + scale_x_log10(), list(breaks = c(0.1, 1, 3, 10)))
})

test_that("groups and colour by a discrete variable, linetype, legends", {
  d <- bins_awkward()
  fp_same(ggplot(d, aes(x, colour = g)), list(bins = 8))
  fp_same(ggplot(d, aes(x, colour = k, linetype = g)), list(bins = 8))
  fp_same(ggplot(d, aes(x, group = f, colour = g)), list(bins = 8))
  fp_same(ggplot(d, aes(x, colour = g)), list(bins = 8, linewidth = 2, colour = "grey40"))
  fp_same(ggplot(d, aes(x, colour = g)), list(bins = 8, position = "stack"))
  p <- ggplot(d, aes(x, colour = g)) + geom_freqpoly(bins = 8)
  q <- ggplot(d, aes(x, colour = g)) + geom_freqpoly_fast(bins = 8)
  bp <- suppressWarnings(ggplot_build(p)); bq <- suppressWarnings(ggplot_build(q))
  expect_identical(bq$plot@labels, bp$plot@labels)
  expect_identical(get_guide_data(bq, "colour"), get_guide_data(bp, "colour"))
})

test_that("facets with fixed and free scales", {
  d <- bins_awkward()
  base <- ggplot(d, aes(x, colour = g))
  fp_same(base + facet_wrap(~f), list(bins = 6))
  fp_same(base + facet_wrap(~f, scales = "free_x"), list(bins = 6))
  fp_same(base + facet_grid(k ~ f, scales = "free"), list(binwidth = 0.7))
  fp_same(base + facet_grid(k ~ f, margins = TRUE), list(bins = 6))
})

test_that("orientation y, after_stat() and coords", {
  d <- bins_awkward()
  fp_same(ggplot(d, aes(y = x)), list(bins = 9))
  fp_same(ggplot(d, aes(x, y = after_stat(density))), list(bins = 9))
  fp_same(ggplot(d, aes(x)) + coord_flip(), list(bins = 9))
  fp_same(ggplot(d, aes(x)) + coord_polar(), list(bins = 9))
})

test_that("cases that are not reduced still match", {
  d <- bins_awkward()
  fp_same(ggplot(d, aes(x)) + xlim(-1, 2), list(bins = 9), mode = "full")
  fp_same(ggplot(d, aes(x)), list(binwidth = function(x) diff(range(x)) / 7), mode = "full")
  fp_same(ggplot(d, aes(x, colour = w)), list(bins = 9), mode = "full")
})

test_that("ggplot2's errors stay ggplot2's", {
  d <- bins_awkward()
  for (a in list(list(bins = 2.5), list(binwidth = -1), list(binwidth = 1e-9))) {
    fp_same(ggplot(d, aes(x)), a, rust = FALSE)
  }
})

test_that("stat_bin() drawn as line, step, area and point: the same fast stat, the same data", {
  # what ggfast_enable(bins = TRUE) does with these layers (test-enable.R)
  d <- bins_awkward()
  fast_of <- function(l) ggfast:::bins_fast_layer(l, "hist", NULL, "ggfast_enable")
  for (g in c("line", "step", "area", "point", "path")) {
    cases <- list(
      list(ggplot(d, aes(x)), list(bins = 9)),
      list(ggplot(d, aes(x, colour = g)), list(binwidth = 0.5, boundary = 0, pad = TRUE)),
      list(ggplot(d, aes(x, weight = wi, colour = g)) + facet_wrap(~f, scales = "free"),
           list(bins = 6)),
      list(ggplot(d, aes(y = x)), list(bins = 7, closed = "left")),
      list(ggplot(d[is.finite(d$x) & d$x > 0, ], aes(x)) + scale_x_log10(), list(bins = 10)))
    for (cs in cases) {
      a <- c(list(geom = g), cs[[2]])
      expect_bins_same(cs[[1]], do.call(stat_bin, a), fast_of(do.call(stat_bin, a)))
    }
    expect_bins_same(ggplot(d, aes(x, weight = w)), stat_bin(geom = g, bins = 9),
                     fast_of(stat_bin(geom = g, bins = 9)), tolerance = 1e-12)
  }
  # geom_line(stat = "bin") and geom_area(stat = "bin") make the same layers
  expect_bins_same(ggplot(d, aes(x, colour = g)), geom_area(stat = "bin", bins = 9),
                   fast_of(geom_area(stat = "bin", bins = 9)))
  expect_bins_same(ggplot(d, aes(x)), geom_line(stat = "bin", bins = 9),
                   fast_of(geom_line(stat = "bin", bins = 9)))
})

test_that("other stats give geom_freqpoly()'s layer, with one message", {
  ggfast:::compat_reset()
  expect_message(l <- geom_freqpoly_fast(stat = "count"), "bins only with")
  expect_identical(l$stat, StatCount)
  expect_identical(class(l), class(geom_freqpoly(stat = "count")))
  expect_no_message(geom_freqpoly_fast(stat = "count"))
  ggfast:::compat_reset()
})

test_that("draws the same pixels as geom_freqpoly()", {
  skip_if_not_installed("ragg")
  d <- bins_awkward()
  png_of <- function(p) {
    f <- tempfile(fileext = ".png"); on.exit(unlink(f))
    ragg::agg_png(f, 400, 300); suppressWarnings(print(p)); grDevices::dev.off()
    readBin(f, "raw", file.size(f))
  }
  expect_identical(png_of(ggplot(d, aes(x, colour = g)) + geom_freqpoly_fast(bins = 15)),
                   png_of(ggplot(d, aes(x, colour = g)) + geom_freqpoly(bins = 15)))
})

test_that("large data: parallel counts equal ggplot2's", {
  skip_on_cran()
  set.seed(7)
  n <- 2e6
  d <- data.frame(x = round(rnorm(n), 2), g = sample(c("a", "b", "c"), n, TRUE))
  fp_same(ggplot(d, aes(x, colour = g)), list(binwidth = 0.05))
})
