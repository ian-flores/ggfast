library(ggplot2)

# Means, sums and variances are sums of doubles: compared to 1e-12
# (relative, as expect_equal() measures it); everything else is identical.
sum_tol <- 1e-12

expect_sum_same <- function(base, ..., mode = "reduced", tolerance = NULL) {
  expect_summ_same(base, stat_summary(...), stat_summary_fast(...), mode = mode,
                   tolerance = tolerance)
}

sum_data <- function(n = 800) {
  set.seed(31)
  d <- data.frame(
    v = rnorm(n, 10, 3),
    x = round(runif(n, 0, 6)),
    g = sample(c("a", "b", "c"), n, TRUE),
    f = sample(c("p", "q"), n, TRUE),
    k = factor(sample(c("u", "v", NA), n, TRUE), levels = c("v", "u", "unused")),
    wi = sample(1:3, n, TRUE))
  d$v[c(3, 50, 77, 300)] <- c(NA, Inf, -Inf, NaN)
  d$x[10] <- NA
  d
}

test_that("selected values are identical: median, min, max, length, median_hilow", {
  d <- sum_data()
  expect_sum_same(ggplot(d, aes(g, v)), fun = median, fun.min = min, fun.max = max)
  expect_sum_same(ggplot(d, aes(g, v)), fun = "median", fun.min = "min", fun.max = "max")
  expect_sum_same(ggplot(d, aes(x, v, colour = f)), fun = "length", geom = "point")
  expect_sum_same(ggplot(d, aes(k, v)), fun.min = min, geom = "point")
  expect_sum_same(ggplot(d, aes(v, g)), fun = median, fun.max = max)
  expect_sum_same(ggplot(d, aes(g, v)) + facet_wrap(~f, scales = "free"), fun = median)
  # an even and an odd number of rows per group
  expect_sum_same(ggplot(data.frame(g = c(1, 1, 1, 1, 2, 2, 2), v = c(4, 1, 3, 2, 7, 5, 6)),
                         aes(g, v)), fun = median)
  skip_if_not_installed("Hmisc")
  expect_sum_same(ggplot(d, aes(g, v, colour = f)), fun.data = median_hilow)
  expect_sum_same(ggplot(d, aes(g, v)), fun.data = "median_hilow",
                  fun.args = list(conf.int = 0.5))
})

test_that("means, sums and variances to 1e-12: mean_se and fun = mean / sum", {
  d <- sum_data()
  expect_sum_same(ggplot(d, aes(g, v)), tolerance = sum_tol)
  expect_sum_same(ggplot(d, aes(g, v, colour = f)), fun.data = mean_se,
                  fun.args = list(mult = 2), tolerance = sum_tol)
  expect_sum_same(ggplot(d, aes(x, v)), fun = mean, geom = "line", tolerance = sum_tol)
  expect_sum_same(ggplot(d, aes(x, v)), fun = "sum", fun.min = "mean", tolerance = sum_tol)
  expect_sum_same(ggplot(d, aes(v, g)), fun = "mean", tolerance = sum_tol)
  expect_sum_same(ggplot(d, aes(g, v)) + facet_grid(f ~ k), fun.data = "mean_se",
                  tolerance = sum_tol)
  # a group of one row: no standard error
  expect_sum_same(ggplot(data.frame(g = c("a", "b", "b"), v = c(1, 2, 4)), aes(g, v)),
                  tolerance = sum_tol)
})

test_that("Hmisc summaries to 1e-12: mean_sdl, mean_cl_normal", {
  skip_if_not_installed("Hmisc")
  d <- sum_data()
  expect_sum_same(ggplot(d, aes(g, v)), fun.data = mean_sdl, tolerance = sum_tol)
  expect_sum_same(ggplot(d, aes(g, v)), fun.data = mean_sdl, fun.args = list(mult = 1),
                  tolerance = sum_tol)
  expect_sum_same(ggplot(d, aes(g, v, colour = f)), fun.data = mean_cl_normal,
                  tolerance = sum_tol)
  expect_sum_same(ggplot(d, aes(g, v)), fun.data = "mean_cl_normal",
                  fun.args = list(conf.int = 0.9), tolerance = sum_tol)
  expect_sum_same(ggplot(data.frame(g = c("a", "b", "b"), v = c(1, 2, 4)), aes(g, v)),
                  fun.data = mean_cl_normal, tolerance = sum_tol)
})

test_that("continuous x, groups, weights, transformed scales", {
  d <- sum_data()
  d$xc <- round(d$v / 2, 1)
  expect_sum_same(ggplot(d, aes(xc, x)), fun = median)
  expect_sum_same(ggplot(d, aes(g, v, group = f, colour = k)), fun = max)
  expect_sum_same(ggplot(d, aes(g, v, weight = wi)), fun = max)
  d$pos <- abs(d$v) + 1
  expect_sum_same(ggplot(d, aes(g, pos)) + scale_y_log10(), fun = median)
  expect_sum_same(ggplot(d, aes(x, pos)) + scale_x_sqrt(), fun = min)
  expect_sum_same(ggplot(d, aes(g, v)) + coord_flip(), fun = median)
  expect_sum_same(ggplot(d, aes(g, v)), fun = median, na.rm = TRUE)
  expect_sum_same(ggplot(d, aes(x, v)), fun = median, orientation = "y")
})

test_that("other summaries are left to stat_summary()", {
  d <- sum_data()
  ggfast:::compat_reset()
  expect_no_message(suppressWarnings(layer_data(ggplot(d, aes(g, v)) +
                                 stat_summary_fast(fun = function(z) mean(z)))))
  expect_sum_same(ggplot(d, aes(g, v)), fun = function(z) mean(z), mode = "full")
  expect_sum_same(ggplot(d, aes(g, v)), fun = ~ max(.x), mode = "full")
  expect_sum_same(ggplot(d, aes(g, v)), fun = mean, fun.args = list(trim = 0.1),
                  mode = "full")
  expect_sum_same(ggplot(d, aes(g, v)), fun = median, fun.args = list(na.rm = TRUE),
                  mode = "full")
  expect_sum_same(ggplot(d, aes(g, v)) + ylim(5, 15), fun = median, mode = "full")
  expect_sum_same(ggplot(d, aes(g, v, colour = v)), fun = median, mode = "full")
})

test_that("the reduction keeps one row per group and x", {
  set.seed(2)
  d <- data.frame(x = sample(1:20, 1e4, TRUE), g = sample(c("a", "b"), 1e4, TRUE),
                  v = rnorm(1e4))
  l <- stat_summary_fast(fun = median)
  ld <- layer_data(ggplot(d, aes(x, v, colour = g)) + l)
  st <- ggfast:::bins_last_build(l)
  expect_identical(st$mode, "reduced")
  expect_identical(st$n_out, 40L)
  expect_identical(ld, layer_data(ggplot(d, aes(x, v, colour = g)) + stat_summary(fun = median)))
})

test_that("large data: same summaries as stat_summary()", {
  skip_on_cran()
  set.seed(8)
  n <- 2e6
  d <- data.frame(g = sample(1:50, n, TRUE), v = rlnorm(n))
  expect_sum_same(ggplot(d, aes(g, v)), tolerance = sum_tol)
  expect_sum_same(ggplot(d, aes(g, v)), fun = median, fun.min = min, fun.max = max)
})
