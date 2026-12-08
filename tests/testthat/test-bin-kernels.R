test_that("bin1d_raw counts as cut(include.lowest = TRUE) + tabulate", {
  set.seed(1)
  br <- c(-2, -1, -0.5, 0, 0.25, 1, 3)
  x <- c(rnorm(5000), br, br + 1e-12, br - 1e-12, NA, NaN, Inf, -Inf, -5, 5)
  for (right in c(TRUE, FALSE)) {
    ref <- tabulate(as.integer(cut(x, br, right = right, include.lowest = TRUE)), length(br) - 1)
    got <- ggfast:::bin1d_raw(x, double(), integer(), c(0L, length(x)), br, right, FALSE)
    expect_identical(got, as.double(ref))
    expect_identical(ggfast:::bin1d_raw(x, double(), integer(), c(0L, length(x)), br, right, TRUE),
                     got)
  }
  # weights: NaN weights add nothing
  w <- runif(length(x)); w[c(3, 9)] <- NA
  idx <- cut(x, br, include.lowest = TRUE)
  ref <- as.numeric(tapply(ifelse(is.na(w), 0, w), idx, sum))
  ref[is.na(ref)] <- 0
  expect_equal(ggfast:::bin1d_raw(x, w, integer(), c(0L, length(x)), br, TRUE, FALSE), ref,
               tolerance = 1e-12)  # sums in a different order
  expect_error(ggfast:::bin1d_raw(x, double(), integer(), c(0L, length(x)), c(1, 1), TRUE, FALSE))
  expect_error(ggfast:::bin1d_raw(x, double(), integer(), c(0L, length(x) + 1L), br, TRUE, FALSE))
})

test_that("bins_prep_raw keeps extremes and non-finite rows and orders rows by cell", {
  x <- c(5, NA, 1, 9, 3, Inf, 2, 2, 7)
  y <- c(1, 1, 8, 2, 0, 1, NaN, 4, 1)
  w <- c(1, 1, 1, 1, 2, 1, 1, 1, 1)
  cell <- c(1L, 1L, 2L, 1L, 2L, 2L, 2L, 1L, 1L)
  p <- ggfast:::bins_prep_raw(x, y, w, cell, 2L)
  # cell 1 finite rows 1, 4, 8, 9: first 1, xmin 8, xmax 4, ymin 1, ymax 8;
  # cell 2 finite rows 3, 5: first 3, xmin 3, xmax 5, ymin 5, ymax 3, weight
  # differs at 5; non-finite rows 2, 6, 7
  expect_identical(p$standin, c(1L, 2L, 3L, 4L, 5L, 6L, 7L, 8L))
  expect_identical(p$perm, c(0L, 3L, 7L, 8L, 2L, 4L))
  expect_identical(p$ranges, c(0L, 4L, 4L, 6L))
  p1 <- ggfast:::bins_prep_raw(x, double(), double(), integer(), 1L)
  expect_identical(p1$standin, c(1L, 2L, 3L, 4L, 6L))
  expect_identical(p1$ranges, c(0L, 7L))
})

test_that("bin2d_cells_raw counts per cell, x bin fastest", {
  set.seed(2)
  x <- c(runif(3000, -1, 2), NA, 1); y <- c(runif(3000, -1, 2), 1, Inf)
  bx <- c(-1, 0, 0.5, 2); by <- c(-1, 1, 2)
  res <- ggfast:::bin2d_cells_raw(x, y, double(), integer(), c(0L, length(x)), bx, TRUE, by,
                                  FALSE, TRUE)
  ix <- as.integer(cut(x, bx, include.lowest = TRUE))
  iy <- as.integer(cut(y, by, right = FALSE, include.lowest = TRUE))
  ok <- !is.na(ix) & !is.na(iy)
  ref <- tabulate(ix[ok] + (iy[ok] - 1L) * 3L, 6L)
  expect_identical(res$n, as.double(ref))
  expect_identical(res$s, double())
})
