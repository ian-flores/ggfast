# Before/after: colour-mode blending in sRGB vs linear light, overlapping
# groups. Writes bench/results/visual/blend_srgb_vs_linear.png (side by side)
# Usage: Rscript bench/visual_blend.R
suppressPackageStartupMessages({library(ggplot2); library(ggfast)})
set.seed(5); n <- 1e6
g <- sample(c("red", "green", "blue"), n, TRUE)
cx <- c(red = 0, green = 1.2, blue = 0.6)[g]; cy <- c(red = 0, green = 0, blue = 1)[g]
d <- data.frame(x = rnorm(n, cx, 0.7), y = rnorm(n, cy, 0.7), grp = factor(g, c("red", "green", "blue")))
pal <- scale_colour_manual(values = c(red = "#E41A1C", green = "#4DAF4A", blue = "#377EB8"))
out <- file.path("bench", "results", "visual"); dir.create(out, recursive = TRUE, showWarnings = FALSE)
files <- character()
for (bl in c("srgb", "linear")) {
  f <- file.path(out, sprintf("blend_%s.png", bl)); files[bl] <- f
  ragg::agg_png(f, 900, 700, res = 72)
  print(ggplot(d, aes(x, y, colour = grp)) + geom_point_fast(blend = bl) + pal +
          labs(title = sprintf("blend = \"%s\"", bl)) + theme_minimal())
  dev.off()
}
a <- png::readPNG(files["srgb"]); b <- png::readPNG(files["linear"])
gap <- array(1, c(dim(a)[1], 20, dim(a)[3]))
png::writePNG(abind <- {x <- array(0, c(dim(a)[1], 2 * dim(a)[2] + 20, dim(a)[3]));
  x[, seq_len(dim(a)[2]), ] <- a; x[, dim(a)[2] + 1:20, ] <- 1; x[, dim(a)[2] + 20 + seq_len(dim(b)[2]), ] <- b; x},
  file.path(out, "blend_srgb_vs_linear.png"))
cat(file.path(out, "blend_srgb_vs_linear.png"), "\n")
