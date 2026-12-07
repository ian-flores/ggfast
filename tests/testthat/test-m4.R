# Independent slow reference: explicit loop over buckets.
m4_loop <- function(x, y, n_bins) {
  ok <- which(is.finite(x) & is.finite(y))
  if (!length(ok)) return(integer())
  xmin <- min(x[ok]); xmax <- max(x[ok])
  span <- xmax - xmin
  scale <- if (span > 0) n_bins / span else 0
  b <- pmin(floor((x[ok] - xmin) * scale), n_bins - 1)
  keep <- unlist(lapply(split(seq_along(ok), b), function(g) {
    c(g[1], g[length(g)], g[which.min(y[ok][g])], g[which.max(y[ok][g])])
  }))
  sort(unique(ok[keep]))
}

make_walk <- function(n, seed = 1) {
  set.seed(seed)
  list(x = sort(runif(n, 0, 100)), y = cumsum(rnorm(n)))
}

test_that("m4 matches loop reference, base-R and data.table versions", {
  d <- make_walk(20000)
  for (nb in c(1, 7, 100, 1000)) {
    ref <- m4_loop(d$x, d$y, nb)
    expect_identical(m4_indices(d$x, d$y, nb), as.integer(ref))
    expect_identical(as.integer(m4_indices_r(d$x, d$y, nb)), as.integer(ref))
    expect_identical(as.integer(m4_indices_dt(d$x, d$y, nb)), as.integer(ref))
  }
})

test_that("m4 preserves per-bucket min, max, first and last exactly", {
  d <- make_walk(50000, seed = 2)
  nb <- 500
  idx <- m4_indices(d$x, d$y, nb)
  expect_true(all(diff(idx) > 0))
  scale <- nb / (max(d$x) - min(d$x))
  b_all <- pmin(floor((d$x - min(d$x)) * scale), nb - 1)
  b_keep <- b_all[idx]
  expect_equal(tapply(d$y[idx], b_keep, min), tapply(d$y, b_all, min))
  expect_equal(tapply(d$y[idx], b_keep, max), tapply(d$y, b_all, max))
  # first and last row of each bucket are kept
  expect_true(all(which(!duplicated(b_all)) %in% idx))
  expect_true(all(which(!duplicated(b_all, fromLast = TRUE)) %in% idx))
  # global first and last rows kept
  expect_true(1L %in% idx && length(d$x) %in% idx)
  expect_lte(length(idx), 4 * nb)
})

test_that("m4 edge cases: NA/NaN, empty, n_bins > n, constant x, ties", {
  expect_identical(m4_indices(numeric(), numeric(), 10), integer())
  expect_identical(m4_indices(c(NA, NaN), c(1, 2), 10), integer())
  x <- c(1, 2, NA, 4, 5, NaN, 7); y <- c(5, NA, 3, 1, 9, 2, 4)
  r <- m4_indices(x, y, 3)
  expect_false(any(r %in% c(2L, 3L, 6L)))
  expect_identical(r, as.integer(m4_loop(x, y, 3)))
  expect_identical(r, as.integer(m4_indices_r(x, y, 3)))
  # n_bins > n: every row kept
  expect_identical(m4_indices(1:5, c(3, 1, 4, 1, 5), 100), 1:5)
  # constant x: single bucket -> first, last, min, max
  expect_identical(m4_indices(rep(2, 6), c(3, 1, 4, 1, 5, 9), 10),
                   c(1L, 2L, 6L))
  # Inf is treated as non-finite and skipped
  expect_identical(m4_indices(c(1, 2, 3), c(1, Inf, 3), 1), c(1L, 3L))
  expect_error(m4_indices(1:3, 1:2, 3))
  expect_error(m4_indices(1:3, 1:3, 0))
})
