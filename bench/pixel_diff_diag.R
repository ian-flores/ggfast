# Diagnostic: how does the full-vs-M4 pixel diff depend on n_bins / alignment?
# Usage: Rscript bench/pixel_diff_diag.R [n]
suppressPackageStartupMessages({library(ggplot2); library(ggfast)})
source(file.path("tests", "testthat", "helper-pixel.R"))
args <- commandArgs(TRUE)
n <- if (length(args)) as.numeric(args[1]) else 1e6
set.seed(42)
d <- data.frame(x = seq_len(n) / n, y = cumsum(rnorm(n)))
out <- file.path("bench", "results", "pixel_diff")
dir.create(out, recursive = TRUE, showWarnings = FALSE)
base <- ggplot(d, aes(x, y))
# measure panel width in px with a probe grob that records its viewport size
.probe <- new.env()
makeContent.ggfast_probe <- function(x) {
  .probe$w <- grid::convertWidth(grid::unit(1, "npc"), "inches", valueOnly = TRUE) * 72
  x
}
registerS3method("makeContent", "ggfast_probe", makeContent.ggfast_probe,
                 envir = asNamespace("grid"))
ragg::agg_png(tempfile(fileext = ".png"), 1600, 1000, res = 72)
print(base + annotation_custom(grid::gTree(cl = "ggfast_probe")))
dev.off()
panel_px <- .probe$w
data_px <- panel_px / 1.1  # default 5% expansion each side
cat(sprintf("panel width %.1f px, data range spans %.1f px\n", panel_px, data_px))
f_full <- file.path(out, "full.png"); f_full2 <- file.path(out, "full_again.png")
render_png(base + geom_line(), f_full)
render_png(base + geom_line(), f_full2)
r0 <- pixel_diff(f_full, f_full2)
cat(sprintf("full vs full (determinism): %.6f\n", r0$frac_diff_all))
nb <- c(device_1600 = 1600, data_px = round(data_px), x2 = 2 * round(data_px),
        x4 = 4 * round(data_px), x16 = 16 * round(data_px), half = round(data_px / 2))
res <- do.call(rbind, lapply(names(nb), function(k) {
  f <- file.path(out, sprintf("m4_%s.png", k))
  p <- base + geom_line(stat = "m4", n_bins = nb[[k]])
  rows <- nrow(layer_data(p))
  render_png(p, f)
  r <- pixel_diff(f_full, f)
  data.frame(n_bins = nb[[k]], label = k, rows_kept = rows,
             frac_diff_all = r$frac_diff_all, frac_diff_ink = r$frac_diff_ink,
             frac_bigdiff_all = r$frac_bigdiff_all)
}))
print(res, digits = 4)
write.csv(res, file.path("bench", "results", "pixel_diff_diag.csv"), row.names = FALSE)
