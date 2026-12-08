library(ggplot2)

test_that("same tiles as geom_bin_2d() for the binning arguments", {
  d <- bins_awkward()
  base <- ggplot(d, aes(x, y))
  args <- list(
    list(),                                         # default bins = 30, with message
    list(bins = 5),
    list(bins = c(4, 9)),
    list(bins = 1),
    list(binwidth = 0.5),                           # values on edges in x and y
    list(binwidth = c(0.5, 1)),
    list(binwidth = 0.5, boundary = 0.25),
    list(binwidth = 1, center = 0),
    list(binwidth = 0.5, closed = "left"),
    list(binwidth = list(x = 0.5, y = 0.4), boundary = list(x = 0, y = 0.1)),
    list(bins = 6, drop = FALSE),
    list(breaks = list(x = c(-3, 0, 0.5, 4), y = c(-1, 0, 1))),   # data outside, drop
    list(breaks = list(x = c(-3, 0, 0.5, 4), y = c(-1, 0, 1)), drop = FALSE),
    list(breaks = c(-2, 0, 2), bins = 3))
  for (a in args) {
    expect_bins_same(base, do.call(geom_bin_2d, a), do.call(geom_bin_2d_fast, a))
  }
})

test_that("single values, integers, Dates and tiny data", {
  one <- data.frame(x = rep(2, 20), y = rep(-1, 20))
  expect_bins_same(ggplot(one, aes(x, y)), geom_bin_2d(bins = 4), geom_bin_2d_fast(bins = 4))
  set.seed(3)
  di <- data.frame(x = sample(1:9, 300, TRUE), y = sample(-3:3, 300, TRUE))
  expect_bins_same(ggplot(di, aes(x, y)), geom_bin_2d(binwidth = 1), geom_bin_2d_fast(binwidth = 1))
  dd <- data.frame(x = as.Date("2024-01-01") + sample(0:60, 300, TRUE), y = rnorm(300))
  expect_bins_same(ggplot(dd, aes(x, y)), geom_bin_2d(bins = 7), geom_bin_2d_fast(bins = 7))
  expect_bins_same(ggplot(data.frame(x = 1, y = 1), aes(x, y)), geom_bin_2d(bins = 3),
                   geom_bin_2d_fast(bins = 3))
})

test_that("weights: integer exact, double to 1e-12, missing ones via ggplot2's code", {
  d <- bins_awkward()
  expect_bins_same(ggplot(d, aes(x, y, weight = wi)), geom_bin_2d(bins = 6),
                   geom_bin_2d_fast(bins = 6))
  expect_bins_same(ggplot(d, aes(x, y, weight = wi)), geom_bin_2d(bins = 6, drop = FALSE),
                   geom_bin_2d_fast(bins = 6, drop = FALSE))
  # sums of doubles in a different order (and extended precision on x86 in R)
  expect_bins_same(ggplot(d, aes(x, y, weight = w)), geom_bin_2d(bins = 6),
                   geom_bin_2d_fast(bins = 6), tolerance = 1e-12)
  d$wn <- d$w; d$wn[c(4, 90)] <- NA
  expect_bins_same(ggplot(d, aes(x, y, weight = wn)), geom_bin_2d(bins = 6),
                   geom_bin_2d_fast(bins = 6), mode = "full", stock_groups = 1L)
})

test_that("transformed scales, facets and groups", {
  d <- bins_awkward()
  pos <- d[is.finite(d$x) & d$x > 0, , drop = FALSE]
  expect_bins_same(ggplot(pos, aes(x, y)) + scale_x_log10() + scale_y_reverse(),
                   geom_bin_2d(bins = 5), geom_bin_2d_fast(bins = 5))
  expect_bins_same(ggplot(d, aes(x, y)) + scale_x_sqrt(), geom_bin_2d(bins = 5),
                   geom_bin_2d_fast(bins = 5))
  expect_bins_same(ggplot(d, aes(x, y)) + facet_wrap(~f), geom_bin_2d(bins = 5),
                   geom_bin_2d_fast(bins = 5))
  expect_bins_same(ggplot(d, aes(x, y)) + facet_grid(k ~ f, scales = "free"),
                   geom_bin_2d(bins = 5), geom_bin_2d_fast(bins = 5))
  expect_bins_same(ggplot(d, aes(x, y, group = g)), geom_bin_2d(bins = 5),
                   geom_bin_2d_fast(bins = 5))
  expect_bins_same(ggplot(d, aes(x, y, colour = g)), geom_bin_2d(bins = 5),
                   geom_bin_2d_fast(bins = 5))
  expect_bins_same(ggplot(d, aes(x, y)) + ylim(-1, 1), geom_bin_2d(bins = 5),
                   geom_bin_2d_fast(bins = 5), mode = "full")
  expect_bins_same(ggplot(d, aes(x, y, fill = after_stat(density))), geom_bin_2d(bins = 5),
                   geom_bin_2d_fast(bins = 5))
})

test_that("large data: parallel counts equal ggplot2's", {
  skip_on_cran()
  set.seed(8)
  n <- 2e6
  d <- data.frame(x = round(rnorm(n), 2), y = round(rnorm(n), 2))
  expect_bins_same(ggplot(d, aes(x, y)), geom_bin_2d(binwidth = 0.1),
                   geom_bin_2d_fast(binwidth = 0.1))
})
