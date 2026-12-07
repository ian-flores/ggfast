# Diagnostic: does the full-vs-M4 diff depend on stroke width?
# Usage: Rscript bench/pixel_diff_linewidth.R
suppressPackageStartupMessages({library(ggplot2); library(ggfast)})
source(file.path("tests", "testthat", "helper-pixel.R"))
set.seed(42); n <- 1e6
d <- data.frame(x = seq_len(n) / n, y = cumsum(rnorm(n)))
res <- do.call(rbind, lapply(c(0.1, 0.25, 0.5, 1), function(lw) {
  f1 <- tempfile(fileext = ".png"); f2 <- tempfile(fileext = ".png")
  render_png(ggplot(d, aes(x, y)) + geom_line(linewidth = lw), f1)
  render_png(ggplot(d, aes(x, y)) + geom_line(stat = "m4", linewidth = lw), f2)
  r <- pixel_diff(f1, f2)
  data.frame(linewidth_mm = lw, approx_px_at_72dpi = round(lw * 72.27 / 25.4 * 72 / 96, 2),
             frac_diff_all = r$frac_diff_all, frac_diff_ink = r$frac_diff_ink,
             frac_bigdiff_all = r$frac_bigdiff_all)
}))
print(res, digits = 4)
write.csv(res, file.path("bench", "results", "pixel_diff_linewidth.csv"), row.names = FALSE)
