library(ggplot2)

# hexbin is only needed for the comparison with ggplot2's stat_bin_hex().

test_that("same hexagons as geom_hex()", {
  skip_if_not_installed("hexbin")
  d <- bins_awkward()
  base <- ggplot(d, aes(x, y))
  for (a in list(list(), list(bins = 5), list(bins = 1), list(bins = c(4, 9)),
                 list(binwidth = 0.5), list(binwidth = c(0.5, 1)), list(binwidth = 2))) {
    expect_bins_same(base, do.call(geom_hex, a), do.call(geom_hex_fast, a))
  }
})

test_that("points on the hexagon lattice and near its edges", {
  skip_if_not_installed("hexbin")
  # a grid finer than the hexagons puts points exactly on and next to
  # hexagon centres, edges and corners
  g <- expand.grid(x = seq(-2, 2, by = 0.05), y = seq(-2, 2, by = 0.05))
  for (b in list(list(bins = 8), list(binwidth = 0.5), list(binwidth = c(0.4, 0.3)))) {
    expect_bins_same(ggplot(g, aes(x, y)), do.call(geom_hex, b), do.call(geom_hex_fast, b))
  }
  # and the same rows through hexbin directly
  set.seed(2)
  x <- c(g$x, runif(2e4, -2, 2)); y <- c(g$y, runif(2e4, -2, 2))
  lat <- ggfast:::bins_hex_lattice(x, y, c(0.37, 0.29))
  hb <- hexbin::hexbin(x, y, xbins = lat$xbins, shape = lat$shape, xbnds = lat$xbnds,
                       ybnds = lat$ybnds, IDs = TRUE)
  res <- ggfast:::hexbin_raw(x, y, double(), integer(), c(0L, length(x)), lat$xbins,
                             lat$shape, lat$xbnds, lat$ybnds, as.integer(lat$dimen[1]),
                             as.integer(lat$dimen[2]), TRUE)
  expect_identical(which(res$n > 0), hb@cell)
  expect_identical(as.integer(res$n[res$n > 0]), hb@count)
})

test_that("single values, integers and tiny data", {
  skip_if_not_installed("hexbin")
  one <- data.frame(x = rep(2, 20), y = rep(-1, 20))
  expect_bins_same(ggplot(one, aes(x, y)), geom_hex(binwidth = 1), geom_hex_fast(binwidth = 1))
  set.seed(3)
  di <- data.frame(x = sample(1:9, 300, TRUE), y = sample(-3:3, 300, TRUE))
  expect_bins_same(ggplot(di, aes(x, y)), geom_hex(bins = 4), geom_hex_fast(bins = 4))
  expect_bins_same(ggplot(data.frame(x = c(1, 2), y = c(1, 3)), aes(x, y)), geom_hex(bins = 3),
                   geom_hex_fast(bins = 3))
})

test_that("weights, transformed scales, facets and groups", {
  skip_if_not_installed("hexbin")
  d <- bins_awkward()
  expect_bins_same(ggplot(d, aes(x, y, weight = wi)), geom_hex(bins = 6), geom_hex_fast(bins = 6))
  # sums of doubles in a different order (and extended precision on x86 in R)
  expect_bins_same(ggplot(d, aes(x, y, weight = w)), geom_hex(bins = 6),
                   geom_hex_fast(bins = 6), tolerance = 1e-12)
  d$wn <- d$w; d$wn[c(4, 90)] <- NA
  expect_bins_same(ggplot(d, aes(x, y, weight = wn)), geom_hex(bins = 6),
                   geom_hex_fast(bins = 6), mode = "full", stock_groups = 1L)
  pos <- d[is.finite(d$x) & d$x > 0, , drop = FALSE]
  expect_bins_same(ggplot(pos, aes(x, y)) + scale_x_log10() + scale_y_reverse(),
                   geom_hex(bins = 5), geom_hex_fast(bins = 5))
  expect_bins_same(ggplot(d, aes(x, y)) + facet_wrap(~f), geom_hex(bins = 5),
                   geom_hex_fast(bins = 5))
  expect_bins_same(ggplot(d, aes(x, y)) + facet_grid(k ~ f, scales = "free"),
                   geom_hex(bins = 5), geom_hex_fast(bins = 5))
  expect_bins_same(ggplot(d, aes(x, y, group = g)), geom_hex(bins = 5), geom_hex_fast(bins = 5))
  expect_bins_same(ggplot(d, aes(x, y)) + xlim(-1, 1), geom_hex(bins = 5),
                   geom_hex_fast(bins = 5), mode = "full")
})

test_that("works without hexbin", {
  d <- bins_awkward()
  l <- geom_hex_fast(bins = 6)
  local_mocked_bindings(requireNamespace = function(...) FALSE, .package = "base")
  ld <- suppressWarnings(layer_data(ggplot(d, aes(x, y)) + l))
  expect_gt(nrow(ld), 5L)
  expect_identical(sum(ld$count), sum(is.finite(d$x) & is.finite(d$y)))
  expect_identical(ggfast:::bins_last_build(l)$stock, 0L)
})

test_that("large data: parallel counts equal ggplot2's", {
  skip_on_cran()
  skip_if_not_installed("hexbin")
  set.seed(9)
  n <- 2e6
  d <- data.frame(x = round(rnorm(n), 2), y = round(rnorm(n), 2))
  expect_bins_same(ggplot(d, aes(x, y)), geom_hex(bins = 60), geom_hex_fast(bins = 60))
})
