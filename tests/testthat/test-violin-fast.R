library(ggplot2)

# The density is stats::density()'s with the binning done in Rust by the
# same operations (identical on the builds tested); compared to 1e-10 in
# case a build compiles the binning's multiply-add differently from R's.
dens_tol <- 1e-10

expect_violin_same <- function(base, ..., mode = "reduced") {
  expect_summ_same(base, geom_violin(...), geom_violin_fast(...), mode = mode,
                   tolerance = dens_tol)
}

violin_data <- function(n = 600) {
  set.seed(41)
  d <- data.frame(
    v = rnorm(n)^3,
    x = round(runif(n, 0, 10), 1),
    g = sample(c("a", "b", "c"), n, TRUE),
    f = sample(c("p", "q"), n, TRUE),
    wi = sample(1:3, n, TRUE))
  d$v[c(3, 50, 77, 300)] <- c(NA, Inf, -Inf, NaN)
  d$x[10] <- NA
  d
}

test_that("density_fast() equals stats::density()", {
  set.seed(5)
  x <- c(rnorm(3000), rexp(500, 0.2))
  w <- runif(length(x))
  w <- w / sum(w)
  for (k in c("gaussian", "epanechnikov", "rectangular", "triangular", "biweight", "cosine",
              "optcosine")) {
    a <- stats::density(x, kernel = k, n = 512, from = -3, to = 20)
    b <- ggfast:::density_fast(x, kernel = k, n = 512, from = -3, to = 20)
    expect_equal(b$y, a$y, tolerance = dens_tol)
    expect_identical(b$x, a$x)
  }
  a <- stats::density(x, weights = w, bw = 0.3, adjust = 2, n = 1000, from = 0, to = 5)
  b <- ggfast:::density_fast(x, w = w, bw = 0.3, adjust = 2, n = 1000, from = 0, to = 5)
  expect_equal(b[c("x", "y", "bw", "n")], unclass(a)[c("x", "y", "bw", "n")],
               tolerance = dens_tol)
  a <- stats::density(c(x, Inf), bw = "nrd", cut = 1)
  b <- ggfast:::density_fast(c(x, Inf), bw = "nrd", cut = 1)
  expect_equal(b$y, a$y, tolerance = dens_tol)
  expect_error(ggfast:::density_fast(c(1, NA)), "missing values")
})

test_that("same violins as geom_violin()", {
  d <- violin_data()
  expect_violin_same(ggplot(d, aes(g, v)))
  expect_violin_same(ggplot(d, aes(g, v)), na.rm = TRUE)
  expect_violin_same(ggplot(d, aes(g, v, fill = f)))
  expect_violin_same(ggplot(d, aes(g, v, fill = f)) + facet_wrap(~f, scales = "free"),
                     scale = "count", quantiles = c(0.1, 0.9))
  expect_violin_same(ggplot(d, aes(g, v)), scale = "width", trim = FALSE, adjust = 0.5)
  expect_violin_same(ggplot(d, aes(g, v)), bw = 0.2, kernel = "epanechnikov")
  expect_violin_same(ggplot(d, aes(g, v)), bw = "nrd", quantile.linetype = 1)
  expect_violin_same(ggplot(d, aes(g, v)), bounds = c(-3, 3))
  expect_violin_same(ggplot(d, aes(v, g)))
  expect_violin_same(ggplot(d, aes(x, v, group = cut_width(x, 2))))
  d$pos <- abs(d$v) + 0.01
  expect_violin_same(ggplot(d, aes(g, pos)) + scale_y_log10())
})

test_that("small groups: dropped with ggplot2's warning, or kept with drop = FALSE", {
  d <- data.frame(g = c("a", "a", "a", "b", "c", "c"), v = c(1, 2, 4, 3, 5, 5))
  expect_violin_same(ggplot(d, aes(g, v)))
  expect_violin_same(ggplot(d, aes(g, v)), drop = FALSE)
})

test_that("cases left to ggplot2's own code", {
  d <- violin_data()
  ggfast:::compat_reset()
  expect_message(suppressWarnings(
    layer_data(ggplot(d, aes(g, v, weight = wi)) + geom_violin_fast())),
    "weights are not computed")
  expect_violin_same(ggplot(d, aes(g, v, weight = wi)), mode = "full")
  expect_violin_same(ggplot(d, aes(g, v)) + ylim(-2, 2), mode = "full")
  expect_message(l <- suppressWarnings(geom_violin_fast(stat = "identity")), "computes only")
  expect_identical(l$stat, StatIdentity)
})

test_that("large data: same violins as geom_violin()", {
  skip_on_cran()
  set.seed(8)
  n <- 2e6
  d <- data.frame(g = sample(letters[1:5], n, TRUE), v = rnorm(n))
  expect_violin_same(ggplot(d, aes(g, v)), quantiles = c(0.25, 0.5, 0.75))
})
