# Diagnostic: is the column-extreme mismatch caused by buckets straddling
# pixel columns? Compares geom_line_fast at high multipliers with M4 whose
# buckets are aligned exactly to device pixel columns (panel position from
# grid::deviceLoc).  Usage: Rscript bench/m4_alignment_diag.R [n] [ragg|cairo_noaa]
suppressPackageStartupMessages({library(ggplot2); library(ggfast)})
source(file.path("tests", "testthat", "helper-pixel.R"))
args <- commandArgs(TRUE); n <- if (length(args)) as.numeric(args[1]) else 1e6
dev <- if (length(args) >= 2) args[2] else "ragg"
open_dev <- function(f) {
  if (dev == "ragg") ragg::agg_png(f, 1600, 1000, res = 72)
  else grDevices::png(f, 1600, 1000, res = 72, type = "cairo", antialias = "none")
}
render_png <- function(p, f) { open_dev(f); print(p); grDevices::dev.off(); invisible(f) }
set.seed(42)
d <- data.frame(x = seq_len(n) / n, y = cumsum(rnorm(n)))
out <- file.path("bench", "results", "visual", paste0("align_", dev))
dir.create(out, recursive = TRUE, showWarnings = FALSE)
f_full <- file.path(out, sprintf("full_%g.png", n))
render_png(ggplot(d, aes(x, y)) + geom_line(), f_full)
# panel geometry in device px
.pr <- new.env()
makeContent.ggfast_probe2 <- function(x) {
  ll <- grid::deviceLoc(grid::unit(0, "npc"), grid::unit(0, "npc"), valueOnly = TRUE)
  ur <- grid::deviceLoc(grid::unit(1, "npc"), grid::unit(1, "npc"), valueOnly = TRUE)
  .pr$left <- ll$x * 72; .pr$right <- ur$x * 72
  x
}
registerS3method("makeContent", "ggfast_probe2", makeContent.ggfast_probe2, envir = asNamespace("grid"))
p0 <- ggplot(d[c(1, n), ], aes(x, y)) + geom_blank() + annotation_custom(grid::gTree(cl = "ggfast_probe2"))
open_dev(tempfile(fileext = ".png")); print(p0); grDevices::dev.off()
xr <- ggplot_build(ggplot(d, aes(x, y)) + geom_blank())$layout$panel_params[[1]]$x.range
s <- diff(xr) / (.pr$right - .pr$left)        # data units per device px
cat(sprintf("panel left %.3f px, right %.3f px, width %.3f px\n", .pr$left, .pr$right, .pr$right - .pr$left))
aligned_idx <- function(k) {
  # bucket edges at device pixel edges (k sub-buckets per pixel)
  px0 <- floor(.pr$left); px1 <- ceiling(.pr$right)
  lo <- xr[1] - (.pr$left - px0) * s
  hi <- lo + (px1 - px0) * s
  ggfast:::m4_grouped_raw(d$x, d$y, integer(), 1L, lo, hi, as.integer((px1 - px0) * k), numeric())
}
variants <- list(
  fast_m1 = function() ggplot(d, aes(x, y)) + geom_line_fast(multiplier = 1),
  fast_m4 = function() ggplot(d, aes(x, y)) + geom_line_fast(multiplier = 4),
  fast_m16 = function() ggplot(d, aes(x, y)) + geom_line_fast(multiplier = 16),
  fast_m64 = function() ggplot(d, aes(x, y)) + geom_line_fast(multiplier = 64),
  aligned_k1 = function() ggplot(d[aligned_idx(1), ], aes(x, y)) + geom_line(),
  aligned_k4 = function() ggplot(d[aligned_idx(4), ], aes(x, y)) + geom_line()
)
res <- do.call(rbind, lapply(names(variants), function(v) {
  p <- variants[[v]]()
  f <- file.path(out, sprintf("%s_%g.png", v, n))
  render_png(p, f)
  r <- column_extremes_agreement(f_full, f); g <- gray_mad(f_full, f)
  data.frame(device = dev, variant = v, rows = nrow(layer_data(p)), frac_0px = r$frac_0px,
             frac_1px = r$frac_1px, mad_ink = g$mad_ink)
}))
print(res, row.names = FALSE, digits = 4)
write.csv(res, file.path("bench", "results", sprintf("m4_alignment_diag_%g_%s.csv", n, dev)), row.names = FALSE)
