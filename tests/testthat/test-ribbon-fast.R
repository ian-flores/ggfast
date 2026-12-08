library(ggplot2)

rb_band <- function(n, seed = 12) {
  set.seed(seed)
  mid <- cumsum(rnorm(n))
  data.frame(x = seq_len(n) / n, lo = mid - 3 - abs(rnorm(n)), hi = mid + 3 + abs(rnorm(n)),
             g = factor(sample(c("a", "b", "c"), n, TRUE)), f = sample(c("p", "q"), n, TRUE))
}

test_that("geom_ribbon_fast keeps first, last and both bounds' extremes per bucket", {
  d <- rb_band(5e4)[c("x", "lo", "hi")]
  p <- ggplot(d, aes(x, ymin = lo, ymax = hi)) + geom_ribbon_fast(n_bins = 300)
  idx <- extrema_ref(d$x, list(d$lo, d$hi), n_bins = 300)
  expect_identical(layer_data(p),
                   layer_data(ggplot(d[idx, ], aes(x, ymin = lo, ymax = hi)) + geom_ribbon()))
  expect_s3_class(p@layers[[1]]$geom, "GeomRibbon")
  ld <- layer_data(p)
  expect_identical(range(ld$x), range(d$x))
  expect_identical(range(ld$ymin), range(d$lo))
  expect_identical(range(ld$ymax), range(d$hi))
})

test_that("per bucket, both bounds and the fill span what the full ribbon spans", {
  set.seed(4)
  n <- 3e4
  d <- data.frame(x = sort(runif(n)), lo = cumsum(rnorm(n)))
  d$hi <- d$lo + 2 + abs(cumsum(rnorm(n, sd = 0.2)))
  for (nb in c(41, 250)) {
    idx <- extrema_grouped_raw(d$x, d$lo, d$hi, integer(), 1L, NaN, NaN, as.integer(nb), numeric())
    ext <- function(v, rows) seg_extents(list(x = d$x[rows], y = v[rows]), min(d$x), max(d$x), nb)
    lo_f <- ext(d$lo, seq_len(n)); lo_r <- ext(d$lo, idx)
    hi_f <- ext(d$hi, seq_len(n)); hi_r <- ext(d$hi, idx)
    expect_identical(lo_r, lo_f)
    expect_identical(hi_r, hi_f)
    # fill span per bucket = lowest ymin to highest ymax
    expect_identical(rbind(lo_r["lo", ], hi_r["hi", ]), rbind(lo_f["lo", ], hi_f["hi", ]))
  }
})

test_that("a constant bound needs no extremes; groups follow ggplot2", {
  d <- rb_band(4e4)
  p <- ggplot(d, aes(x, ymax = hi)) + geom_ribbon_fast(ymin = 0, n_bins = 200)
  idx <- extrema_ref(d$x, list(d$hi), n_bins = 200)
  expect_identical(layer_data(p), layer_data(ggplot(d[idx, ], aes(x, ymax = hi)) + geom_ribbon(ymin = 0)))
  # discrete fill splits groups
  p <- ggplot(d, aes(x, ymin = lo, ymax = hi, fill = g)) + geom_ribbon_fast(n_bins = 200)
  idx <- extrema_ref(d$x, list(d$lo, d$hi), as.integer(d$g), n_bins = 200)
  expect_identical(layer_data(p),
                   layer_data(ggplot(d[idx, ], aes(x, ymin = lo, ymax = hi, fill = g)) + geom_ribbon()))
  # a mapped group alone decides the groups, as in ggplot2 (fill varies
  # within a group: a gradient fill)
  p <- ggplot(d, aes(x, ymin = lo, ymax = hi, group = f)) + geom_ribbon_fast(n_bins = 200)
  idx <- extrema_ref(d$x, list(d$lo, d$hi), as.integer(factor(d$f)), n_bins = 200)
  expect_identical(layer_data(p),
                   layer_data(ggplot(d[idx, ], aes(x, ymin = lo, ymax = hi, group = f)) + geom_ribbon()))
})

test_that("facets, free scales, log scales and limits", {
  d <- rb_band(4e4)
  fc <- facet_grid(f ~ g)
  p <- ggplot(d, aes(x, ymin = lo, ymax = hi)) + geom_ribbon_fast(n_bins = 150) + fc
  idx <- extrema_ref(d$x, list(d$lo, d$hi), as.integer(interaction(d$f, d$g)), n_bins = 150)
  expect_identical(layer_data(p), layer_data(ggplot(d[idx, ], aes(x, ymin = lo, ymax = hi)) + geom_ribbon() + fc))
  set.seed(21)
  n <- 3e4
  e <- data.frame(f = rep(c("p", "q"), each = n / 2))
  e$x <- ifelse(e$f == "p", runif(n, 0, 1), runif(n, 100, 1000))
  e <- e[order(e$f, e$x), ]
  e$lo <- cumsum(rnorm(n)); e$hi <- e$lo + 1
  p <- ggplot(e, aes(x, ymin = lo, ymax = hi)) + geom_ribbon_fast(n_bins = 120) +
    facet_wrap(~f, scales = "free_x")
  wins <- lapply(split(e$x, e$f), range); names(wins) <- c("1", "2")
  idx <- extrema_ref(e$x, list(e$lo, e$hi), as.integer(factor(e$f)), n_bins = 120, windows = wins)
  expect_identical(layer_data(p), layer_data(ggplot(e[idx, ], aes(x, ymin = lo, ymax = hi)) +
                                               geom_ribbon() + facet_wrap(~f, scales = "free_x")))
  expect_true(p@layers[[1]]$last_reduction$per_panel_windows)
  set.seed(6)
  l <- data.frame(x = 10^seq(0, 5, length.out = 4e4), lo = cumsum(rnorm(4e4)))
  l$hi <- l$lo + 2
  p <- ggplot(l, aes(x, ymin = lo, ymax = hi)) + geom_ribbon_fast(n_bins = 100) + scale_x_log10()
  idx <- extrema_ref(log10(l$x), list(l$lo, l$hi), n_bins = 100)
  expect_identical(layer_data(p), layer_data(ggplot(l[idx, ], aes(x, ymin = lo, ymax = hi)) +
                                               geom_ribbon() + scale_x_log10()))
  p <- ggplot(d, aes(x, ymin = lo, ymax = hi)) + geom_ribbon_fast(n_bins = 100) +
    coord_cartesian(xlim = c(0.2, 0.3))
  idx <- extrema_ref(d$x, list(d$lo, d$hi), n_bins = 100, lo = 0.2, hi = 0.3)
  expect_identical(nrow(layer_data(p)), length(idx))
  expect_equal(sum(layer_data(p)$x < 0.2), 1L)
})

test_that("NA bounds break the ribbon as in geom_ribbon; Inf bounds are kept", {
  d <- rb_band(2e4)[c("x", "lo", "hi")]
  d$lo[5001:5100] <- NA
  d$hi[9000] <- NaN
  d$hi[12000:12010] <- Inf
  p <- ggplot(d, aes(x, ymin = lo, ymax = hi)) + geom_ribbon_fast(n_bins = 200)
  idx <- extrema_ref(d$x, list(d$lo, d$hi), n_bins = 200)
  stock_red <- ggplot(d[idx, ], aes(x, ymin = lo, ymax = hi)) + geom_ribbon()
  expect_identical(suppressWarnings(layer_data(p)), suppressWarnings(layer_data(stock_red)))
  # the same number of separate ribbons as the full one (geom_ribbon()
  # splits a group at missing rows and draws each piece on its own)
  pieces <- function(p) length(suppressWarnings(layer_grob(p))[[1]]$children)
  full <- ggplot(d, aes(x, ymin = lo, ymax = hi)) + geom_ribbon()
  expect_identical(pieces(p), pieces(full))
  expect_identical(pieces(p), 3L)
  # NA runs keep their first and last rows, so ggplot2 reports those
  expect_warning(ggplotGrob(p), "Removed 3 rows")
  expect_warning(ggplotGrob(full), "Removed 101 rows")
  expect_gte(sum(is.infinite(layer_data(p)$ymax)), 1L)
})

test_that("coord_flip, orientation = 'y' and xmin / xmax", {
  d <- rb_band(3e4)[c("x", "lo", "hi")]
  idx <- extrema_ref(d$x, list(d$lo, d$hi), n_bins = 300)
  p <- ggplot(d, aes(x, ymin = lo, ymax = hi)) + geom_ribbon_fast(n_bins = 300) + coord_flip()
  expect_identical(layer_data(p), layer_data(ggplot(d[idx, ], aes(x, ymin = lo, ymax = hi)) +
                                               geom_ribbon() + coord_flip()))
  # xmin / xmax with y: flipped, bucketed along y
  p <- ggplot(d, aes(y = x, xmin = lo, xmax = hi)) + geom_ribbon_fast(n_bins = 300)
  ld <- layer_data(p)
  expect_true(all(ld$flipped_aes))
  expect_identical(ld, layer_data(ggplot(d[idx, ], aes(y = x, xmin = lo, xmax = hi)) + geom_ribbon()))
  p <- ggplot(d, aes(y = x, xmin = lo, xmax = hi)) + geom_ribbon_fast(orientation = "y", n_bins = 300)
  expect_identical(layer_data(p), ld)
  f <- tempfile(fileext = ".png"); ragg::agg_png(f, 600, 400, res = 72)
  p2 <- ggplot(d, aes(y = x, xmin = lo, xmax = hi)) + geom_ribbon_fast()
  invisible(ggplot_build(p2)); dev.off()
  expect_identical(p2@layers[[1]]$last_reduction$n_bins, 400L * 4L)
  expect_identical(p2@layers[[1]]$last_reduction$axis, "y")
})

test_that("non-linear coords draw unreduced with one message; small data is untouched", {
  ggfast:::compat_reset()
  d <- rb_band(2e4)
  p <- ggplot(d, aes(x, ymin = lo, ymax = hi)) + geom_ribbon_fast(n_bins = 100) + coord_polar()
  expect_message(ld <- layer_data(p), "non-linear")
  expect_identical(ld, layer_data(ggplot(d, aes(x, ymin = lo, ymax = hi)) + geom_ribbon() + coord_polar()))
  expect_no_message(layer_data(p))
  ggfast:::compat_reset()
  s <- rb_band(500)
  for (ot in c("both", "upper", "lower", "full")) {
    expect_identical(
      layer_data(ggplot(s, aes(x, ymin = lo, ymax = hi, fill = g)) + geom_ribbon_fast(outline.type = ot)),
      layer_data(ggplot(s, aes(x, ymin = lo, ymax = hi, fill = g)) + geom_ribbon(outline.type = ot)))
  }
})

test_that("geom_ribbon_fast draws like geom_ribbon at 1e6 rows", {
  # Measured 2026-12-07 on macOS, ragg 1600 x 1000, seed 43, 1e6-row band
  # around a random walk, default multiplier 4:
  #   fill (default grey):  columns with top / bottom fill rows within 1 px
  #                         0.740, max 5 px; MAD ink 1.18; MAD all 0.312;
  #                         pixels differing by > 64 levels: 0
  #   outline only (black): within 1 px 0.572 (geom_line_fast: 0.61);
  #                         MAD all 1.59
  # Guards: within 1 px >= measured - 0.03, MAD all <= measured + 10%,
  # no pixel differing by more than 64 levels for the fill.
  skip_on_cran()
  set.seed(43)
  n <- 1e6
  b <- data.frame(x = seq_len(n) / n, mid = cumsum(rnorm(n)))
  b$lo <- b$mid - 20 - abs(cumsum(rnorm(n, sd = 0.3)))
  b$hi <- b$mid + 20 + abs(rnorm(n, sd = 3))
  f_full <- withr::local_tempfile(fileext = ".png")
  f_fast <- withr::local_tempfile(fileext = ".png")
  base <- ggplot(b, aes(x, ymin = lo, ymax = hi))
  render_png(base + geom_ribbon(), f_full)
  render_png(base + geom_ribbon_fast(), f_fast)
  ce <- column_extremes_agreement(f_full, f_fast); g <- gray_mad(f_full, f_fast)
  pd <- pixel_diff(f_full, f_fast)
  message(sprintf("ribbon fill: within 1 px %.4f, max %s, MAD ink %.3f, MAD all %.4f, > 64 levels %.6f",
                  ce$frac_1px, ce$max_px, g$mad_ink, g$mad_all, pd$frac_bigdiff_all))
  expect_gte(ce$frac_1px, 0.740 - 0.03)
  expect_lte(g$mad_all, 0.312 * 1.1)
  expect_identical(pd$frac_bigdiff_all, 0)
  render_png(base + geom_ribbon(fill = NA, colour = "black"), f_full)
  render_png(base + geom_ribbon_fast(fill = NA, colour = "black"), f_fast)
  ce <- column_extremes_agreement(f_full, f_fast); g <- gray_mad(f_full, f_fast)
  message(sprintf("ribbon outline: within 1 px %.4f, MAD ink %.3f, MAD all %.4f",
                  ce$frac_1px, g$mad_ink, g$mad_all))
  expect_gte(ce$frac_1px, 0.572 - 0.03)
  expect_lte(g$mad_all, 1.590 * 1.1)
})
