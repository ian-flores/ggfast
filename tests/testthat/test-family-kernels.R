# Rust line-family kernels against the plain-R references in
# helper-familyref.R.

kern_data <- function(n, seed, groups = 3L, sorted = TRUE) {
  set.seed(seed)
  g <- sample(groups, n, TRUE)
  x <- if (sorted) sort(runif(n)) else runif(n)
  y <- cumsum(rnorm(n))
  list(x = x, y = y, y2 = y + abs(rnorm(n)) * 3, g = g)
}

test_that("extrema_grouped_raw matches the R reference (1 and 2 series)", {
  for (sorted in c(TRUE, FALSE)) {
    d <- kern_data(5000, 1 + sorted, sorted = sorted)
    ref1 <- extrema_ref(d$x, list(d$y), d$g, n_bins = 97)
    expect_identical(extrema_grouped_raw(d$x, d$y, numeric(), d$g, 3L, NaN, NaN, 97L, numeric()), ref1)
    ref2 <- extrema_ref(d$x, list(d$y, d$y2), d$g, n_bins = 61)
    expect_identical(extrema_grouped_raw(d$x, d$y, d$y2, d$g, 3L, NaN, NaN, 61L, numeric()), ref2)
  }
  # one group (empty group vector), window, per-group windows
  d <- kern_data(4000, 3, groups = 1L)
  expect_identical(extrema_grouped_raw(d$x, d$y, d$y2, integer(), 1L, 0.2, 0.7, 50L, numeric()),
                   extrema_ref(d$x, list(d$y, d$y2), n_bins = 50, lo = 0.2, hi = 0.7))
  d <- kern_data(4000, 4, groups = 2L)
  gw <- c(0, 0.5, 0.3, 1)
  expect_identical(
    extrema_grouped_raw(d$x, d$y, numeric(), d$g, 2L, NaN, NaN, 40L, gw),
    extrema_ref(d$x, list(d$y), d$g, n_bins = 40, windows = list(`1` = c(0, 0.5), `2` = c(0.3, 1))))
})

test_that("extrema_grouped_raw: NA runs, Inf values, non-finite x", {
  d <- kern_data(3000, 5)
  d$y[100:140] <- NA
  d$y2[600] <- NaN
  d$y[900:905] <- Inf
  d$y2[1200] <- -Inf
  d$x[c(7, 2000)] <- c(NA, Inf)
  ref <- extrema_ref(d$x, list(d$y, d$y2), d$g, n_bins = 80)
  got <- extrema_grouped_raw(d$x, d$y, d$y2, d$g, 3L, NaN, NaN, 80L, numeric())
  expect_identical(got, ref)
  expect_true(all(c(7L, 2000L) %in% got))
  # each NA run keeps only its first and last row
  na_rows <- which(is.na(d$y) | is.na(d$y2))
  expect_lt(sum(got %in% na_rows), length(na_rows))
})

test_that("extrema_grouped_raw keeps exact per-group ranges", {
  d <- kern_data(20000, 6)
  idx <- extrema_grouped_raw(d$x, d$y, d$y2, d$g, 3L, NaN, NaN, 100L, numeric())
  for (g in 1:3) {
    s <- intersect(idx, which(d$g == g))
    expect_identical(range(d$x[s]), range(d$x[d$g == g]))
    expect_identical(range(d$y[s]), range(d$y[d$g == g]))
    expect_identical(range(d$y2[s]), range(d$y2[d$g == g]))
  }
})

stack_frame <- function(m, groups, panels = 1L, seed = 1, sorted = TRUE) {
  set.seed(seed)
  xs <- sort(runif(m))
  d <- expand.grid(i = seq_len(m), g = seq_len(groups), p = seq_len(panels))
  d$x <- xs[d$i]
  d$y <- abs(rnorm(nrow(d))) + 0.1 * d$g
  if (!sorted) d <- d[sample(nrow(d)), ]
  d
}

test_that("stack_extrema_raw matches the R reference", {
  for (sorted in c(TRUE, FALSE)) {
    d <- stack_frame(3000, 4, panels = 2, seed = 2, sorted = sorted)
    for (rev in c(FALSE, TRUE)) {
      res <- stack_extrema_raw(d$x, d$y, d$p, 2L, d$g, 4L, NaN, NaN, 70L, numeric(), rev)
      ref <- stack_ref(d$x, d$y, d$p, d$g, n_bins = 70, reverse = rev)
      expect_identical(res$status, 0L)
      expect_identical(res$idx, ref$idx)
    }
  }
  # all negative; per-panel windows; window limits
  d <- stack_frame(2000, 3, panels = 2, seed = 3)
  d$y <- -d$y
  pw <- c(0, 0.6, 0.2, 1)
  res <- stack_extrema_raw(d$x, d$y, d$p, 2L, d$g, 3L, NaN, NaN, 30L, pw, FALSE)
  expect_identical(res$idx, stack_ref(d$x, d$y, d$p, d$g, n_bins = 30,
                                      windows = list(`1` = c(0, 0.6), `2` = c(0.2, 1)))$idx)
  res <- stack_extrema_raw(d$x, d$y, d$p, 2L, d$g, 3L, 0.3, 0.5, 30L, numeric(), FALSE)
  expect_identical(res$idx, stack_ref(d$x, d$y, d$p, d$g, n_bins = 30, lo = 0.3, hi = 0.5)$idx)
  # every group keeps the same x positions
  ks <- split(d$x[res$idx], paste(d$p, d$g)[res$idx])
  expect_true(all(vapply(ks[c("1 2", "1 3")], identical, TRUE, ks[["1 1"]])))
})

test_that("stack_extrema_raw: single-group panels and refusals", {
  # single group: like extrema with NA runs; non-finite x kept
  d <- stack_frame(3000, 1, seed = 4)
  d$y[50:70] <- NA
  d$x[3000] <- NA
  res <- stack_extrema_raw(d$x, d$y, integer(), 1L, integer(), 1L, NaN, NaN, 40L, numeric(), FALSE)
  expect_identical(res$status, 0L)
  expect_identical(res$idx, stack_ref(d$x, d$y, rep(1L, nrow(d)), rep(1L, nrow(d)), n_bins = 40)$idx)
  # 1: repeated x in a group
  d <- stack_frame(500, 1, seed = 5); d$x[10] <- d$x[11]
  expect_identical(stack_extrema_raw(d$x, d$y, integer(), 1L, integer(), 1L, NaN, NaN, 10L, numeric(), FALSE)$status, 1L)
  # 2: groups with different x
  d <- stack_frame(500, 2, seed = 6); d$x[d$g == 2][5] <- d$x[d$g == 2][5] + 1e-9
  expect_identical(stack_extrema_raw(d$x, d$y, integer(), 1L, d$g, 2L, NaN, NaN, 10L, numeric(), FALSE)$status, 2L)
  d <- stack_frame(500, 2, seed = 6); d <- d[-3, ]
  expect_identical(stack_extrema_raw(d$x, d$y, integer(), 1L, d$g, 2L, NaN, NaN, 10L, numeric(), FALSE)$status, 2L)
  # 3: missing y or x with several groups
  d <- stack_frame(500, 2, seed = 7); d$y[4] <- NA
  expect_identical(stack_extrema_raw(d$x, d$y, integer(), 1L, d$g, 2L, NaN, NaN, 10L, numeric(), FALSE)$status, 3L)
  d <- stack_frame(500, 2, seed = 7); d$x[4] <- NA
  expect_identical(stack_extrema_raw(d$x, d$y, integer(), 1L, d$g, 2L, NaN, NaN, 10L, numeric(), FALSE)$status, 3L)
  # 4: both signs
  d <- stack_frame(500, 2, seed = 8); d$y[4] <- -1
  expect_identical(stack_extrema_raw(d$x, d$y, integer(), 1L, d$g, 2L, NaN, NaN, 10L, numeric(), FALSE)$status, 4L)
  # the reference agrees on every refusal
  expect_identical(stack_ref(d$x, d$y, rep(1L, nrow(d)), d$g, n_bins = 10)$status, 4L)
})

test_that("path_reduce_raw matches the R reference", {
  set.seed(9)
  n <- 6000
  t <- seq(0, 6 * pi, length.out = n)
  x <- sin(t) * t + rnorm(n, sd = 0.01)
  y <- cos(2 * t) * t + rnorm(n, sd = 0.01)
  g <- rep(1:3, length.out = n)          # interleaved groups
  x[c(100:110, 3000)] <- NA
  y[200] <- NaN
  x[400] <- Inf; y[401] <- -Inf
  win <- list(`1` = c(-20, 20, -20, 20), `2` = c(-10, 10, -15, 15), `3` = c(0, 0, -20, 20))
  W <- unlist(win)
  for (cells in list(c(64L, 48L), c(500L, 500L), c(3L, 1L))) {
    got <- path_reduce_raw(x, y, g, 3L, W, cells[1], cells[2])
    expect_identical(got, path_ref(x, y, g, win, cells[1], cells[2]))
  }
  got <- path_reduce_raw(x, y, g, 3L, W, 64L, 48L)
  expect_true(all(c(400L, 401L) %in% got))
  # one group
  got1 <- path_reduce_raw(x, y, integer(), 1L, c(-20, 20, -20, 20), 100L, 100L)
  expect_identical(got1, path_ref(x, y, rep(1L, n), list(`1` = c(-20, 20, -20, 20)), 100, 100))
})

test_that("path_reduce_raw: the reduced path is within sqrt(2) units of the full path", {
  set.seed(10)
  n <- 20000L
  t <- seq(0, 4 * pi, length.out = n)
  x <- sin(t) * 10 + rnorm(n, sd = 0.01); y <- cos(3 * t) * 10 + rnorm(n, sd = 0.01)
  nx <- 200L; ny <- 150L
  idx <- path_reduce_raw(x, y, integer(), 1L, c(-10, 10, -10, 10), nx, ny)
  expect_lt(length(idx), n / 5)
  expect_identical(c(idx[1], idx[length(idx)]), c(1L, n))
  # in units: every dropped row is within 1 unit (both directions) of the
  # kept row before it, so within sqrt(2) units of the reduced path
  u <- (x + 10) * nx / 20; v <- (y + 10) * ny / 20
  prev <- idx[findInterval(seq_len(n), idx)]
  expect_true(all(pmax(abs(u - u[prev]), abs(v - v[prev])) <= 1))
  # distance of every full-path vertex to the reduced polyline
  seg_dist <- function(px, py, ax, ay, bx, by) {
    dx <- bx - ax; dy <- by - ay; l2 <- dx^2 + dy^2
    t <- ifelse(l2 > 0, pmin(1, pmax(0, ((px - ax) * dx + (py - ay) * dy) / l2)), 0)
    sqrt((px - ax - t * dx)^2 + (py - ay - t * dy)^2)
  }
  k <- findInterval(seq_len(n), idx)
  k[k == length(idx)] <- length(idx) - 1L
  a <- idx[k]; b <- idx[k + 1L]
  d <- seg_dist(u, v, u[a], v[a], u[b], v[b])
  expect_lte(max(d), sqrt(2))
})

test_that("kernels check their arguments", {
  expect_error(extrema_grouped_raw(1:3 + 0, c(1, 2), numeric(), integer(), 1L, NaN, NaN, 2L, numeric()), "length")
  expect_error(stack_extrema_raw(c(1, 2), 1, integer(), 1L, integer(), 1L, NaN, NaN, 2L, numeric(), FALSE), "length")
  expect_error(path_reduce_raw(c(1, 2), c(1, 2), integer(), 1L, c(0, 1), 2L, 2L), "windows")
  expect_error(path_reduce_raw(c(1, 2), c(1, 2), integer(), 1L, c(0, 1, 0, 1), 0L, 2L), "nx")
})
