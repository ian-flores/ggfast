library(ggplot2)

expect_count_same <- function(base, ..., mode = "reduced", tolerance = NULL) {
  expect_bins_same(base, geom_count(...), geom_count_fast(...), mode = mode,
                   tolerance = tolerance, rust = mode == "reduced")
}

counts_awkward <- function() {
  d <- bins_awkward()
  set.seed(13)
  d$xr <- round(d$x)
  d$yr <- round(d$y)
  d$ch <- sample(c("b", "a", NA), nrow(d), TRUE)
  d$dt <- as.Date("2024-01-01") + sample(0:5, nrow(d), TRUE)
  d
}

test_that("same points as geom_count() for discrete, continuous and mixed positions", {
  d <- counts_awkward()
  expect_count_same(ggplot(d, aes(xr, yr)))
  expect_count_same(ggplot(d, aes(x, y)))
  expect_count_same(ggplot(d, aes(g, ch)))
  expect_count_same(ggplot(d, aes(g, yr)))
  expect_count_same(ggplot(d, aes(dt, k)))
  expect_count_same(ggplot(d, aes(xr, yr)), na.rm = TRUE)
})

test_that("groups, colours, facets and after_stat mappings", {
  d <- counts_awkward()
  expect_count_same(ggplot(d, aes(xr, yr, colour = g)))
  expect_count_same(ggplot(d, aes(g, f, size = after_stat(prop), group = g)))
  expect_count_same(ggplot(d, aes(g, f, size = after_stat(prop), group = 1)))
  expect_count_same(ggplot(d, aes(xr, yr, colour = k, shape = f)) + facet_wrap(~g))
  expect_count_same(ggplot(d, aes(xr, yr)) + facet_grid(f ~ k, scales = "free", margins = TRUE))
  expect_count_same(ggplot(d, aes(xr, yr)) + scale_x_log10())
  expect_count_same(ggplot(d, aes(xr, yr)) + coord_flip())
  expect_count_same(ggplot(d, aes(xr, yr)), colour = "grey30", alpha = 0.5)
})

test_that("weights: integer weights exact, double weights to 1e-12", {
  d <- counts_awkward()
  expect_count_same(ggplot(d, aes(xr, yr, weight = wi)))
  expect_count_same(ggplot(d, aes(xr, yr, weight = w, colour = g)), tolerance = 1e-12)
  d$wn <- d$wi; d$wn[4] <- NA
  expect_count_same(ggplot(d, aes(xr, yr, weight = wn)), mode = "full")
})

test_that("cases that are not reduced still match", {
  d <- counts_awkward()
  expect_count_same(ggplot(d, aes(xr, yr, colour = w)), mode = "full")
  expect_count_same(ggplot(d, aes(xr, yr)) + xlim(-2, 2), mode = "full")
  expect_message(l <- geom_count_fast(stat = "identity"), "counts only")
  expect_identical(l$stat, StatIdentity)
})

test_that("the reduction keeps one row per location", {
  set.seed(2)
  d <- data.frame(x = rpois(1e4, 3), y = rpois(1e4, 1))
  l <- geom_count_fast()
  ld <- layer_data(ggplot(d, aes(x, y)) + l)
  st <- ggfast:::bins_last_build(l)
  expect_identical(st$mode, "reduced")
  expect_identical(st$n_out, nrow(ld))
  expect_identical(ld, layer_data(ggplot(d, aes(x, y)) + geom_count()))
})

test_that("large data: counts over several row chunks equal ggplot2's", {
  skip_on_cran()
  set.seed(8)
  n <- 2.5e6
  d <- data.frame(x = rpois(n, 5), y = round(rnorm(n), 1), g = sample(c("a", "b"), n, TRUE))
  expect_count_same(ggplot(d, aes(x, y, colour = g)))
})
