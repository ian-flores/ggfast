# Benchmark of geom_point_fast()'s continuous colour, set size / alpha and
# mapped size / alpha against geom_point(): continuous colour (mean per
# pixel), alpha = 0.1, size = 3 with alpha = 0.2, continuous colour with
# alpha = 0.1 and with size = 0.8 (every point in its own colour), a mapped
# continuous size with alpha = 0.1, a mapped discrete size with continuous
# colour, and a mapped continuous alpha. Shapes: shape 21 with a fill and
# alpha = 0.2, open shape 4 with alpha = 0.1, a mapped shape, a mapped
# continuous fill with shape 21, a mapped stroke, and shape 21 on
# coord_polar(). Counts per pixel on coord_flip(), coord_transform() and
# coord_polar() (a different picture from geom_point(): timed only).
#
# Usage (from the package root, after R CMD INSTALL .):
#   Rscript bench/scatter_features.R [--sizes=1e6,1e7] [--stock_max=1e6]
#     [--cells=alpha,shape_21] [--out=bench/results]
# --cells: run only these cells (default: all).
# geom_point() is timed only up to --stock_max rows (it takes 40-60 s per
# render at 1e7 rows); above that only the fast layer is timed.
#
# Render target: ragg::agg_png 1600x1000 @72dpi. Timed region: build the
# ggplot object, open the device, print(), dev.off(). Data generation is not
# timed. Each cell is run 3 times and the median reported, except stock
# cells whose first run takes over 30 s (geom_point() at 1e7 rows takes
# 40-60 s per render here): those are run once. Fidelity of each fast
# render against the stock one is reported from the last pair of renders:
# the largest and mean per-pixel difference (largest channel, 0-255) over
# the panel interior, and the share of pixels within 3 levels. For
# continuous colour the two are different pictures (mean per pixel vs the
# last point drawn, with points several pixels wide), so only the colourbar
# is compared there (identical guide data). The load average is recorded
# before and after each size, as the machine may not be idle.

suppressPackageStartupMessages({
  library(ggplot2)
  library(ggfast)
})

args <- list(sizes = "1e6,1e7", stock_max = "1e6", cells = "", out = file.path("bench", "results"))
for (a in commandArgs(TRUE)) {
  kv <- regmatches(a, regexec("^--([a-z_]+)=(.*)$", a))[[1]]
  if (length(kv) == 3) args[[kv[2]]] <- kv[3]
}
sizes <- as.numeric(strsplit(args$sizes, ",")[[1]])
stock_max <- as.numeric(args$stock_max)
dir.create(args$out, showWarnings = FALSE, recursive = TRUE)
stamp <- format(Sys.time(), "%Y%m%d-%H%M%S")

load_avg <- function() {
  u <- tryCatch(system("uptime", intern = TRUE), error = function(e) NA_character_)
  sub(".*load averages?: *", "", u)
}

render <- function(make, keep = FALSE) {
  f <- tempfile(fileext = ".png")
  t0 <- proc.time()[["elapsed"]]
  p <- make()
  ragg::agg_png(f, width = 1600, height = 1000, res = 72)
  # a discrete size gives ggplot2's "not advised" warning (in both layers)
  suppressWarnings(print(p))
  grDevices::dev.off()
  t <- proc.time()[["elapsed"]] - t0
  img <- if (keep) png::readPNG(f) else NULL
  unlink(f)
  list(t = t, p = p, img = img)
}

# Panel interior: pixels of the panel background colour, minus the outer
# ring (ragg clips points on the panel edge one by one, the image once).
panel_bg <- "#D2E6F0"
interior <- function(img) {
  rgb <- grDevices::col2rgb(panel_bg)[, 1] / 255
  m <- abs(img[, , 1] - rgb[1]) < 0.5 / 255 & abs(img[, , 2] - rgb[2]) < 0.5 / 255 &
    abs(img[, , 3] - rgb[3]) < 0.5 / 255
  r <- range(which(rowSums(m) > 0)); c <- range(which(colSums(m) > 0))
  list(rows = (r[1] + 1):(r[2] - 1), cols = (c[1] + 1):(c[2] - 1))
}
fidelity <- function(a, b) {
  ib <- interior(a)
  d <- apply(abs(a[ib$rows, ib$cols, 1:3] - b[ib$rows, ib$cols, 1:3]), 1:2, max) * 255
  c(max = max(d), mean = mean(d), within3 = mean(d <= 3))
}

make_data <- function(n) {
  set.seed(1)
  d <- data.frame(x = rnorm(n), y = rnorm(n))
  d$z <- d$x * d$y + rnorm(n, sd = 0.5)
  d$g <- factor(sample(c("a", "b", "c", "d"), n, TRUE))
  d
}

th <- theme(panel.background = element_rect(fill = panel_bg, colour = NA))
cells <- function(d) list(
  colour_continuous = list(
    stock = function() ggplot(d, aes(x, y, colour = z)) + geom_point() + th,
    fast = function() ggplot(d, aes(x, y, colour = z)) + geom_point_fast() + th),
  alpha = list(
    stock = function() ggplot(d, aes(x, y)) + geom_point(alpha = 0.1) + th,
    fast = function() ggplot(d, aes(x, y)) + geom_point_fast(alpha = 0.1) + th),
  size_alpha = list(
    stock = function() ggplot(d, aes(x, y)) + geom_point(size = 3, alpha = 0.2) + th,
    fast = function() ggplot(d, aes(x, y)) + geom_point_fast(size = 3, alpha = 0.2) + th),
  colour_alpha = list(
    stock = function() ggplot(d, aes(x, y, colour = z)) + geom_point(alpha = 0.1) + th,
    fast = function() ggplot(d, aes(x, y, colour = z)) + geom_point_fast(alpha = 0.1) + th),
  colour_size = list(
    stock = function() ggplot(d, aes(x, y, colour = z)) + geom_point(size = 0.8) + th,
    fast = function() ggplot(d, aes(x, y, colour = z)) + geom_point_fast(size = 0.8) + th),
  size_mapped = list(
    stock = function() ggplot(d, aes(x, y, size = z)) + geom_point(alpha = 0.1) + th,
    fast = function() ggplot(d, aes(x, y, size = z)) + geom_point_fast(alpha = 0.1) + th),
  size_discrete_colour = list(
    stock = function() ggplot(d, aes(x, y, size = g, colour = z)) + geom_point() + th,
    fast = function() ggplot(d, aes(x, y, size = g, colour = z)) + geom_point_fast() + th),
  alpha_mapped = list(
    stock = function() ggplot(d, aes(x, y, alpha = z)) + geom_point() + th,
    fast = function() ggplot(d, aes(x, y, alpha = z)) + geom_point_fast() + th),
  shape_21 = list(
    stock = function() ggplot(d, aes(x, y)) + geom_point(shape = 21, fill = "gold", alpha = 0.2) + th,
    fast = function() ggplot(d, aes(x, y)) + geom_point_fast(shape = 21, fill = "gold", alpha = 0.2) + th),
  shape_4 = list(
    stock = function() ggplot(d, aes(x, y)) + geom_point(shape = 4, alpha = 0.1) + th,
    fast = function() ggplot(d, aes(x, y)) + geom_point_fast(shape = 4, alpha = 0.1) + th),
  shape_mapped = list(
    stock = function() ggplot(d, aes(x, y, shape = g)) + geom_point(alpha = 0.2) + th,
    fast = function() ggplot(d, aes(x, y, shape = g)) + geom_point_fast(alpha = 0.2) + th),
  fill_mapped = list(
    stock = function() ggplot(d, aes(x, y, fill = z)) + geom_point(shape = 21, alpha = 0.3) + th,
    fast = function() ggplot(d, aes(x, y, fill = z)) + geom_point_fast(shape = 21, alpha = 0.3) + th),
  stroke_mapped = list(
    stock = function() ggplot(d, aes(x, y, stroke = abs(z))) + geom_point(shape = 1, alpha = 0.1) + th,
    fast = function() ggplot(d, aes(x, y, stroke = abs(z))) + geom_point_fast(shape = 1, alpha = 0.1) + th),
  shape_21_polar = list(
    stock = function() ggplot(d, aes(x, y)) + geom_point(shape = 21, fill = "gold", alpha = 0.2) +
      coord_polar() + th,
    fast = function() ggplot(d, aes(x, y)) + geom_point_fast(shape = 21, fill = "gold", alpha = 0.2) +
      coord_polar() + th),
  count_flip = list(
    stock = function() ggplot(d, aes(x, y)) + geom_point() + coord_flip() + th,
    fast = function() ggplot(d, aes(x, y)) + geom_point_fast() + coord_flip() + th),
  count_transform = list(
    stock = function() ggplot(d, aes(x, y)) + geom_point() + coord_transform(y = "pseudo_log") + th,
    fast = function() ggplot(d, aes(x, y)) + geom_point_fast() + coord_transform(y = "pseudo_log") + th),
  count_polar = list(
    stock = function() ggplot(d, aes(x, y)) + geom_point() + coord_polar() + th,
    fast = function() ggplot(d, aes(x, y)) + geom_point_fast() + coord_polar() + th)
)
# cells whose fast picture is not geom_point()'s: timed only (continuous
# colour compares its colourbar instead)
picture_differs <- c("colour_continuous", "count_flip", "count_transform", "count_polar")

cat("# scatter features benchmark", stamp, "\n")
cat("R", R.version.string, "| ggplot2", as.character(packageVersion("ggplot2")),
    "| ggfast", as.character(packageVersion("ggfast")),
    "| ragg", as.character(packageVersion("ragg")),
    "| threads", ggfast_threads(), "\n")
warm <- data.frame(x = 1:10, y = 1:10, z = 1:10)
invisible(render(function() ggplot(warm, aes(x, y, colour = z)) + geom_point()))
invisible(render(function() ggplot(warm, aes(x, y, colour = z)) + geom_point_fast()))
invisible(render(function() ggplot(warm, aes(x, y)) + geom_point_fast(alpha = 0.5)))

rows <- list()
for (n in sizes) {
  d <- make_data(n)
  cs <- cells(d)
  if (nzchar(args$cells)) cs <- cs[intersect(strsplit(args$cells, ",")[[1]], names(cs))]
  la_before <- load_avg()
  cat(sprintf("n = %g, load average before: %s\n", n, la_before))
  for (cell in names(cs)) {
    imgs <- list()
    res <- list()
    layers <- if (n <= stock_max) c("fast", "stock") else "fast"
    for (layer in layers) {
      r <- render(cs[[cell]][[layer]], keep = TRUE)
      times <- r$t
      reps <- if (layer == "stock" && r$t > 30) 1L else 3L
      for (i in seq_len(reps - 1L)) times <- c(times, render(cs[[cell]][[layer]])$t)
      imgs[[layer]] <- r$img
      res[[layer]] <- times
      cat(sprintf("  %-20s n=%-6g %-5s median %8.3f s  min %8.3f  max %8.3f  (%d runs)\n",
                  cell, n, layer, stats::median(times), min(times), max(times), length(times)))
    }
    no_stock <- is.null(imgs$stock)
    fid <- if (cell %in% picture_differs || no_stock) c(max = NA, mean = NA, within3 = NA) else
      fidelity(imgs$stock, imgs$fast)
    same_guide <- if (cell == "colour_continuous" && !no_stock) {
      identical(get_guide_data(cs[[cell]]$stock(), "colour"),
                get_guide_data(cs[[cell]]$fast(), "colour"))
    } else NA
    ratio <- if (no_stock) NA_real_ else stats::median(res$stock) / stats::median(res$fast)
    if (!no_stock) {
      cat(sprintf("  %-20s n=%-6g speedup %.0fx%s\n", cell, n, ratio,
                  if (cell == "colour_continuous") sprintf("  same colourbar %s", same_guide) else
                    if (cell %in% picture_differs) "  (count image: timed only)" else
                    sprintf("  pixels: max diff %.0f, mean %.3f, within 3: %.4f",
                            fid[["max"]], fid[["mean"]], fid[["within3"]])))
    }
    for (layer in layers) {
      times <- res[[layer]]
      rows[[length(rows) + 1L]] <- data.frame(
        cell = cell, layer = layer, n = n, runs = length(times),
        median_s = stats::median(times), min_s = min(times), max_s = max(times),
        speedup = if (layer == "fast") ratio else NA_real_,
        px_max_diff = fid[["max"]], px_mean_diff = fid[["mean"]],
        px_within3 = fid[["within3"]], same_colourbar = same_guide,
        load_before = la_before, load_after = NA_character_)
    }
    rm(imgs); invisible(gc())
  }
  la_after <- load_avg()
  for (i in seq_along(rows)) if (rows[[i]]$n == n) rows[[i]]$load_after <- la_after
  cat(sprintf("n = %g, load average after: %s\n", n, la_after))
  rm(d, cs); invisible(gc())
}

out <- do.call(rbind, rows)
f <- file.path(args$out, paste0("scatter_features_", stamp, ".csv"))
utils::write.csv(out, f, row.names = FALSE)
cat("wrote", f, "\n")
