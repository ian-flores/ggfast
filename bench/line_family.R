# Benchmark of the line-family layers against their ggplot2 counterparts:
# geom_step(), geom_ribbon(), geom_area() (one area and a 4-group stack)
# and geom_path() (a smooth spiral and a 2D random walk).
#
# Usage (from the package root, after R CMD INSTALL .):
#   Rscript bench/line_family.R [--sizes=1e6,1e7] [--out=bench/results]
#
# Render target: ragg::agg_png 1600x1000 @72dpi. Timed region: build the
# ggplot object, open the device, print(), dev.off(). Data generation is not
# timed. The two layers of a cell are timed in turn (see bench/timing.R: one
# warm-up each, then interleaved runs; the minimum is the headline). The
# stacked area is not
# drawn by stock geom_area() at 1e7: ggplot2 stacks one x position at a time
# (about 68 s at 1e6 rows) and stat_align() triples the positions, so it
# would take over ten minutes and about 30 million intermediate rows.

suppressPackageStartupMessages({
  library(ggplot2)
  library(ggfast)
})
source(file.path("bench", "timing.R"))

args <- list(sizes = "1e6,1e7", out = file.path("bench", "results"))
for (a in commandArgs(TRUE)) {
  kv <- regmatches(a, regexec("^--([a-z_]+)=(.*)$", a))[[1]]
  if (length(kv) == 3) args[[kv[2]]] <- kv[3]
}
sizes <- as.numeric(strsplit(args$sizes, ",")[[1]])
dir.create(args$out, showWarnings = FALSE, recursive = TRUE)
stamp <- format(Sys.time(), "%Y%m%d-%H%M%S")
start_uptime <- bench_uptime()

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
  walk <- cumsum(rnorm(n))
  m <- n / 4
  t <- seq(0, 6 * pi, length.out = n)
  list(
    walk = data.frame(x = seq_len(n), y = walk),
    band = data.frame(x = seq_len(n), lo = walk - 20 - abs(cumsum(rnorm(n, sd = 0.3))),
                      hi = walk + 20 + abs(rnorm(n, sd = 3))),
    area = data.frame(x = seq_len(n), y = abs(walk)),
    stack = data.frame(x = rep(seq_len(m), 4), g = rep(c("a", "b", "c", "d"), each = m),
                       y = abs(c(cumsum(rnorm(m)), cumsum(rnorm(m)), cumsum(rnorm(m)),
                                 cumsum(rnorm(m))))),
    spiral = data.frame(x = sin(t) * (1 + t / 20) + rnorm(n, sd = 1e-4),
                        y = cos(1.5 * t) * (1 + t / 30) + rnorm(n, sd = 1e-4)),
    rwalk = data.frame(x = cumsum(rnorm(n)), y = cumsum(rnorm(n)))
  )
}

cells <- function(d) list(
  step = list(stock = function() ggplot(d$walk, aes(x, y)) + geom_step(),
              fast = function() ggplot(d$walk, aes(x, y)) + geom_step_fast()),
  ribbon = list(stock = function() ggplot(d$band, aes(x, ymin = lo, ymax = hi)) + geom_ribbon(),
                fast = function() ggplot(d$band, aes(x, ymin = lo, ymax = hi)) + geom_ribbon_fast()),
  area = list(stock = function() ggplot(d$area, aes(x, y)) + geom_area(),
              fast = function() ggplot(d$area, aes(x, y)) + geom_area_fast()),
  area_stack = list(stock = function() ggplot(d$stack, aes(x, y, fill = g)) + geom_area(),
                    fast = function() ggplot(d$stack, aes(x, y, fill = g)) + geom_area_fast()),
  path_spiral = list(stock = function() ggplot(d$spiral, aes(x, y)) + geom_path(),
                     fast = function() ggplot(d$spiral, aes(x, y)) + geom_path_fast()),
  path_walk = list(stock = function() ggplot(d$rwalk, aes(x, y)) + geom_path(),
                   fast = function() ggplot(d$rwalk, aes(x, y)) + geom_path_fast())
)

cat("# line-family benchmark", stamp, "\n")
cat("R", R.version.string, "| ggplot2", as.character(packageVersion("ggplot2")),
    "| ggfast", as.character(packageVersion("ggfast")),
    "| ragg", as.character(packageVersion("ragg")), "\n")
invisible(render(function() ggplot(data.frame(x = 1:10, y = 1:10), aes(x, y)) + geom_step()))

rows <- list()
for (n in sizes) {
  d <- make_data(n)
  cs <- cells(d)
  for (cell in names(cs)) {
    layers <- c("fast", "stock")
    if (cell == "area_stack" && n >= 1e7) {
      cat(sprintf("  %-12s n=%-6g stock skipped (see header)\n", cell, n))
      layers <- "fast"
    }
    arms <- lapply(setNames(layers, layers), function(layer)
      function(first) render(cs[[cell]][[layer]]))
    tm <- interleave(arms)
    for (layer in layers) {
      times <- tm$times[[layer]]
      kept <- if (layer == "fast") tm$first$fast$p@layers[[1]]$last_reduction$n_out %||% NA_integer_ else NA_integer_
      rows[[length(rows) + 1L]] <- data.frame(
        cell = cell, layer = layer, n = n, time_cols(times), rows_drawn = kept,
        load = bench_load())
      cat(sprintf("  %-12s n=%-6g %-5s min %8.3f s  median %8.3f  max %8.3f  (%d runs)%s\n",
                  cell, n, layer, min(times), stats::median(times), max(times), length(times),
                  if (is.na(kept)) "" else sprintf("  rows drawn %d", kept)))
    }
  }
  rm(d, cs); invisible(gc())
}

out <- do.call(rbind, rows)
f <- file.path(args$out, paste0("line_family_", stamp, ".csv"))
utils::write.csv(out, f, row.names = FALSE)
write_conditions(sub("[.]csv$", "", f), start_uptime)
cat("wrote", f, "\n")
