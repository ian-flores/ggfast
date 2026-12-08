# Comparison helper for the summary layers (geom_boxplot_fast(),
# stat_summary_fast()): layer_data() and conditions of `base + fast` against
# `base + stock`, and which path the fast layer took (`mode` "reduced": every
# group summarised in Rust; "full": ggplot2's own code on the full data).
# The fast layer's own messages about using ggplot2's code are left out.
# `tolerance`: NULL for identity; a number for means, sums and variances,
# which are sums of doubles added in another order (and in extended
# precision by R on x86); "dens" for the violins, compared as the density
# layers are (dens_close(): within 1e-9 of each column's largest value).
expect_summ_same <- function(base, stock, fast, mode = "reduced", tolerance = NULL) {
  a <- bins_build(base + stock)
  b <- bins_build(base + fast)
  b$msgs <- grep("with ggplot2's own code", b$msgs, value = TRUE, invert = TRUE)
  if (is.null(tolerance)) {
    expect_identical(b$data, a$data)
  } else if (identical(tolerance, "dens")) {
    expect_true(ggfast:::dens_close(b$data, a$data))
  } else {
    expect_equal(b$data, a$data, tolerance = tolerance)
  }
  expect_identical(b$msgs, a$msgs)
  st <- ggfast:::bins_last_build(fast)
  expect_identical(st$mode, mode)
  if (mode == "reduced") {
    expect_identical(st$stock, 0L)
    expect_gt(st$rust, 0L)
  } else {
    expect_identical(st$rust, 0L)
  }
  invisible(list(stock = a, fast = b, path = st))
}
