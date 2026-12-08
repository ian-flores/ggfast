library(ggplot2)

st_walk <- function(n, seed = 11) {
  set.seed(seed)
  data.frame(x = seq_len(n) / n, y = cumsum(rnorm(n)),
             g = factor(sample(c("a", "b", "c"), n, TRUE)),
             f = sample(c("p", "q"), n, TRUE))
}

test_that("geom_step_fast keeps the M4 rows and draws them with geom_step", {
  d <- st_walk(5e4)[c("x", "y")]
  idx <- m4_ref(d$x, d$y, n_bins = 300)
  for (dir in c("hv", "vh", "mid")) {
    p <- ggplot(d, aes(x, y)) + geom_step_fast(raster = FALSE, direction = dir, n_bins = 300)
    expect_identical(layer_data(p),
                     layer_data(ggplot(d[idx, ], aes(x, y)) + geom_step(direction = dir)))
    expect_s3_class(p@layers[[1]]$geom, "GeomStep")
    expect_identical(p@layers[[1]]$last_reduction$n_out, length(idx))
  }
  ld <- layer_data(ggplot(d, aes(x, y)) + geom_step_fast(raster = FALSE, n_bins = 300))
  expect_identical(range(ld$x), range(d$x))
  expect_identical(range(ld$y), range(d$y))
})

# Vertices of a step through (x, y) sorted by x, as ggplot2's stairstep()
# builds them.
step_xy <- function(x, y, dir) {
  n <- length(x)
  if (dir == "hv") return(list(x = x[c(1, rep(2:n, each = 2))], y = y[rep(1:n, each = 2)[-2 * n]]))
  if (dir == "vh") return(list(x = x[rep(1:n, each = 2)[-2 * n]], y = y[c(1, rep(2:n, each = 2))]))
  mid <- x[-n] + diff(x) / 2
  list(x = c(x[1], mid[rep(1:(n - 1), each = 2)], x[n]), y = y[rep(1:n, each = 2)])
}
test_that("per bucket, the reduced step spans exactly what the full step spans", {
  set.seed(3)
  n <- 3e4
  d <- data.frame(x = sort(runif(n)), y = cumsum(rnorm(n)))
  for (nb in c(37, 200)) {
    idx <- m4_indices(d$x, d$y, nb)
    for (dir in c("hv", "vh", "mid")) {
      full <- seg_extents(step_xy(d$x, d$y, dir), min(d$x), max(d$x), nb)
      red <- seg_extents(step_xy(d$x[idx], d$y[idx], dir), min(d$x), max(d$x), nb)
      expect_identical(red, full, label = paste(dir, nb))
    }
  }
})

test_that("groups, facets and free scales follow geom_line_fast", {
  d <- st_walk(5e4)
  p <- ggplot(d, aes(x, y, colour = g)) + geom_step_fast(raster = FALSE, n_bins = 200) + facet_wrap(~f)
  idx <- m4_ref(d$x, d$y, as.integer(interaction(d$g, d$f)), n_bins = 200)
  expect_identical(layer_data(p),
                   layer_data(ggplot(d[idx, ], aes(x, y, colour = g)) + geom_step() + facet_wrap(~f)))
  set.seed(21)
  n <- 3e4
  e <- data.frame(f = rep(c("p", "q"), each = n / 2))
  e$x <- ifelse(e$f == "p", runif(n, 0, 1), runif(n, 100, 1000))
  e <- e[order(e$f, e$x), ]
  e$y <- cumsum(rnorm(n))
  p <- ggplot(e, aes(x, y)) + geom_step_fast(raster = FALSE, n_bins = 150) + facet_wrap(~f, scales = "free_x")
  wins <- lapply(split(e$x, e$f), range); names(wins) <- c("1", "2")
  idx <- m4_ref(e$x, e$y, as.integer(factor(e$f)), n_bins = 150, windows = wins)
  expect_identical(layer_data(p),
                   layer_data(ggplot(e[idx, ], aes(x, y)) + geom_step() + facet_wrap(~f, scales = "free_x")))
})

test_that("NA breaks, log scales, limits, flip and orientation", {
  d <- st_walk(2e4)[c("x", "y")]
  d$y[5001:5100] <- NA
  p <- ggplot(d, aes(x, y)) + geom_step_fast(raster = FALSE, n_bins = 200)
  idx <- m4_ref(d$x, d$y, n_bins = 200)
  expect_identical(layer_data(p), layer_data(ggplot(d[idx, ], aes(x, y)) + geom_step()))
  # the break survives: some drawn rows are NA, and the rows on either
  # side of the gap are kept
  ld <- layer_data(p)
  expect_true(all(c(d$x[5000], d$x[5001], d$x[5100], d$x[5101]) %in% ld$x))
  set.seed(6)
  l <- data.frame(x = 10^seq(0, 5, length.out = 4e4), y = cumsum(rnorm(4e4)))
  p <- ggplot(l, aes(x, y)) + geom_step_fast(raster = FALSE, n_bins = 100) + scale_x_log10()
  idx <- m4_ref(log10(l$x), l$y, n_bins = 100)
  expect_identical(layer_data(p), layer_data(ggplot(l[idx, ], aes(x, y)) + geom_step() + scale_x_log10()))
  p <- ggplot(d, aes(x, y)) + geom_step_fast(raster = FALSE, n_bins = 100) + coord_cartesian(xlim = c(0.2, 0.3))
  expect_identical(nrow(layer_data(p)), length(m4_ref(d$x, d$y, n_bins = 100, lo = 0.2, hi = 0.3)))
  p <- ggplot(d, aes(x, y)) + geom_step_fast(raster = FALSE, n_bins = 300) + coord_flip()
  expect_identical(layer_data(p),
                   layer_data(ggplot(d[m4_ref(d$x, d$y, n_bins = 300), ], aes(x, y)) + geom_step() + coord_flip()))
  set.seed(22)
  o <- data.frame(y = seq_len(3e4) / 3e4, x = cumsum(rnorm(3e4)))
  p <- ggplot(o, aes(x, y)) + geom_step_fast(raster = FALSE, orientation = "y", n_bins = 200)
  expect_identical(layer_data(p),
                   layer_data(ggplot(o[m4_ref(o$y, o$x, n_bins = 200), ], aes(x, y)) +
                                geom_step(orientation = "y")))
  f <- tempfile(fileext = ".png"); ragg::agg_png(f, 600, 400, res = 72)
  p2 <- ggplot(o, aes(x, y)) + geom_step_fast(raster = FALSE, orientation = "y")
  invisible(ggplot_build(p2)); dev.off()
  expect_identical(p2@layers[[1]]$last_reduction$n_bins, 400L * 4L)
})

test_that("non-linear coords draw unreduced with one message; small data is untouched", {
  ggfast:::compat_reset()
  d <- st_walk(2e4)[c("x", "y")]
  p <- ggplot(d, aes(x, y)) + geom_step_fast(raster = FALSE, n_bins = 100) + coord_transform(x = "sqrt")
  expect_message(ld <- layer_data(p), "non-linear")
  expect_identical(ld, layer_data(ggplot(d, aes(x, y)) + geom_step() + coord_transform(x = "sqrt")))
  expect_no_message(layer_data(p))
  ggfast:::compat_reset()
  s <- st_walk(500)
  for (dir in c("hv", "vh", "mid")) {
    expect_identical(layer_data(ggplot(s, aes(x, y, colour = g)) + geom_step_fast(raster = FALSE, direction = dir)),
                     layer_data(ggplot(s, aes(x, y, colour = g)) + geom_step(direction = dir)))
  }
})

test_that("geom_step_fast draws like geom_step at 1e6 rows (column extremes)", {
  # Measured 2026-12-07 on macOS, ragg 1600 x 1000, seed 42, 1e6-row random
  # walk, default multiplier 4 (geom_line_fast on the same data: 0.609 of
  # pixel columns within 1 px, MAD over ink 21.5):
  #   hv : within 1 px 0.630, MAD ink 22.04, MAD all 0.747
  #   vh : within 1 px 0.618, MAD ink 21.96, MAD all 0.746
  #   mid: within 1 px 0.618, MAD ink 21.63, MAD all 0.720
  # Guards: within 1 px >= measured - 0.03, MAD all <= measured + 10%.
  skip_on_cran()
  set.seed(42)
  n <- 1e6
  d <- data.frame(x = seq_len(n) / n, y = cumsum(rnorm(n)))
  ref <- list(hv = c(0.630, 0.747), vh = c(0.618, 0.746), mid = c(0.618, 0.720))
  for (dir in names(ref)) {
    f_full <- withr::local_tempfile(fileext = ".png")
    f_fast <- withr::local_tempfile(fileext = ".png")
    render_png(ggplot(d, aes(x, y)) + geom_step(direction = dir), f_full)
    render_png(ggplot(d, aes(x, y)) + geom_step_fast(raster = FALSE, direction = dir), f_fast)
    ce <- column_extremes_agreement(f_full, f_fast)
    g <- gray_mad(f_full, f_fast)
    message(sprintf("step %s: within 1 px %.4f, MAD ink %.3f, MAD all %.4f",
                    dir, ce$frac_1px, g$mad_ink, g$mad_all))
    expect_gte(ce$frac_1px, ref[[dir]][1] - 0.03)
    expect_lte(g$mad_all, ref[[dir]][2] * 1.1)
  }
})
