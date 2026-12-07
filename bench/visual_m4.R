# Part 3: M4 visual difference, full geom_line vs geom_line_fast().
# Usage (package root, after R CMD INSTALL .):
#   Rscript bench/visual_m4.R [sizes=1e6,1e7] [multipliers=1,2,4]
# Writes bench/results/visual_m4.csv and PNGs into bench/results/visual/.
suppressPackageStartupMessages({library(ggplot2); library(ggfast)})
source(file.path("tests", "testthat", "helper-pixel.R"))
args <- commandArgs(TRUE)
sizes <- if (length(args) >= 1) as.numeric(strsplit(args[1], ",")[[1]]) else c(1e6, 1e7)
mults <- if (length(args) >= 2) as.numeric(strsplit(args[2], ",")[[1]]) else c(1, 2, 4)
W <- 1600L; H <- 1000L
vis <- file.path("bench", "results", "visual")
dir.create(vis, recursive = TRUE, showWarnings = FALSE)

time_render <- function(p, file, reps) {
  ts <- numeric(reps)
  for (k in seq_len(reps)) {
    gc(FALSE)
    t0 <- proc.time()[["elapsed"]]
    ragg::agg_png(file, width = W, height = H, res = 72)
    print(p)
    grDevices::dev.off()
    ts[k] <- proc.time()[["elapsed"]] - t0
  }
  ts
}

rows <- list()
for (n in sizes) {
  set.seed(42)
  d <- data.frame(x = seq_len(n) / n, y = cumsum(rnorm(n)))
  f_full <- file.path(vis, sprintf("full_%g.png", n))
  t_full <- time_render(ggplot(d, aes(x, y)) + geom_line(), f_full, if (n >= 1e7) 1 else 3)
  rows[[length(rows) + 1]] <- data.frame(
    n = n, variant = "full geom_line", multiplier = NA, rows_drawn = n,
    cols_ink = NA, frac_cols_0px = NA, frac_cols_1px = NA, max_col_px = NA,
    mad_all = 0, mad_ink = 0, frac_anydiff = 0,
    t_median = median(t_full), t_min = min(t_full), t_max = max(t_full), reps = length(t_full))
  for (m in mults) {
    p <- ggplot(d, aes(x, y)) + geom_line_fast(multiplier = m)
    f <- file.path(vis, sprintf("m4x%g_%g.png", m, n))
    ts <- time_render(p, f, 3)
    ce <- column_extremes_agreement(f_full, f)
    gm <- gray_mad(f_full, f)
    pd <- pixel_diff(f_full, f)
    rows[[length(rows) + 1]] <- data.frame(
      n = n, variant = "geom_line_fast", multiplier = m,
      rows_drawn = nrow(layer_data(p)),
      cols_ink = ce$n_cols, frac_cols_0px = ce$frac_0px, frac_cols_1px = ce$frac_1px,
      max_col_px = ce$max_px, mad_all = gm$mad_all, mad_ink = gm$mad_ink,
      frac_anydiff = pd$frac_diff_all,
      t_median = median(ts), t_min = min(ts), t_max = max(ts), reps = length(ts))
    cat(sprintf("n=%g m=%g done\n", n, m))
  }
  rm(d); invisible(gc(FALSE))
}
res <- do.call(rbind, rows)
print(res, row.names = FALSE, digits = 4)
write.csv(res, file.path("bench", "results", "visual_m4.csv"), row.names = FALSE)

# ---- PNGs for eyeballing (1e6 points) ---------------------------------------
n_vis <- sizes[1]
rd <- function(m) png::readPNG(file.path(vis, if (is.na(m)) sprintf("full_%g.png", n_vis)
                                         else sprintf("m4x%g_%g.png", m, n_vis)))[, , 1:3]
full <- rd(NA)
compose <- function(file, imgs, labels, ncol, width, height) {
  ragg::agg_png(file, width = width, height = height, res = 72, background = "white")
  nrow <- ceiling(length(imgs) / ncol)
  grid::grid.newpage()
  lay <- grid::grid.layout(nrow * 2, ncol, heights = rep(grid::unit.c(grid::unit(24, "points"), grid::unit(1, "null")), nrow))
  grid::pushViewport(grid::viewport(layout = lay))
  for (i in seq_along(imgs)) {
    r <- (i - 1) %/% ncol; c <- (i - 1) %% ncol + 1
    grid::grid.text(labels[i], gp = grid::gpar(fontsize = 16),
                    vp = grid::viewport(layout.pos.row = 2 * r + 1, layout.pos.col = c))
    grid::grid.raster(imgs[[i]], interpolate = FALSE,
                      vp = grid::viewport(layout.pos.row = 2 * r + 2, layout.pos.col = c))
  }
  grDevices::dev.off()
}
# side by side, each image downsampled 2x (box filter) to fit 2000 px
half <- function(img) {
  h <- dim(img)[1] %/% 2; w <- dim(img)[2] %/% 2
  out <- array(0, c(h, w, 3))
  for (k in 1:3) {
    m <- img[1:(2 * h), 1:(2 * w), k]
    out[, , k] <- (m[c(TRUE, FALSE), c(TRUE, FALSE)] + m[c(FALSE, TRUE), c(TRUE, FALSE)] +
                   m[c(TRUE, FALSE), c(FALSE, TRUE)] + m[c(FALSE, TRUE), c(FALSE, TRUE)]) / 4
  }
  out
}
for (m in c(1, 4)) {
  compose(file.path(vis, sprintf("side_by_side_full_vs_m4x%g_%g.png", m, n_vis)),
          list(half(full), half(rd(m))),
          c(sprintf("full geom_line (%g rows), 2x box-downsampled", n_vis),
            sprintf("geom_line_fast multiplier %g, 2x box-downsampled", m)),
          ncol = 2, width = 1640, height = 560)
}
# densest 300x200 crop (most ink pixels in the full render)
g <- gray255(png::readPNG(file.path(vis, sprintf("full_%g.png", n_vis)))) < 128
best <- c(1, 1); bestv <- -1
for (r0 in seq(1, nrow(g) - 200, by = 20)) for (c0 in seq(1, ncol(g) - 300, by = 20)) {
  v <- sum(g[r0:(r0 + 199), c0:(c0 + 299)])
  if (v > bestv) { bestv <- v; best <- c(r0, c0) }
}
rr <- best[1]:(best[1] + 199); cc <- best[2]:(best[2] + 299)
zoom <- function(img) img[rep(rr, each = 4), rep(cc, each = 4), , drop = FALSE]
compose(file.path(vis, sprintf("crop_zoom4x_full_m4x1_m4x4_%g.png", n_vis)),
        list(zoom(full), zoom(rd(1)), zoom(rd(4))),
        c(sprintf("full, rows %d-%d cols %d-%d, 4x nearest", min(rr), max(rr), min(cc), max(cc)),
          "geom_line_fast x1", "geom_line_fast x4"),
        ncol = 1, width = 1240, height = 2500)
# amplified diff: |gray(full) - gray(m4)| * 8, white = no difference
for (m in c(1, 4)) {
  d <- abs(gray255(full) - gray255(rd(m))) * 8 / 255
  d[d > 1] <- 1
  png::writePNG(1 - d, file.path(vis, sprintf("diff_amplified8x_full_vs_m4x%g_%g.png", m, n_vis)))
}
cat("crop origin (row, col):", best, "\n")
print(list.files(vis, full.names = TRUE))
