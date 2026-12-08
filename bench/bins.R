# Benchmark of the binned and count layers against their ggplot2
# counterparts: geom_histogram() (one group, and three stacked groups),
# geom_freqpoly() (three groups), geom_bin_2d(), geom_hex(), geom_bar()
# (a discrete x with 5 levels, alone and dodged by a 3-level fill; a
# continuous x rounded to 3 decimals, about 8,000 distinct values at 1e7
# rows) and geom_count() (x and y rounded to 1 decimal).
#
# Usage (from the package root, after R CMD INSTALL .):
#   Rscript bench/bins.R [--sizes=1e6,1e7] [--out=bench/results] [--cells=freqpoly,hex]
#
# Render target: ragg::agg_png 1600x1000 @72dpi. Timed region: build the
# ggplot object, open the device, print(), dev.off(). Data generation is not
# timed. Each cell is run 3 times and the median reported; a stock cell
# whose first run takes over 300 s is not repeated and not run at the next
# size. Before the runs, the fast and stock layer data are compared with
# identical() (no weights here, so they must be identical). The load
# average is recorded before and after each size, as the machine may not be
# idle.

suppressPackageStartupMessages({
  library(ggplot2)
  library(ggfast)
})

args <- list(sizes = "1e6,1e7", out = file.path("bench", "results"), cells = "")
for (a in commandArgs(TRUE)) {
  kv <- regmatches(a, regexec("^--([a-z_]+)=(.*)$", a))[[1]]
  if (length(kv) == 3) args[[kv[2]]] <- kv[3]
}
sizes <- as.numeric(strsplit(args$sizes, ",")[[1]])
dir.create(args$out, showWarnings = FALSE, recursive = TRUE)
stamp <- format(Sys.time(), "%Y%m%d-%H%M%S")

load_avg <- function() {
  u <- tryCatch(system("uptime", intern = TRUE), error = function(e) NA_character_)
  sub(".*load averages?: *", "", u)
}

render <- function(make) {
  f <- tempfile(fileext = ".png")
  on.exit(unlink(f))
  t0 <- proc.time()[["elapsed"]]
  p <- make()
  ragg::agg_png(f, width = 1600, height = 1000, res = 72)
  print(p)
  grDevices::dev.off()
  list(t = proc.time()[["elapsed"]] - t0, p = p)
}

make_data <- function(n) {
  set.seed(1)
  d <- data.frame(x = rnorm(n), y = rnorm(n) + rnorm(n)^2 / 4,
                  g = sample(c("a", "b", "c"), n, TRUE))
  d$k <- sample(c("v", "w", "x", "y", "z"), n, TRUE)
  d$xr <- round(d$x, 3)
  d$xc <- round(d$x, 1)
  d$yc <- round(d$y, 1)
  d
}

cells <- function(d) list(
  histogram = list(
    stock = function() ggplot(d, aes(x)) + geom_histogram(bins = 100),
    fast = function() ggplot(d, aes(x)) + geom_histogram_fast(bins = 100)),
  histogram_fill = list(
    stock = function() ggplot(d, aes(x, fill = g)) + geom_histogram(bins = 100),
    fast = function() ggplot(d, aes(x, fill = g)) + geom_histogram_fast(bins = 100)),
  freqpoly = list(
    stock = function() ggplot(d, aes(x, colour = g)) + geom_freqpoly(bins = 100),
    fast = function() ggplot(d, aes(x, colour = g)) + geom_freqpoly_fast(bins = 100)),
  bin_2d = list(
    stock = function() ggplot(d, aes(x, y)) + geom_bin_2d(bins = 100),
    fast = function() ggplot(d, aes(x, y)) + geom_bin_2d_fast(bins = 100)),
  hex = list(
    stock = function() ggplot(d, aes(x, y)) + geom_hex(bins = 60),
    fast = function() ggplot(d, aes(x, y)) + geom_hex_fast(bins = 60)),
  bar = list(
    stock = function() ggplot(d, aes(k)) + geom_bar(),
    fast = function() ggplot(d, aes(k)) + geom_bar_fast()),
  bar_fill = list(
    stock = function() ggplot(d, aes(k, fill = g)) + geom_bar(position = "dodge"),
    fast = function() ggplot(d, aes(k, fill = g)) + geom_bar_fast(position = "dodge")),
  bar_continuous = list(
    stock = function() ggplot(d, aes(xr)) + geom_bar(),
    fast = function() ggplot(d, aes(xr)) + geom_bar_fast()),
  count = list(
    stock = function() ggplot(d, aes(xc, yc)) + geom_count(),
    fast = function() ggplot(d, aes(xc, yc)) + geom_count_fast())
)

cat("# binned layers benchmark", stamp, "\n")
cat("R", R.version.string, "| ggplot2", as.character(packageVersion("ggplot2")),
    "| ggfast", as.character(packageVersion("ggfast")),
    "| hexbin", as.character(packageVersion("hexbin")),
    "| ragg", as.character(packageVersion("ragg")),
    "| threads", ggfast_threads(), "\n")
invisible(render(function() ggplot(data.frame(x = 1:10), aes(x)) + geom_histogram(bins = 3)))
invisible(render(function() ggplot(data.frame(x = 1:10), aes(x)) + geom_histogram_fast(bins = 3)))

rows <- list()
too_slow <- character()
for (n in sizes) {
  d <- make_data(n)
  cs <- cells(d)
  if (nzchar(args$cells)) cs <- cs[intersect(names(cs), strsplit(args$cells, ",")[[1]])]
  la_before <- load_avg()
  cat(sprintf("n = %g, load average before: %s\n", n, la_before))
  for (cell in names(cs)) {
    same <- identical(layer_data(cs[[cell]]$stock()), layer_data(cs[[cell]]$fast()))
    for (layer in c("fast", "stock")) {
      if (layer == "stock" && cell %in% too_slow) {
        cat(sprintf("  %-15s n=%-6g %-5s skipped: over 300 s at a smaller size\n", cell, n, layer))
        next
      }
      r <- render(cs[[cell]][[layer]])
      times <- r$t
      reps <- if (layer == "stock" && r$t > 300) 1L else 3L
      if (layer == "stock" && r$t > 300) too_slow <- c(too_slow, cell)
      for (i in seq_len(reps - 1L)) times <- c(times, render(cs[[cell]][[layer]])$t)
      path <- if (layer == "fast") ggfast:::bins_last_build(r$p@layers[[1]]) else NULL
      rows[[length(rows) + 1L]] <- data.frame(
        cell = cell, layer = layer, n = n, runs = length(times),
        median_s = stats::median(times), min_s = min(times), max_s = max(times),
        rows_to_ggplot2 = if (is.null(path)) n else path$n_out,
        same_layer_data = same, load_before = la_before, load_after = NA_character_)
      cat(sprintf("  %-15s n=%-6g %-5s median %8.3f s  min %8.3f  max %8.3f  (%d runs)%s\n",
                  cell, n, layer, stats::median(times), min(times), max(times), length(times),
                  if (is.null(path)) "" else sprintf("  rows to ggplot2 %d, same layer data %s",
                                                     path$n_out, same)))
    }
  }
  la_after <- load_avg()
  for (i in seq_along(rows)) if (rows[[i]]$n == n) rows[[i]]$load_after <- la_after
  cat(sprintf("n = %g, load average after: %s\n", n, la_after))
  rm(d, cs); invisible(gc())
}

out <- do.call(rbind, rows)
f <- file.path(args$out, paste0("bins_", stamp, ".csv"))
utils::write.csv(out, f, row.names = FALSE)
cat("wrote", f, "\n")
