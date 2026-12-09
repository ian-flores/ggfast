# Benchmark of geom_path_fast() on dense and smooth paths: a 2D random walk
# (dense: the row-reduction kernel keeps most rows, so the layer draws an
# image) and a smooth spiral with a little noise (the kernel keeps few rows,
# so the layer draws them), against geom_path().
#
# Usage (from the package root, after R CMD INSTALL .):
#   Rscript bench/path_dense.R [--sizes=1e6,1e7] [--stock_max=1e6] [--out=bench/results]
#
# Render target: ragg::agg_png 1600x1000 @72dpi. Timed region: build the
# ggplot object, open the device, print(), dev.off(). Data generation is not
# timed. Layers: "fast" (default, raster = NA: image or rows chosen per
# build), "fast_rows" (raster = FALSE: the row-reduction kernel only, the
# behaviour before the image mode) and "stock" (geom_path(), only at sizes up
# to --stock_max). The layers of a cell are timed in turn (see
# bench/timing.R: one warm-up each, then interleaved runs; the minimum is
# the headline). At sizes where stock runs, the fast PNG (warm-up run) is
# compared with the stock PNG (max
# difference over all channels, 0-255, and the share of differing pixels).

suppressPackageStartupMessages({
  library(ggplot2)
  library(ggfast)
})
source(file.path("bench", "timing.R"))

args <- list(sizes = "1e6,1e7", stock_max = "1e6", out = file.path("bench", "results"))
for (a in commandArgs(TRUE)) {
  kv <- regmatches(a, regexec("^--([a-z_]+)=(.*)$", a))[[1]]
  if (length(kv) == 3) args[[kv[2]]] <- kv[3]
}
sizes <- as.numeric(strsplit(args$sizes, ",")[[1]])
stock_max <- as.numeric(args$stock_max)
dir.create(args$out, showWarnings = FALSE, recursive = TRUE)
stamp <- format(Sys.time(), "%Y%m%d-%H%M%S")
start_uptime <- bench_uptime()

render <- function(make, keep = FALSE) {
  f <- tempfile(fileext = ".png")
  t0 <- proc.time()[["elapsed"]]
  p <- make()
  ragg::agg_png(f, width = 1600, height = 1000, res = 72)
  print(p)
  grDevices::dev.off()
  t <- proc.time()[["elapsed"]] - t0
  img <- if (keep) png::readPNG(f) * 255 else NULL
  unlink(f)
  list(t = t, p = p, img = img)
}

# The same draws as bench/line_family.R (same seed and order), so its
# geom_path() timings at sizes not run here are for the same data.
make_data <- function(n) {
  set.seed(1)
  walk <- cumsum(rnorm(n))
  m <- n / 4
  t <- seq(0, 6 * pi, length.out = n)
  invisible(abs(cumsum(rnorm(n, sd = 0.3)))); invisible(rnorm(n, sd = 3))
  for (k in 1:4) invisible(rnorm(m))
  spiral <- data.frame(x = sin(t) * (1 + t / 20) + rnorm(n, sd = 1e-4),
                       y = cos(1.5 * t) * (1 + t / 30) + rnorm(n, sd = 1e-4))
  walk2 <- data.frame(x = cumsum(rnorm(n)), y = cumsum(rnorm(n)))
  list(walk = walk2, spiral = spiral)
}

cells <- function(d) list(
  path_walk = list(stock = function() ggplot(d$walk, aes(x, y)) + geom_path(),
                   fast = function() ggplot(d$walk, aes(x, y)) + geom_path_fast(),
                   fast_rows = function() ggplot(d$walk, aes(x, y)) + geom_path_fast(raster = FALSE)),
  path_spiral = list(stock = function() ggplot(d$spiral, aes(x, y)) + geom_path(),
                     fast = function() ggplot(d$spiral, aes(x, y)) + geom_path_fast(),
                     fast_rows = function() ggplot(d$spiral, aes(x, y)) + geom_path_fast(raster = FALSE))
)

load_avg <- function() {
  la <- tryCatch(system("uptime", intern = TRUE), error = function(e) "")
  sub(".*load averages?: *", "", la)
}

cat("# path_dense benchmark", stamp, "\n")
cat("R", R.version.string, "| ggplot2", as.character(packageVersion("ggplot2")),
    "| ggfast", as.character(packageVersion("ggfast")),
    "| ragg", as.character(packageVersion("ragg")), "\n")
cat("load average at start:", load_avg(), "\n")
invisible(render(function() ggplot(data.frame(x = 1:10, y = 1:10), aes(x, y)) + geom_path()))

rows <- list()
for (n in sizes) {
  d <- make_data(n)
  cs <- cells(d)
  for (cell in names(cs)) {
    layers <- if (n > stock_max) c("fast", "fast_rows") else c("stock", "fast", "fast_rows")
    arms <- lapply(setNames(layers, layers), function(layer)
      function(first) render(cs[[cell]][[layer]], keep = first && n <= stock_max))
    tm <- interleave(arms)
    ref <- tm$first$stock$img
    for (layer in layers) {
      times <- tm$times[[layer]]
      r <- tm$first[[layer]]
      lr <- if (layer != "stock") r$p@layers[[1]]$last_reduction else NULL
      maxdiff <- NA_real_; fracdiff <- NA_real_
      if (layer != "stock" && !is.null(ref)) {
        dd <- abs(ref - r$img)
        maxdiff <- max(dd)
        fracdiff <- mean(apply(dd > 0, c(1, 2), any))
      }
      rows[[length(rows) + 1L]] <- data.frame(
        cell = cell, layer = layer, n = n, time_cols(times),
        mode = lr$mode %||% NA_character_,
        rows_drawn = lr$n_out %||% NA_integer_,
        kernel_rows = lr$n_kernel %||% lr$n_out %||% NA_integer_,
        max_diff_vs_stock = maxdiff, frac_px_diff_vs_stock = fracdiff,
        load = load_avg())
      cat(sprintf("  %-12s n=%-6g %-9s min %8.3f s  median %8.3f  max %8.3f  (%d runs)%s%s\n",
                  cell, n, layer, min(times), stats::median(times), max(times), length(times),
                  if (is.null(lr)) "" else sprintf("  mode %s, rows to ggplot2 %d, kernel rows %d",
                                                   lr$mode, lr$n_out, lr$n_kernel %||% lr$n_out),
                  if (is.na(maxdiff)) "" else sprintf("  vs stock: max diff %g, %.5f of pixels differ",
                                                      maxdiff, fracdiff)))
    }
    rm(tm, ref); invisible(gc())
  }
  rm(d, cs); invisible(gc())
}
cat("load average at end:", load_avg(), "\n")

out <- do.call(rbind, rows)
f <- file.path(args$out, paste0("path_dense_", stamp, ".csv"))
utils::write.csv(out, f, row.names = FALSE)
write_conditions(sub("[.]csv$", "", f), start_uptime)
cat("wrote", f, "\n")
