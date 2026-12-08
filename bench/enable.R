# Benchmark of ggfast_enable(): plain geom_line() / geom_point() with the
# switch off and on, plus the switch's overhead on a small plot.
#
# Usage (from the package root, after R CMD INSTALL .):
#   Rscript bench/enable.R [--n=1e7] [--small=1e3] [--small_reps=50] \
#     [--out=bench/results]
#
# Render target: ragg::agg_png 1600x1000 @72dpi. Timed region: build the
# ggplot object, open the device, print(), dev.off(). Data generation is not
# timed. Big cells: 3 runs, except a cell whose first run takes 30 s or more
# (stock geom_point at 1e7), which is run once. Small cells: --small_reps
# runs each, off and on interleaved so drift hits both alike.

suppressPackageStartupMessages({
  library(ggplot2)
  library(ggfast)
})

args <- list(n = "1e7", small = "1e3", small_reps = "50",
             out = file.path("bench", "results"))
for (a in commandArgs(TRUE)) {
  kv <- regmatches(a, regexec("^--([a-z_]+)=(.*)$", a))[[1]]
  if (length(kv) == 3) args[[kv[2]]] <- kv[3]
}
n <- as.numeric(args$n); n_small <- as.numeric(args$small)
small_reps <- as.integer(args$small_reps)
dir.create(args$out, showWarnings = FALSE, recursive = TRUE)
stamp <- format(Sys.time(), "%Y%m%d-%H%M%S")

render <- function(make) {
  f <- tempfile(fileext = ".png")
  on.exit(unlink(f))
  t0 <- proc.time()[["elapsed"]]
  p <- make()
  ragg::agg_png(f, width = 1600, height = 1000, res = 72)
  print(p)
  grDevices::dev.off()
  proc.time()[["elapsed"]] - t0
}

set.seed(1)
walk <- data.frame(x = seq_len(n), y = cumsum(rnorm(n)))
pts <- data.frame(x = rnorm(n), y = rnorm(n))
small_walk <- walk[seq_len(n_small), ]
small_pts <- pts[seq_len(n_small), ]

cells <- list(
  line = function() ggplot(walk, aes(x, y)) + geom_line(),
  point = function() ggplot(pts, aes(x, y)) + geom_point()
)

rows <- list()
add <- function(cell, switch, times) {
  rows[[length(rows) + 1L]] <<- data.frame(
    cell = cell, n = n, switch = switch, runs = length(times),
    median_s = stats::median(times), min_s = min(times), max_s = max(times))
  cat(sprintf("  %-6s n=%-7g switch %-3s median %8.3f s  min %8.3f  max %8.3f  (%d runs)\n",
              cell, n, switch, stats::median(times), min(times), max(times),
              length(times)))
}

cat("# ggfast_enable() benchmark", stamp, "\n")
cat("R", R.version.string, "| ggplot2", as.character(packageVersion("ggplot2")),
    "| ggfast", as.character(packageVersion("ggfast")),
    "| ragg", as.character(packageVersion("ragg")), "\n")
invisible(render(function() ggplot(small_walk, aes(x, y)) + geom_line()))  # warm-up

for (sw in c("off", "on")) {
  if (sw == "on") ggfast_enable(quiet = TRUE) else ggfast_disable()
  for (cell in names(cells)) {
    t1 <- render(cells[[cell]])
    times <- if (t1 >= 30) t1 else c(t1, render(cells[[cell]]), render(cells[[cell]]))
    add(cell, sw, times)
  }
}
ggfast_disable()

# Overhead on a small plot (below the thresholds, so the stock path runs).
small <- list(
  line = function() ggplot(small_walk, aes(x, y)) + geom_line(),
  point = function() ggplot(small_pts, aes(x, y)) + geom_point()
)
n <- n_small
for (cell in names(small)) {
  off <- on <- numeric()
  for (i in seq_len(small_reps)) {
    ggfast_disable(); off[i] <- render(small[[cell]])
    ggfast_enable(quiet = TRUE); on[i] <- render(small[[cell]])
  }
  ggfast_disable()
  add(paste0(cell, "_small"), "off", off)
  add(paste0(cell, "_small"), "on", on)
}

out <- do.call(rbind, rows)
f <- file.path(args$out, paste0("enable_", stamp, ".csv"))
utils::write.csv(out, f, row.names = FALSE)
cat("wrote", f, "\n")
