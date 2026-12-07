test_that("bin2d equals floor/tabulate, findInterval and data.table refs", {
  set.seed(3)
  n <- 1e5
  x <- c(rnorm(n), NA, NaN, Inf, -Inf, 10, -10)
  y <- c(rnorm(n), 0, 0, 0, 0, 0, 0)
  y[5:10] <- NA
  for (wh in list(c(1L, 1L), c(7L, 3L), c(64L, 48L), c(1600L, 1000L))) {
    w <- wh[1]; h <- wh[2]
    ref <- bin2d_r(x, y, -3, 3, -2.5, 2.5, w, h)
    got <- bin2d(x, y, -3, 3, -2.5, 2.5, w, h)
    expect_identical(got, ref)
    expect_identical(bin2d(x, y, -3, 3, -2.5, 2.5, w, h, parallel = TRUE), ref)
    expect_identical(bin2d_findinterval(x, y, -3, 3, -2.5, 2.5, w, h), ref)
    expect_identical(bin2d_dt(x, y, -3, 3, -2.5, 2.5, w, h), ref)
    expect_identical(dim(got), c(w, h))
  }
})

test_that("bin2d edge cases", {
  # points exactly on xmax / ymax go to the last bin; xmin / ymin to the first
  m <- bin2d(c(0, 1, 1, 0.5), c(0, 1, 0, 1), 0, 1, 0, 1, 2, 2)
  expect_identical(m, matrix(c(1L, 1L, 0L, 2L), 2, 2))
  expect_identical(m, bin2d_findinterval(c(0, 1, 1, 0.5), c(0, 1, 0, 1), 0, 1, 0, 1, 2, 2))
  # interior edge: 0.25 with 4 bins -> bin 2 (1-based), same as findInterval
  expect_identical(which(bin2d(0.25, 0.5, 0, 1, 0, 1, 4, 1) == 1L), 2L)
  # out of range and non-finite skipped
  m <- bin2d(c(-0.1, 1.1, NA, NaN, Inf, 0.5), c(0.5, 0.5, 0.5, 0.5, 0.5, NA), 0, 1, 0, 1, 3, 3)
  expect_identical(sum(m), 0L)
  # empty input
  expect_identical(bin2d(numeric(), numeric(), 0, 1, 0, 1, 4, 5), matrix(0L, 4, 5))
  expect_identical(bin2d(numeric(), numeric(), 0, 1, 0, 1, 4, 5, parallel = TRUE),
                   matrix(0L, 4, 5))
  # degenerate (zero-width) range: everything equal to xmin lands in bin 1
  expect_identical(bin2d(c(2, 2, 3), c(0, 0, 0), 2, 2, 0, 1, 5, 1)[, 1],
                   c(2L, 0L, 0L, 0L, 0L))
  # orientation: x increases down rows, y increases along columns
  m <- bin2d(0.9, 0.1, 0, 1, 0, 1, 10, 5)
  expect_identical(which(m == 1L, arr.ind = TRUE)[1, ], c(row = 10L, col = 1L))
  # integer input coerced
  expect_identical(sum(bin2d(1:10, 1:10, 1, 10, 1, 10, 3, 3)), 10L)
  expect_error(bin2d(1:3, 1:2, 0, 1, 0, 1, 2, 2))
  expect_error(bin2d(1, 1, 0, 1, 0, 1, 0, 2))
  expect_error(bin2d(1, 1, 0, NA, 0, 1, 2, 2))
})

test_that("parallel bin2d equals serial on large input", {
  set.seed(4)
  x <- rnorm(2e6); y <- rnorm(2e6)
  expect_identical(bin2d(x, y, -4, 4, -4, 4, 800, 500, parallel = TRUE),
                   bin2d(x, y, -4, 4, -4, 4, 800, 500))
})
