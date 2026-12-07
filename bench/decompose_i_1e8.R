# One-off: where does i_raster_pre_rust time go at n = 1e8?
# Usage: Rscript bench/decompose_i_1e8.R
suppressPackageStartupMessages(library(ggfast))
n <- 1e8
set.seed(2); k <- sample.int(3L, n, replace = TRUE)
x <- rnorm(n, c(0, 3, 1)[k], c(1, 0.6, 0.4)[k])
y <- rnorm(n, c(0, 2, -2)[k], c(1, 0.6, 0.4)[k]); rm(k); invisible(gc())
tm <- function(e) { gc(FALSE); t0 <- proc.time()[["elapsed"]]; force(e); proc.time()[["elapsed"]] - t0 }
for (r in 1:3) {
  t_range <- tm(xr <- range(x[is.finite(x)]))
  t_range2 <- tm(yr <- range(y[is.finite(y)]))
  t_range_direct <- tm(range(x))
  t_bin <- tm(bin2d(x, y, xr[1], xr[2], yr[1], yr[2], 1600, 1000))
  t_binp <- tm(bin2d(x, y, xr[1], xr[2], yr[1], yr[2], 1600, 1000, parallel = TRUE))
  cat(sprintf("rep %d: range(x[is.finite(x)]) %.3f s, same for y %.3f s, range(x) %.3f s, bin2d serial %.3f s, bin2d rayon %.3f s\n",
              r, t_range, t_range2, t_range_direct, t_bin, t_binp))
}
