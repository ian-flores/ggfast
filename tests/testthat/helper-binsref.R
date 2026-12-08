# Comparison helpers for the binned layers: the fast layer's layer_data()
# and conditions (warnings, messages) against the stock layer's.

# Builds p and returns its first layer's data and the condition messages.
bins_build <- function(p) {
  msgs <- character()
  ld <- withCallingHandlers(
    ggplot2::layer_data(p),
    warning = function(w) {
      msgs <<- c(msgs, paste("warning:", conditionMessage(w)))
      invokeRestart("muffleWarning")
    },
    message = function(m) {
      msgs <<- c(msgs, paste("message:", conditionMessage(m)))
      invokeRestart("muffleMessage")
    })
  list(data = ld, msgs = msgs)
}

# Checks that `base + fast` gives the same layer data and conditions as
# `base + stock`, and which path the fast layer took: `mode` ("reduced" or
# "full") and `stock` groups binned by ggplot2's code (0 = all in Rust).
# `rust = FALSE`: no group is expected to be binned at all (ggplot2 errors).
# The fast layer's own messages (a group binned by ggplot2's code) are left
# out of the comparison.
# `tolerance`: NULL for bit-identity; a number for sums of double weights,
# whose order of addition differs from ggplot2's (R adds in extended
# precision on x86), so only near-equality is expected there.
expect_bins_same <- function(base, stock, fast, mode = "reduced", stock_groups = 0L,
                             tolerance = NULL, rust = TRUE) {
  a <- bins_build(base + stock)
  b <- bins_build(base + fast)
  b$msgs <- grep("binned a group with ggplot2's own code", b$msgs, value = TRUE,
                 invert = TRUE)
  if (is.null(tolerance)) {
    expect_identical(b$data, a$data)
  } else {
    expect_equal(b$data, a$data, tolerance = tolerance)
  }
  expect_identical(b$msgs, a$msgs)
  st <- ggfast:::bins_last_build(fast)
  expect_identical(st$mode, mode)
  expect_identical(st$stock, as.integer(stock_groups))
  if (rust && stock_groups == 0L) expect_gt(st$rust, 0L)
  if (!rust) expect_identical(st$rust, 0L)
  invisible(list(stock = a, fast = b, path = st))
}

# Awkward one-dimensional data: values on bin edges, negatives, repeats,
# missing and infinite values.
bins_awkward <- function(n = 400) {
  set.seed(11)
  x <- c(round(rnorm(n, sd = 2), 1), seq(-3, 3, by = 0.5), 0.1 * (0:30), -2, -2, 7,
         NA, NaN, Inf, -Inf)
  data.frame(
    x = x,
    y = c(round(rnorm(length(x) - 4), 1), 1, NA, 2, -Inf),
    w = round(runif(length(x), 0, 3), 3),
    wi = sample(0:4, length(x), TRUE),
    g = sample(c("a", "b", "c"), length(x), TRUE),
    f = sample(c("p", "q"), length(x), TRUE),
    k = factor(sample(c("u", "v"), length(x), TRUE), levels = c("v", "u", "unused")))
}
