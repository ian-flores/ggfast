library(ggplot2)

lf_walk <- function(n, seed = 11) {
  set.seed(seed)
  data.frame(x = seq_len(n) / n, y = cumsum(rnorm(n)),
             g = factor(sample(c("a", "b", "c"), n, TRUE)),
             f = sample(c("p", "q"), n, TRUE))
}
xy <- function(p) {
  d <- layer_data(p)
  d[order(d$PANEL, d$group, d$x), c("x", "y", "PANEL", "group")]
}

test_that("simple case identical to manual Rust M4 pre-reduction", {
  d <- lf_walk(2e5)[c("x", "y")]
  fast <- layer_data(ggplot(d, aes(x, y)) + geom_line_fast(raster = FALSE, n_bins = 777))
  man <- layer_data(ggplot(m4_reduce(d, n_bins = 777), aes(x, y)) + geom_line())
  expect_identical(fast, man)
  expect_lte(nrow(fast), 4 * 777)
  # matches the independent R reference too
  expect_identical(m4_ref(d$x, d$y, n_bins = 777), m4_indices(d$x, d$y, 777))
})

test_that("grouping by discrete aesthetics matches per-group reference", {
  d <- lf_walk(5e4)
  p <- ggplot(d, aes(x, y, colour = g)) + geom_line_fast(raster = FALSE, n_bins = 300)
  ld <- layer_data(p)
  idx <- m4_ref(d$x, d$y, as.integer(d$g), n_bins = 300)
  man <- layer_data(ggplot(d[idx, ], aes(x, y, colour = g)) + geom_line())
  expect_identical(ld, man)
  expect_equal(length(unique(ld$group)), 3L)
  # group aesthetic and linetype mapping
  p2 <- ggplot(d, aes(x, y, group = g, linetype = f)) + geom_line_fast(raster = FALSE, n_bins = 200)
  idx2 <- m4_ref(d$x, d$y, as.integer(interaction(d$g, d$f)), n_bins = 200)
  expect_identical(layer_data(p2),
                   layer_data(ggplot(d[idx2, ], aes(x, y, group = g, linetype = f)) + geom_line()))
})

test_that("facets: each panel reduced separately", {
  d <- lf_walk(5e4)
  for (fc in list(facet_wrap(~f), facet_grid(f ~ g))) {
    p <- ggplot(d, aes(x, y)) + geom_line_fast(raster = FALSE, n_bins = 250) + fc
    gid <- if (inherits(fc, "FacetGrid")) interaction(d$f, d$g) else factor(d$f)
    idx <- m4_ref(d$x, d$y, as.integer(gid), n_bins = 250)
    expect_identical(layer_data(p), layer_data(ggplot(d[idx, ], aes(x, y)) + geom_line() + fc))
  }
})

test_that("unsorted x gives the same lines as sorted x", {
  d <- lf_walk(5e4)
  set.seed(3); sh <- d[sample(nrow(d)), ]
  a <- xy(ggplot(d, aes(x, y, colour = g)) + geom_line_fast(raster = FALSE, n_bins = 400))
  b <- xy(ggplot(sh, aes(x, y, colour = g)) + geom_line_fast(raster = FALSE, n_bins = 400))
  rownames(a) <- rownames(b) <- NULL
  expect_identical(a, b)
  idx <- m4_ref(sh$x, sh$y, as.integer(sh$g), n_bins = 400)
  expect_identical(m4_grouped_raw(sh$x, sh$y, as.integer(sh$g), 3L, NaN, NaN, 400L, numeric()), idx)
})

test_that("NA / non-finite y breaks the line instead of bridging it", {
  d <- lf_walk(2e4)[c("x", "y")]
  d$y[5001:5100] <- NA
  d$y[12000] <- NaN
  p <- ggplot(d, aes(x, y)) + geom_line_fast(raster = FALSE, n_bins = 200)
  ld <- layer_data(p)
  expect_true(all(c(d$x[5001], d$x[5100], d$x[12000]) %in% ld$x[is.na(ld$y)]))
  expect_identical(m4_ref(d$x, d$y, n_bins = 200),
                   m4_grouped_raw(d$x, d$y, integer(), 1L, NaN, NaN, 200L, numeric()))
  # drawn: same number of separate path pieces as the full geom_line
  pieces <- function(p) {
    g <- layer_grob(p)[[1]]
    dd <- layer_data(p)
    sum(diff(c(FALSE, is.finite(dd$y))) == 1)
  }
  expect_identical(pieces(p), pieces(ggplot(d, aes(x, y)) + geom_line()))
  expect_warning(print_to_null <- {
    f <- tempfile(fileext = ".png"); ragg::agg_png(f); print(p); dev.off()
  }, NA)
  # stat_m4 now also breaks at NA
  ls <- layer_data(ggplot(d, aes(x, y)) + stat_m4(n_bins = 200))
  expect_true(any(is.na(ls$y)))
  expect_true(d$x[5001] %in% ls$x)
})

test_that("mapped expressions are evaluated before reduction", {
  set.seed(5)
  d <- data.frame(t = sort(runif(3e4)), v = exp(cumsum(rnorm(3e4, sd = 0.01))))
  p <- ggplot(d, aes(x = t * 2, y = log(v))) + geom_line_fast(raster = FALSE, n_bins = 150)
  idx <- m4_ref(d$t * 2, log(d$v), n_bins = 150)
  expect_identical(layer_data(p),
                   layer_data(ggplot(d[idx, ], aes(x = t * 2, y = log(v))) + geom_line()))
  expect_identical(p$labels$x %||% get_labs(p)$x, "t * 2")
})

test_that("log x scale buckets uniformly in transformed space", {
  set.seed(6)
  d <- data.frame(x = 10^seq(0, 5, length.out = 4e4), y = cumsum(rnorm(4e4)))
  p <- ggplot(d, aes(x, y)) + geom_line_fast(raster = FALSE, n_bins = 100) + scale_x_log10()
  idx <- m4_ref(log10(d$x), d$y, n_bins = 100)
  expect_identical(layer_data(p),
                   layer_data(ggplot(d[idx, ], aes(x, y)) + geom_line() + scale_x_log10()))
  f <- tempfile(fileext = ".png"); ragg::agg_png(f)
  expect_no_error(print(p)); dev.off()
})

test_that("coord_cartesian(xlim) and scale limits bucket over the visible window", {
  d <- lf_walk(4e4)[c("x", "y")]
  p <- ggplot(d, aes(x, y)) + geom_line_fast(raster = FALSE, n_bins = 100) + coord_cartesian(xlim = c(0.2, 0.3))
  idx <- m4_ref(d$x, d$y, n_bins = 100, lo = 0.2, hi = 0.3)
  ld <- layer_data(p)
  expect_identical(nrow(ld), length(idx))
  expect_equal(sum(ld$x < 0.2), 1L)  # only the edge row on each side
  expect_equal(sum(ld$x > 0.3), 1L)
  # inside the window this is a dense M4 (about 4 rows per bucket), not a
  # coarse one over the full range
  expect_gt(sum(ld$x >= 0.2 & ld$x <= 0.3), 300)
  # log scale + coord limits given in data units
  d2 <- data.frame(x = 10^seq(0, 4, length.out = 4e4), y = cumsum(rnorm(4e4)))
  p2 <- ggplot(d2, aes(x, y)) + geom_line_fast(raster = FALSE, n_bins = 100) + scale_x_log10() +
    coord_cartesian(xlim = c(10, 100))
  idx2 <- m4_ref(log10(d2$x), d2$y, n_bins = 100, lo = 1, hi = 2)
  expect_identical(nrow(layer_data(p2)), length(idx2))
  # scale limits: same window; out-of-range rows are then censored by ggplot2
  p3 <- ggplot(d, aes(x, y)) + geom_line_fast(raster = FALSE, n_bins = 100) + scale_x_continuous(limits = c(0.2, 0.3))
  expect_identical(nrow(suppressWarnings(layer_data(p3))) , length(idx))
})

test_that("small data is passed through untouched; render works", {
  d <- lf_walk(500)
  p <- ggplot(d, aes(x, y, colour = g)) + geom_line_fast(raster = FALSE)
  expect_identical(layer_data(p), layer_data(ggplot(d, aes(x, y, colour = g)) + geom_line()))
  f <- tempfile(fileext = ".png"); ragg::agg_png(f, 800, 500)
  expect_no_error(print(ggplot(lf_walk(1e5), aes(x, y, colour = g)) + geom_line_fast(raster = FALSE) + facet_wrap(~f)))
  dev.off()
})

# ---- item 3: correctness gaps ----------------------------------------------

test_that("facets with free x scales bucket each panel over its own x range", {
  set.seed(21)
  n <- 3e4
  d <- data.frame(f = rep(c("p", "q"), each = n / 2))
  d$x <- ifelse(d$f == "p", runif(n, 0, 1), runif(n, 100, 1000))
  d <- d[order(d$f, d$x), ]
  d$y <- cumsum(rnorm(n))
  p <- ggplot(d, aes(x, y)) + geom_line_fast(raster = FALSE, n_bins = 150) + facet_wrap(~f, scales = "free_x")
  wins <- lapply(split(d$x, d$f), range)
  names(wins) <- c("1", "2")
  idx <- m4_ref(d$x, d$y, as.integer(factor(d$f)), n_bins = 150, windows = wins)
  expect_identical(layer_data(p),
                   layer_data(ggplot(d[idx, ], aes(x, y)) + geom_line() + facet_wrap(~f, scales = "free_x")))
  expect_true(p@layers[[1]]$last_reduction$per_panel_windows)
  # with fixed scales the small-range panel would get only a handful of buckets
  pf <- ggplot(d, aes(x, y)) + geom_line_fast(raster = FALSE, n_bins = 150) + facet_wrap(~f)
  expect_lt(sum(layer_data(pf)$PANEL == 1), sum(layer_data(p)$PANEL == 1) / 10)
})

test_that("coord_flip: same rows, buckets sized from device height, xlim is the x aesthetic", {
  d <- lf_walk(3e4)[c("x", "y")]
  p <- ggplot(d, aes(x, y)) + geom_line_fast(raster = FALSE, n_bins = 300) + coord_flip()
  expect_identical(layer_data(p),
                   layer_data(ggplot(m4_reduce(d, n_bins = 300), aes(x, y)) + geom_line() + coord_flip()))
  f <- tempfile(fileext = ".png"); ragg::agg_png(f, 600, 400, res = 72)
  p2 <- ggplot(d, aes(x, y)) + geom_line_fast(raster = FALSE, multiplier = 4) + coord_flip()
  invisible(ggplot_build(p2)); dev.off()
  expect_identical(p2@layers[[1]]$last_reduction$n_bins, 400L * 4L)
  p3 <- ggplot(d, aes(x, y)) + geom_line_fast(raster = FALSE, n_bins = 100) + coord_flip(xlim = c(0.2, 0.3))
  expect_identical(nrow(layer_data(p3)), length(m4_ref(d$x, d$y, n_bins = 100, lo = 0.2, hi = 0.3)))
})

test_that("orientation = 'y' buckets along y and keeps x extremes", {
  set.seed(22)
  n <- 3e4
  d <- data.frame(y = seq_len(n) / n, x = cumsum(rnorm(n)))
  p <- ggplot(d, aes(x, y)) + geom_line_fast(raster = FALSE, orientation = "y", n_bins = 200)
  idx <- m4_ref(d$y, d$x, n_bins = 200)
  expect_identical(layer_data(p),
                   layer_data(ggplot(d[idx, ], aes(x, y)) + geom_line(orientation = "y")))
  expect_identical(range(layer_data(p)$x), range(d$x))
  f <- tempfile(fileext = ".png"); ragg::agg_png(f, 600, 400, res = 72)
  p2 <- ggplot(d, aes(x, y)) + geom_line_fast(raster = FALSE, orientation = "y")
  invisible(ggplot_build(p2)); dev.off()
  expect_identical(p2@layers[[1]]$last_reduction$n_bins, 400L * 4L)
})

test_that("non-linear coords: unreduced (identical to geom_line) with one message", {
  ggfast:::compat_reset()
  d <- lf_walk(2e4)[c("x", "y")]
  p <- ggplot(d, aes(x, y)) + geom_line_fast(raster = FALSE, n_bins = 100) + coord_transform(x = "sqrt")
  expect_message(ld <- layer_data(p), "non-linear")
  expect_identical(ld, layer_data(ggplot(d, aes(x, y)) + geom_line() + coord_transform(x = "sqrt")))
  expect_no_message(layer_data(p))
  ggfast:::compat_reset()
})

test_that("non-finite x rows: same 'Removed n rows' warning as geom_line", {
  d <- lf_walk(2e4)[c("x", "y")]
  d$x[c(5, 500, 9000)] <- NA
  d$x[12000] <- NaN
  w_full <- capture_warnings(ggplotGrob(ggplot(d, aes(x, y)) + geom_line()))
  w_fast <- capture_warnings(ggplotGrob(ggplot(d, aes(x, y)) + geom_line_fast(raster = FALSE, n_bins = 100)))
  expect_true(any(grepl("Removed 4 rows", w_full)))
  expect_identical(w_fast, w_full)
})

test_that("Inf y is drawn like geom_line; an NA inside an Inf run still breaks", {
  d <- lf_walk(2e4)[c("x", "y")]
  d$y[1000:1010] <- Inf
  d$y[1005] <- NA
  d$y[3000:3004] <- -Inf
  idx <- m4_ref(d$x, d$y, n_bins = 120)
  p <- ggplot(d, aes(x, y)) + geom_line_fast(raster = FALSE, n_bins = 120)
  expect_identical(layer_data(p), layer_data(ggplot(d[idx, ], aes(x, y)) + geom_line()))
  ld <- layer_data(p)
  expect_true(all(d$x[c(1000, 1004, 1005, 1006, 1010, 3000, 3004)] %in% ld$x))
  expect_identical(sum(is.na(ld$y)), 1L)
})

test_that("continuous colour along a line: values come from retained rows", {
  d <- lf_walk(2e4)[c("x", "y")]
  p <- ggplot(d, aes(x, y, colour = y)) + geom_line_fast(raster = FALSE, n_bins = 100)
  idx <- m4_ref(d$x, d$y, n_bins = 100)
  ld <- layer_data(p)
  expect_identical(ld, layer_data(ggplot(d[idx, ], aes(x, y, colour = y)) + geom_line()))
  expect_equal(length(unique(ld$group)), 1L)  # continuous colour does not split groups
})
