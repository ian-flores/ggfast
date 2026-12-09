# Benchmark of the density layers against their ggplot2 counterparts:
# geom_density() (one group, and three stacked groups),
# geom_density_2d() and geom_density_2d_filled().
#
# Usage (from the package root, after R CMD INSTALL .):
#   Rscript bench/density.R [--sizes=1e6,1e7] [--out=bench/results] [--cells=density,density_2d]
#
# Render target: ragg::agg_png 1600x1000 @72dpi. Timed region: build the
# ggplot object, open the device, print(), dev.off(). Data generation is not
# timed. Each cell's two layers are timed in turn (see bench/timing.R: one
# warm-up each, then interleaved runs; the minimum is the headline); a stock
# cell whose warm-up takes over 300 s is not run at the next size. The stock 2D layers are run at 1e6 rows only: MASS::kde2d() holds
# two n x 100 matrices, 16 GB at 1e7 rows. Before the runs, the fast and
# stock layer data are compared: max_rel_diff is the largest difference
# over the numeric columns, relative to each column's largest absolute
# value (ggfast:::dens_close() accepts 1e-9). The load average is recorded
# before and after each size, as the machine may not be idle.

suppressPackageStartupMessages({
  library(ggplot2)
  library(ggfast)
})
source(file.path("bench", "timing.R"))

args <- list(sizes = "1e6,1e7", out = file.path("bench", "results"), cells = "")
for (a in commandArgs(TRUE)) {
  kv <- regmatches(a, regexec("^--([a-z_]+)=(.*)$", a))[[1]]
  if (length(kv) == 3) args[[kv[2]]] <- kv[3]
}
sizes <- as.numeric(strsplit(args$sizes, ",")[[1]])
dir.create(args$out, showWarnings = FALSE, recursive = TRUE)
stamp <- format(Sys.time(), "%Y%m%d-%H%M%S")
start_uptime <- bench_uptime()
stock_max <- c(density_2d = 1e6, density_2d_filled = 1e6)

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

max_rel <- function(a, b) {
  if (!identical(dim(a), dim(b)) || !identical(names(a), names(b))) return(NA_real_)
  r <- 0
  for (nm in names(a)) {
    if (!is.double(a[[nm]])) next
    s <- max(abs(a[[nm]]), na.rm = TRUE)
    if (s > 0) r <- max(r, max(abs(a[[nm]] - b[[nm]]), na.rm = TRUE) / s)
  }
  r
}

make_data <- function(n) {
  set.seed(1)
  data.frame(x = rnorm(n), y = rnorm(n) + rnorm(n)^2 / 4,
             g = sample(c("a", "b", "c"), n, TRUE))
}

cells <- function(d) list(
  density = list(
    stock = function() ggplot(d, aes(x)) + geom_density(),
    fast = function() ggplot(d, aes(x)) + geom_density_fast()),
  density_stack = list(
    stock = function() ggplot(d, aes(x, fill = g)) + geom_density(position = "stack"),
    fast = function() ggplot(d, aes(x, fill = g)) + geom_density_fast(position = "stack")),
  density_2d = list(
    stock = function() ggplot(d, aes(x, y)) + geom_density_2d(),
    fast = function() ggplot(d, aes(x, y)) + geom_density_2d_fast()),
  density_2d_filled = list(
    stock = function() ggplot(d, aes(x, y)) + geom_density_2d_filled(),
    fast = function() ggplot(d, aes(x, y)) + geom_density_2d_filled_fast())
)

cat("# density layers benchmark", stamp, "\n")
cat("R", R.version.string, "| ggplot2", as.character(packageVersion("ggplot2")),
    "| ggfast", as.character(packageVersion("ggfast")),
    "| MASS", as.character(packageVersion("MASS")),
    "| ragg", as.character(packageVersion("ragg")),
    "| threads", ggfast_threads(), "\n")
invisible(render(function() ggplot(data.frame(x = 1:10), aes(x)) + geom_density()))
invisible(render(function() ggplot(data.frame(x = 1:10), aes(x)) + geom_density_fast()))

rows <- list()
too_slow <- character()
for (n in sizes) {
  d <- make_data(n)
  cs <- cells(d)
  if (nzchar(args$cells)) cs <- cs[intersect(names(cs), strsplit(args$cells, ",")[[1]])]
  la_before <- load_avg()
  cat(sprintf("n = %g, load average before: %s\n", n, la_before))
  for (cell in names(cs)) {
    run_stock <- !(cell %in% too_slow) && n <= (if (is.na(stock_max[cell])) Inf else stock_max[cell])
    diff <- if (run_stock) {
      max_rel(suppressWarnings(layer_data(cs[[cell]]$stock())),
              suppressWarnings(layer_data(cs[[cell]]$fast())))
    } else {
      NA_real_
    }
    layers <- if (run_stock) c("fast", "stock") else "fast"
    if (!run_stock) {
      cat(sprintf("  %-18s n=%-6g stock skipped: %s\n", cell, n,
                  if (cell %in% too_slow) "over 300 s at a smaller size"
                  else "kde2d's matrices too large at this size"))
    }
    arms <- lapply(setNames(layers, layers), function(layer)
      function(first) render(cs[[cell]][[layer]]))
    tm <- interleave(arms)
    if (run_stock && tm$warm_s[["stock"]] > 300) too_slow <- c(too_slow, cell)
    for (layer in layers) {
      times <- tm$times[[layer]]
      path <- if (layer == "fast") ggfast:::bins_last_build(tm$first$fast$p@layers[[1]]) else NULL
      rows[[length(rows) + 1L]] <- data.frame(
        cell = cell, layer = layer, n = n, time_cols(times),
        rows_to_ggplot2 = if (is.null(path)) n else path$n_out,
        max_rel_diff = diff, load_before = la_before, load_after = NA_character_)
      cat(sprintf("  %-18s n=%-6g %-5s min %8.3f s  median %8.3f  max %8.3f  (%d runs)%s\n",
                  cell, n, layer, min(times), stats::median(times), max(times), length(times),
                  if (is.null(path)) "" else sprintf("  rows to ggplot2 %d, max rel diff %.2g",
                                                     path$n_out, diff)))
    }
  }
  la_after <- load_avg()
  for (i in seq_along(rows)) if (rows[[i]]$n == n) rows[[i]]$load_after <- la_after
  cat(sprintf("n = %g, load average after: %s\n", n, la_after))
  rm(d, cs); invisible(gc())
}

out <- do.call(rbind, rows)
f <- file.path(args$out, paste0("density_", stamp, ".csv"))
utils::write.csv(out, f, row.names = FALSE)
write_conditions(sub("[.]csv$", "", f), start_uptime)
cat("wrote", f, "\n")
