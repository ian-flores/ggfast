library(ggplot2)
skip_if_not_installed("MASS")

dens2d_data <- function(n = 3000) {
  set.seed(31)
  x <- rnorm(n)
  data.frame(x = c(x, NA, Inf, 1), y = c(x^2 / 2 + rnorm(n), 1, 2, NA),
             g = sample(c("a", "b"), n + 3, TRUE), f = sample(c("p", "q"), n + 3, TRUE))
}

test_that("same density grid as stat_density_2d(contour = FALSE)", {
  d <- dens2d_data()
  base <- ggplot(d, aes(x, y))
  args <- list(list(), list(n = 30), list(n = c(20, 45)), list(adjust = 0.5),
               list(adjust = c(2, 0.7)), list(h = c(0.5, 1.2)))
  for (a in args) {
    a$contour <- FALSE
    expect_dens_same(base, do.call(stat_density_2d, c(a, geom = "raster")),
                     ggfast:::dens_fast_layer(do.call(stat_density_2d, c(a, geom = "raster")),
                                              "density2d", NULL, "test"))
  }
  expect_dens_same(ggplot(d, aes(x, y, colour = g)) + facet_wrap(~f),
                   geom_density_2d(contour = FALSE, n = 25),
                   geom_density_2d_fast(contour = FALSE, n = 25))
})

test_that("same contour lines and bands as geom_density_2d() and _filled()", {
  d <- dens2d_data()
  base <- ggplot(d, aes(x, y))
  for (a in list(list(), list(bins = 4), list(binwidth = 0.02), list(breaks = c(0.01, 0.05, 0.1)),
                 list(contour_var = "ndensity"), list(contour_var = "count", bins = 6),
                 list(breaks = function(range, binwidth) seq(range[1], range[2], length.out = 5)))) {
    expect_dens_same(base, do.call(geom_density_2d, a), do.call(geom_density_2d_fast, a))
    expect_dens_same(base, do.call(geom_density_2d_filled, a),
                     do.call(geom_density_2d_filled_fast, a))
  }
  expect_dens_same(ggplot(d, aes(x, y, colour = g)) + facet_wrap(~f, scales = "free"),
                   geom_density_2d(n = 40), geom_density_2d_fast(n = 40))
  expect_dens_same(ggplot(d, aes(x, y)) + facet_grid(g ~ f), geom_density_2d_filled(bins = 5),
                   geom_density_2d_filled_fast(bins = 5))
  # transformed scales
  pos <- d[is.finite(d$y) & d$y > 0, ]
  expect_dens_same(ggplot(pos, aes(x, y)) + scale_y_log10(), geom_density_2d(),
                   geom_density_2d_fast())
})

test_that("cases handed to ggplot2's code, and the not-reduced path", {
  d <- dens2d_data()
  tiny <- data.frame(x = c(1, 2, 3, 4), y = c(1, 3, 2, 4), g = c("a", "a", "a", "b"))
  expect_dens_same(ggplot(tiny, aes(x, y, group = g)), geom_density_2d(),
                   geom_density_2d_fast(), stock_groups = 1L)
  # a bandwidth ggplot2 rejects
  expect_dens_same(ggplot(d, aes(x, y)), geom_density_2d(h = c(-1, 1)),
                   geom_density_2d_fast(h = c(-1, 1)), stock_groups = 1L)
  # a continuous aesthetic: not reduced
  expect_dens_same(ggplot(d, aes(x, y, alpha = x)), geom_density_2d(), geom_density_2d_fast(),
                   mode = "full")
  expect_dens_same(ggplot(d, aes(x, y)) + xlim(-1, 1), geom_density_2d(),
                   geom_density_2d_fast(), mode = "full")
})

test_that("measured accuracy at 1e5 rows is far inside the stated tolerance", {
  set.seed(8)
  n <- 1e5
  d <- data.frame(x = rnorm(n), y = rnorm(n))
  d$y <- d$y + d$x^2
  a <- layer_data(ggplot(d, aes(x, y)) + stat_density_2d(contour = FALSE, geom = "raster"))
  b <- layer_data(ggplot(d, aes(x, y)) + ggfast:::dens_fast_layer(
    stat_density_2d(contour = FALSE, geom = "raster"), "density2d", NULL, "test"))
  expect_lt(dens_max_rel(a, b), 1e-11)
})

test_that("other stats are drawn by the stock layers, with a message", {
  ggfast:::compat_reset()
  expect_message(l <- geom_density_2d_fast(stat = "density_2d_filled"), "computes only")
  expect_identical(l$stat, StatDensity2dFilled)
  expect_message(l <- geom_density_2d_filled_fast(stat = "density_2d"), "computes only")
  expect_identical(l$stat, StatDensity2d)
  ggfast:::compat_reset()
})
