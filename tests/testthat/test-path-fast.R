library(ggplot2)

pa_track <- function(n, seed = 15, noise = 0) {
  set.seed(seed)
  t <- seq(0, 6 * pi, length.out = n)
  data.frame(x = sin(t) * (1 + t / 20) + rnorm(n, sd = noise),
             y = cos(1.5 * t) * (1 + t / 30) + rnorm(n, sd = noise),
             g = factor(sample(c("a", "b"), n, TRUE)), f = sample(c("p", "q"), n, TRUE))
}
win_of <- function(x, y) c(range(x, finite = TRUE), range(y, finite = TRUE))

test_that("geom_path_fast keeps the rows of the path kernel, in data order", {
  d <- pa_track(5e4)[c("x", "y")]
  p <- ggplot(d, aes(x, y)) + geom_path_fast(n_bins = 400)
  idx <- path_ref(d$x, d$y, windows = list(`1` = win_of(d$x, d$y)), nx = 400, ny = 400)
  expect_identical(layer_data(p), layer_data(ggplot(d[idx, ], aes(x, y)) + geom_path()))
  expect_s3_class(p@layers[[1]]$geom, "GeomPath")
  expect_lt(length(idx), nrow(d) / 10)
  ld <- layer_data(p)
  expect_identical(ld[c(1, nrow(ld)), c("x", "y")], layer_data(ggplot(d, aes(x, y)) + geom_path())[c(1, nrow(d)), c("x", "y")],
                   ignore_attr = TRUE)
  # n_bins as two numbers: x and y units differ
  p2 <- ggplot(d, aes(x, y)) + geom_path_fast(n_bins = c(300, 50))
  idx2 <- path_ref(d$x, d$y, windows = list(`1` = win_of(d$x, d$y)), nx = 300, ny = 50)
  expect_identical(nrow(layer_data(p2)), length(idx2))
})

test_that("groups follow ggplot2 (rows need not be contiguous); facets and free scales", {
  d <- pa_track(4e4)
  p <- ggplot(d, aes(x, y, colour = g)) + geom_path_fast(n_bins = 300)
  w <- win_of(d$x, d$y)
  idx <- path_ref(d$x, d$y, as.integer(d$g), windows = list(`1` = w, `2` = w), nx = 300, ny = 300)
  expect_identical(layer_data(p), layer_data(ggplot(d[idx, ], aes(x, y, colour = g)) + geom_path()))
  # a mapped group decides alone; colour varies along each path
  p <- ggplot(d, aes(x, y, group = f, colour = g)) + geom_path_fast(n_bins = 300)
  idx <- path_ref(d$x, d$y, as.integer(factor(d$f)), windows = list(`1` = w, `2` = w), nx = 300, ny = 300)
  expect_identical(layer_data(p), layer_data(ggplot(d[idx, ], aes(x, y, group = f, colour = g)) + geom_path()))
  # facets: fixed scales share the layer's window, free scales use the panel's
  p <- ggplot(d, aes(x, y)) + geom_path_fast(n_bins = 300) + facet_wrap(~f)
  idx <- path_ref(d$x, d$y, as.integer(factor(d$f)), windows = list(`1` = w, `2` = w), nx = 300, ny = 300)
  expect_identical(layer_data(p), layer_data(ggplot(d[idx, ], aes(x, y)) + geom_path() + facet_wrap(~f)))
  e <- d
  e$x[e$f == "q"] <- e$x[e$f == "q"] * 100
  p <- ggplot(e, aes(x, y)) + geom_path_fast(n_bins = 300) + facet_wrap(~f, scales = "free")
  wins <- lapply(split(e, e$f), function(s) win_of(s$x, s$y)); names(wins) <- c("1", "2")
  idx <- path_ref(e$x, e$y, as.integer(factor(e$f)), windows = wins, nx = 300, ny = 300)
  expect_identical(layer_data(p),
                   layer_data(ggplot(e[idx, ], aes(x, y)) + geom_path() + facet_wrap(~f, scales = "free")))
})

test_that("NA breaks the path as in geom_path; Inf rows are kept", {
  d <- pa_track(3e4)[c("x", "y")]
  d$x[5001:5100] <- NA
  d$y[9000] <- NaN
  d$y[12000] <- Inf
  p <- ggplot(d, aes(x, y)) + geom_path_fast(n_bins = 300)
  idx <- path_ref(d$x, d$y, windows = list(`1` = win_of(d$x, d$y)), nx = 300, ny = 300)
  expect_identical(suppressWarnings(layer_data(p)),
                   suppressWarnings(layer_data(ggplot(d[idx, ], aes(x, y)) + geom_path())))
  expect_true(all(c(5000L, 5001L, 5100L, 5101L, 8999L, 9000L, 9001L, 11999L, 12000L, 12001L) %in% idx))
  # the same pieces are drawn: runs of finite vertices in the polyline
  pieces <- function(p) {
    g <- suppressWarnings(layer_grob(p))[[1]]
    g <- if (inherits(g, "polyline")) g else g$children[[1]]
    ok <- is.finite(as.numeric(g$x)) & is.finite(as.numeric(g$y))
    sum(diff(c(FALSE, ok)) == 1)
  }
  full <- ggplot(d, aes(x, y)) + geom_path()
  expect_identical(pieces(p), pieces(full))
  expect_gte(pieces(p), 3L)
  f <- tempfile(fileext = ".png"); ragg::agg_png(f, 600, 400, res = 72)
  expect_no_error(suppressWarnings(print(p))); dev.off()
})

test_that("log scales, limits, coord_flip and the cell count from the device", {
  set.seed(5)
  n <- 3e4
  t <- seq(0, 4 * pi, length.out = n)
  l <- data.frame(x = 10^(2 + sin(t)), y = 10^(1 + cos(t) * t / 10))
  p <- ggplot(l, aes(x, y)) + geom_path_fast(n_bins = 200) + scale_x_log10() + scale_y_log10()
  idx <- path_ref(log10(l$x), log10(l$y), windows = list(`1` = win_of(log10(l$x), log10(l$y))), nx = 200, ny = 200)
  expect_identical(layer_data(p), layer_data(ggplot(l[idx, ], aes(x, y)) + geom_path() +
                                               scale_x_log10() + scale_y_log10()))
  d <- pa_track(3e4)[c("x", "y")]
  p <- ggplot(d, aes(x, y)) + geom_path_fast(n_bins = 200) + coord_cartesian(xlim = c(0, 0.5), ylim = c(-1, 0))
  idx <- path_ref(d$x, d$y, windows = list(`1` = c(0, 0.5, -1, 0)), nx = 200, ny = 200)
  expect_identical(layer_data(p), layer_data(ggplot(d[idx, ], aes(x, y)) + geom_path() +
                                               coord_cartesian(xlim = c(0, 0.5), ylim = c(-1, 0))))
  f <- tempfile(fileext = ".png")
  ragg::agg_png(f, 600, 400, res = 72)
  p1 <- ggplot(d, aes(x, y)) + geom_path_fast()
  p2 <- ggplot(d, aes(x, y)) + geom_path_fast() + coord_flip()
  invisible(ggplot_build(p1)); invisible(ggplot_build(p2))
  dev.off()
  expect_identical(p1@layers[[1]]$last_reduction$n_bins, c(600L, 400L) * 4L)
  expect_identical(p2@layers[[1]]$last_reduction$n_bins, c(400L, 600L) * 4L)
})

test_that("non-linear coords draw unreduced with one message; small data is untouched", {
  ggfast:::compat_reset()
  d <- pa_track(2e4)
  p <- ggplot(d, aes(x, y)) + geom_path_fast(n_bins = 100) + coord_polar()
  expect_message(ld <- layer_data(p), "non-linear")
  expect_identical(ld, layer_data(ggplot(d, aes(x, y)) + geom_path() + coord_polar()))
  expect_no_message(layer_data(p))
  ggfast:::compat_reset()
  s <- pa_track(500)
  a <- grid::arrow()
  expect_identical(layer_data(ggplot(s, aes(x, y, colour = g)) + geom_path_fast(arrow = a)),
                   layer_data(ggplot(s, aes(x, y, colour = g)) + geom_path(arrow = a)))
})

test_that("geom_path_fast draws like geom_path at 1e6 rows", {
  # Measured 2026-12-07 on macOS, ragg 1600 x 1000, default multiplier 4,
  # a 1e6-row spiral (seed 45):
  #   smooth: 3.9 percent of rows kept; every ink pixel of either image
  #           within 1 px of ink in the other; MAD ink 0.105, MAD all
  #           0.0014; no pixel off by more than 64 levels
  #   with iid noise (sd 1e-4 data units, ~0.04 px per row): 3.9 percent
  #           kept; ink within 1 px both ways; the full path overdraws its
  #           jitter into a solid band, so the reduced line is lighter:
  #           MAD ink 103.6, MAD all 1.42
  # Guards: ink within 1 px both ways = 1; MAD all <= measured + 10%.
  skip_on_cran()
  set.seed(45)
  n <- 1e6
  t <- seq(0, 6 * pi, length.out = n)
  f_full <- withr::local_tempfile(fileext = ".png")
  f_fast <- withr::local_tempfile(fileext = ".png")
  for (noise in c(0, 1e-4)) {
    set.seed(45)
    tr <- data.frame(x = sin(t) * (1 + t / 20) + rnorm(n, sd = noise),
                     y = cos(1.5 * t) * (1 + t / 30) + rnorm(n, sd = noise))
    p <- ggplot(tr, aes(x, y)) + geom_path_fast()
    render_png(ggplot(tr, aes(x, y)) + geom_path(), f_full)
    render_png(p, f_fast)
    iw <- ink_within(f_full, f_fast); g <- gray_mad(f_full, f_fast)
    kept <- p@layers[[1]]$last_reduction$n_out / n
    message(sprintf("path noise %g: kept %.4f, ink within 1 px %.5f / %.5f, MAD ink %.3f, MAD all %.4f",
                    noise, kept, iw$ref_covered, iw$test_covered, g$mad_ink, g$mad_all))
    expect_identical(c(iw$ref_covered, iw$test_covered), c(1, 1))
    expect_lte(kept, 0.039 * 1.1)
    expect_lte(g$mad_all, if (noise == 0) 0.0014 * 1.1 + 1e-4 else 1.42 * 1.1)
  }
})
