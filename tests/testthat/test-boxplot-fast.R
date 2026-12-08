library(ggplot2)

expect_box_same <- function(base, ..., mode = "reduced") {
  expect_summ_same(base, geom_boxplot(...), geom_boxplot_fast(...), mode = mode)
}

box_data <- function(n = 600) {
  set.seed(21)
  d <- data.frame(
    v = round(rnorm(n)^3, 2),
    x = round(runif(n, 0, 10), 1),
    g = sample(c("a", "b", "c"), n, TRUE),
    f = sample(c("p", "q"), n, TRUE),
    k = factor(sample(c("u", "v", NA), n, TRUE), levels = c("v", "u", "unused")),
    wi = sample(1:3, n, TRUE))
  d$v[c(3, 50, 77, 300)] <- c(NA, Inf, -Inf, NaN)
  d$x[c(10, 11)] <- NA
  d
}

test_that("same boxes as geom_boxplot() for discrete positions", {
  d <- box_data()
  expect_box_same(ggplot(d, aes(g, v)))
  expect_box_same(ggplot(d, aes(g, v)), na.rm = TRUE)
  expect_box_same(ggplot(d, aes(k, v)))
  expect_box_same(ggplot(d, aes(k, v)) + scale_x_discrete(drop = FALSE))
  expect_box_same(ggplot(d, aes(g, v, fill = f)))
  expect_box_same(ggplot(d, aes(g, v, fill = f)), position = "dodge")
  expect_box_same(ggplot(d, aes(g, v)), varwidth = TRUE, notch = TRUE, coef = 3)
  expect_box_same(ggplot(d, aes(g, v)), outliers = FALSE, width = 0.4)
  expect_box_same(ggplot(d, aes(g, v)), staplewidth = 0.5, outlier.colour = "red")
})

test_that("orientation, a single box and coord_flip()", {
  d <- box_data()
  expect_box_same(ggplot(d, aes(v, g)))
  expect_box_same(ggplot(d, aes(v, g, fill = f)))
  expect_box_same(ggplot(d, aes(y = v)))
  expect_box_same(ggplot(d, aes(x = v)))
  expect_box_same(ggplot(d, aes("all", v)))
  expect_box_same(ggplot(d, aes(g, v)) + coord_flip())
  expect_box_same(ggplot(d, aes(x, v)), orientation = "x")
})

test_that("continuous x: groups, widths and ggplot2's warnings", {
  d <- box_data()
  expect_box_same(ggplot(d, aes(x, v, group = cut_width(x, 2))))
  expect_box_same(ggplot(d, aes(x, v, group = cut_width(x, 2))), varwidth = TRUE)
  expect_box_same(ggplot(d, aes(round(x), v, group = round(x))))
  # one group: "did you forget aes(group = ...)?"
  expect_box_same(ggplot(d, aes(round(x), v)))
  # both continuous without groups: "Orientation is not uniquely specified"
  expect_box_same(ggplot(d, aes(x, v)))
  expect_box_same(ggplot(d, aes(v, x, group = cut_width(x, 2))))
})

test_that("facets, transformed scales and integer values", {
  d <- box_data()
  expect_box_same(ggplot(d, aes(g, v)) + facet_wrap(~f))
  expect_box_same(ggplot(d, aes(g, v, fill = k)) + facet_grid(f ~ ., scales = "free"))
  d$pos <- abs(d$v) + 0.01
  expect_box_same(ggplot(d, aes(g, pos)) + scale_y_log10())
  expect_box_same(ggplot(d, aes(g, v)) + scale_y_sqrt())
  expect_box_same(ggplot(d, aes(g, wi)))
  expect_box_same(ggplot(d, aes(g, v, group = f)))
})

test_that("the outliers come back in data order, all of them", {
  set.seed(3)
  d <- data.frame(g = sample(c("a", "b"), 5000, TRUE), v = rt(5000, df = 1.5))
  r <- expect_box_same(ggplot(d, aes(g, v)))
  out <- r$fast$data$outliers
  expect_identical(out[[1]], with(d[d$g == "a", ], {
    q <- quantile(v, c(0.25, 0.75))
    v[v < q[1] - 1.5 * diff(q) | v > q[2] + 1.5 * diff(q)]
  }))
  expect_gt(length(out[[1]]), 100)
})

test_that("cases left to ggplot2's own code", {
  d <- box_data()
  ggfast:::compat_reset()
  # (without quantreg installed, ggplot2's own computation fails with a warning)
  expect_message(suppressWarnings(
    layer_data(ggplot(d, aes(g, v, weight = wi)) + geom_boxplot_fast())),
    "weights are not computed")
  expect_box_same(ggplot(d, aes(g, v, weight = wi)), mode = "full")
  expect_message(suppressWarnings(
    layer_data(ggplot(d, aes(g, v)) + geom_boxplot_fast(quantile.type = 6))),
    "quantile.type")
  expect_box_same(ggplot(d, aes(g, v)), quantile.type = 6, mode = "full")
  expect_box_same(ggplot(d, aes(g, v)) + ylim(-2, 2), mode = "full")
  expect_box_same(ggplot(d, aes(g, v, colour = x)), mode = "full")
  expect_message(l <- geom_boxplot_fast(stat = "identity"), "computes only")
  expect_identical(l$stat, StatIdentity)
})

test_that("the reduction keeps a few rows per group", {
  set.seed(2)
  d <- data.frame(g = sample(letters[1:5], 1e4, TRUE), v = rnorm(1e4))
  l <- geom_boxplot_fast()
  ld <- layer_data(ggplot(d, aes(g, v)) + l)
  st <- ggfast:::bins_last_build(l)
  expect_identical(st$mode, "reduced")
  expect_lte(st$n_out, 15L)
  expect_identical(ld, layer_data(ggplot(d, aes(g, v)) + geom_boxplot()))
})

test_that("large data: same boxes as geom_boxplot()", {
  skip_on_cran()
  set.seed(8)
  n <- 2e6
  d <- data.frame(g = sample(letters[1:20], n, TRUE), f = sample(c("p", "q"), n, TRUE),
                  v = rlnorm(n))
  expect_box_same(ggplot(d, aes(g, v, fill = f)))
})
