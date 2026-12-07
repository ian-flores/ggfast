# Diagnostic: does M4's column-extreme guarantee hold when anti-aliasing is
# off? Same data / size, png(type = "cairo", antialias = "none"), with the
# default linewidth and with a hairline. Usage: Rscript bench/m4_aliased_diag.R
suppressPackageStartupMessages({library(ggplot2); library(ggfast)})
source(file.path("tests", "testthat", "helper-pixel.R"))
set.seed(42); n <- 1e6
d <- data.frame(x = seq_len(n) / n, y = cumsum(rnorm(n)))
out <- file.path("bench", "results", "visual", "aliased")
dir.create(out, recursive = TRUE, showWarnings = FALSE)
rend <- function(p, f, aa) {
  if (aa) ragg::agg_png(f, 1600, 1000, res = 72)
  else grDevices::png(f, 1600, 1000, res = 72, type = "cairo", antialias = "none")
  print(p); grDevices::dev.off()
}
res <- list()
for (aa in c(TRUE, FALSE)) for (lw in c(0.5, 0.1)) {
  tag <- sprintf("%s_lw%g", if (aa) "ragg_aa" else "cairo_noaa", lw)
  f_full <- file.path(out, sprintf("full_%s.png", tag))
  rend(ggplot(d, aes(x, y)) + geom_line(linewidth = lw), f_full, aa)
  for (m in c(1, 4)) {
    f <- file.path(out, sprintf("m4x%g_%s.png", m, tag))
    rend(ggplot(d, aes(x, y)) + geom_line_fast(multiplier = m, linewidth = lw), f, aa)
    r <- column_extremes_agreement(f_full, f); g <- gray_mad(f_full, f)
    res[[length(res) + 1]] <- data.frame(device = if (aa) "ragg (AA)" else "cairo no-AA",
      linewidth = lw, multiplier = m, n_cols = r$n_cols, frac_0px = r$frac_0px,
      frac_1px = r$frac_1px, mad_all = g$mad_all, mad_ink = g$mad_ink)
  }
}
res <- do.call(rbind, res)
print(res, row.names = FALSE, digits = 4)
write.csv(res, file.path("bench", "results", "m4_aliased_diag.csv"), row.names = FALSE)
