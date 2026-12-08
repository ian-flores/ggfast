# Comparison helpers for the density layers: the fast layer's layer_data()
# and conditions against the stock layer's.

# Checks that `base + fast` gives the stock layer data within `tol` (per
# numeric column, relative to the column's largest absolute value; see
# ggfast:::dens_close()) and the same warnings and messages, and which path
# the fast layer took: `mode` ("reduced" or "full") and `stock` groups
# handed to ggplot2's code (0 = all computed by the fast stat).
# The tolerance: the fast stat adds the same terms as R in a different
# order (per thread chunk; R adds in row order, in extended precision on
# x86), so results agree to rounding. 1e-9 leaves a wide margin over the
# differences measured (about 1e-16 for densities, 1e-14 for kde2d grids).
expect_dens_same <- function(base, stock, fast, mode = "reduced", stock_groups = 0L,
                             tol = 1e-9) {
  a <- bins_build(base + stock)
  b <- bins_build(base + fast)
  expect_true(ggfast:::dens_close(a$data, b$data, tol),
              label = paste("layer data within", tol))
  expect_identical(names(b$data), names(a$data))
  expect_identical(b$msgs, a$msgs)
  st <- ggfast:::bins_last_build(fast)
  expect_identical(st$mode, mode)
  expect_identical(st$stock, as.integer(stock_groups))
  if (stock_groups == 0L) expect_gt(st$rust, 0L)
  invisible(list(stock = a, fast = b, path = st))
}

# Largest difference between two layer data frames, relative to each
# numeric column's largest absolute value.
dens_max_rel <- function(a, b) {
  r <- 0
  for (nm in names(a)) {
    if (!is.double(a[[nm]])) next
    s <- max(abs(a[[nm]]), na.rm = TRUE)
    if (s > 0) r <- max(r, max(abs(a[[nm]] - b[[nm]]), na.rm = TRUE) / s)
  }
  r
}

dens_awkward <- function(n = 3000) {
  set.seed(21)
  x <- c(rnorm(n), rexp(n / 2, 0.5), round(runif(n / 2, -2, 6), 1), NA, NaN, Inf, -Inf)
  data.frame(
    x = x,
    y = c(rnorm(length(x) - 4) + 0.3 * x[seq_len(length(x) - 4)], 1, NA, 2, -Inf),
    w = round(runif(length(x), 0, 3), 3),
    wi = sample(0:4, length(x), TRUE),
    g = sample(c("a", "b", "c"), length(x), TRUE),
    f = sample(c("p", "q"), length(x), TRUE))
}
