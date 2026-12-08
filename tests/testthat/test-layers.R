library(ggplot2)

walk_df <- function(n, seed = 42) {
  set.seed(seed)
  data.frame(x = seq_len(n) / n, y = cumsum(rnorm(n)))
}
clusters_df <- function(n, seed = 7) {
  set.seed(seed)
  k <- sample(3, n, replace = TRUE)
  data.frame(x = rnorm(n, c(0, 3, 1)[k], c(1, 0.6, 0.4)[k]),
             y = rnorm(n, c(0, 2, -2)[k], c(1, 0.6, 0.4)[k]))
}

test_that("stat_m4 / geom_line(stat = 'm4') build and render", {
  d <- walk_df(1e5)
  p1 <- ggplot(d, aes(x, y)) + geom_line(stat = "m4", n_bins = 500)
  b <- ggplot_build(p1)
  expect_lte(nrow(b$data[[1]]), 4 * 500)
  expect_equal(range(b$data[[1]]$y), range(d$y))
  p2 <- ggplot(d, aes(x, y)) + stat_m4(n_bins = 300)
  expect_lte(nrow(ggplot_build(p2)$data[[1]]), 4 * 300)
  # grouped data: each group reduced independently
  d$g <- rep(c("a", "b"), length.out = nrow(d))
  p3 <- ggplot(d, aes(x, y, colour = g)) + stat_m4(n_bins = 100)
  expect_lte(nrow(ggplot_build(p3)$data[[1]]), 2 * 4 * 100)
  f <- withr::local_tempfile(fileext = ".png")
  expect_no_error(render_png(p1, f))
  expect_true(file.size(f) > 1000)
  expect_no_error(render_png(p3, f))
})

test_that("geom_point_raster renders (serial and parallel identical, facets)", {
  s <- clusters_df(2e5)
  f <- withr::local_tempfile(fileext = ".png")
  p <- ggplot(s, aes(x, y)) + geom_point_raster()
  expect_no_error(render_png(p, f))
  img <- png::readPNG(f)
  expect_equal(dim(img)[1:2], c(1000, 1600))
  p_par <- ggplot(s, aes(x, y)) + geom_point_raster(parallel = TRUE)
  f2 <- withr::local_tempfile(fileext = ".png")
  render_png(p_par, f2)
  expect_identical(png::readPNG(f2), img)
  # facetting works for the in-layer path
  s$g <- rep(c("a", "b"), length.out = nrow(s))
  p_facet <- ggplot(s, aes(x, y)) + geom_point_raster() + facet_wrap(~g)
  expect_no_error(render_png(p_facet, f))
})

test_that("row-level M4 guarantee holds end to end through geom_line_fast", {
  # Kernel-level exactness is covered in test-m4.R / test-line-fast.R; this
  # checks the same guarantee survives the whole ggplot2 pipeline with
  # groups: per group and bucket, the first / last / min-y / max-y rows are
  # in the drawn data, and each group's x and y ranges are preserved exactly.
  set.seed(8)
  n <- 6e4
  d <- data.frame(x = sort(runif(n)), y = cumsum(rnorm(n)),
                  g = factor(sample(c("a", "b", "c"), n, TRUE)))
  nb <- 250
  ld <- layer_data(ggplot(d, aes(x, y, colour = g)) + geom_line_fast(raster = FALSE, n_bins = nb))
  lo <- min(d$x); hi <- max(d$x)
  b <- pmin(floor((d$x - lo) * (nb / (hi - lo))), nb - 1)
  grp_of <- as.integer(d$g)
  for (k in 1:3) {
    s <- d[grp_of == k, ]; bk <- b[grp_of == k]
    drawn <- ld[ld$group == k, ]
    key <- paste(s$x, s$y); kd <- paste(drawn$x, drawn$y)
    need <- unlist(lapply(split(seq_len(nrow(s)), bk), function(i)
      c(i[1], i[length(i)], i[which.min(s$y[i])], i[which.max(s$y[i])])))
    expect_true(all(key[need] %in% kd))
    expect_identical(range(drawn$y), range(s$y))
    expect_identical(range(drawn$x), range(s$x))
  }
})

test_that("visual difference regression guard at default multiplier (1e6 pts)", {
  # REGRESSION GUARD, NOT A CORRECTNESS CLAIM. geom_line_fast() is not
  # pixel-identical to geom_line(): with ggplot2's anti-aliased ~1 px strokes
  # M4 does not preserve per-column ink extents (see bench/results/visual_m4.csv
  # and ?geom_line_fast). Measured 2026-12-07 (ggplot2 4.0.5, ragg 1.5.0,
  # 1600x1000, seed 42, multiplier 4; byte-identical over 3 separate runs):
  #   mean |gray diff| over all pixels = 0.712252 (0-255 scale)
  #   any-channel-differs fraction     = 0.0099719
  # Bounds = measured + 10% margin, to catch regressions (e.g. a kernel change
  # that drops extremes) while tolerating small renderer changes.
  skip_on_cran()
  set.seed(42)
  n <- 1e6
  d <- data.frame(x = seq_len(n) / n, y = cumsum(rnorm(n)))
  f_full <- withr::local_tempfile(fileext = ".png")
  f_fast <- withr::local_tempfile(fileext = ".png")
  render_png(ggplot(d, aes(x, y)) + geom_line(), f_full)
  render_png(ggplot(d, aes(x, y)) + geom_line_fast(raster = FALSE), f_fast)
  g <- gray_mad(f_full, f_fast)
  p <- pixel_diff(f_full, f_fast)
  msg <- sprintf("visual guard 1e6 m=4: mad_all %.6f, mad_ink %.4f, any-channel %.7f",
                 g$mad_all, g$mad_ink, p$frac_diff_all)
  message(msg)
  out <- Sys.getenv("GGFAST_PIXEL_DIFF_OUT")
  if (nzchar(out)) writeLines(msg, out)
  expect_lte(g$mad_all, 0.79)
  expect_lte(p$frac_diff_all, 0.0110)
})
