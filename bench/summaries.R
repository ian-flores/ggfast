# Benchmark of the summary layers against their ggplot2 counterparts:
# geom_boxplot() with 5 and with 200 groups, geom_violin() with 5 groups and
# stat_summary() (mean_se(), the default) over 50 x values.
#
# Usage (from the package root, after R CMD INSTALL .):
#   Rscript bench/summaries.R [--sizes=1e6,1e7] [--out=bench/results] [--cells=boxplot_5]
#
# Render target: ragg::agg_png 1600x1000 @72dpi. Timed region: build the
# ggplot object, open the device, print(), dev.off(). Data generation is not
# timed. Each cell's two layers are timed in turn (see bench/timing.R: one
# warm-up each, then interleaved runs; the minimum is the headline); a stock
# cell whose warm-up takes over 300 s is not run at the next size. Before the runs, the fast and stock layer data are compared:
# the largest difference of any numeric column relative to that column's
# largest value (0 = identical). The load
# average is recorded before and after each size, as the machine may not be
# idle.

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
  d <- data.frame(g5 = sample(c("a", "b", "c", "d", "e"), n, TRUE),
                  g200 = sample(sprintf("g%03d", 1:200), n, TRUE),
                  x50 = sample(1:50, n, TRUE))
  d$y <- rnorm(n, mean = match(d$g5, c("a", "b", "c", "d", "e"))) + rexp(n)
  d
}

# Largest difference over the numeric columns, relative to each column's
# largest absolute value (as dens_close() measures; 0 if identical).
max_rel_diff <- function(a, b) {
  if (identical(a, b)) return(0)
  if (!identical(names(a), names(b)) || nrow(a) != nrow(b)) return(NA_real_)
  m <- 0
  for (k in names(a)) {
    if (!is.numeric(a[[k]])) {
      if (!identical(a[[k]], b[[k]])) return(NA_real_)
      next
    }
    x <- as.double(a[[k]]); y <- as.double(b[[k]])
    if (!identical(is.na(x), is.na(y))) return(NA_real_)
    ok <- !is.na(x)
    scale <- max(abs(x[ok]), 0)
    if (scale > 0) m <- max(m, abs(x[ok] - y[ok]) / scale)
  }
  m
}

cells <- function(d) list(
  boxplot_5 = list(
    stock = function() ggplot(d, aes(g5, y)) + geom_boxplot(),
    fast = function() ggplot(d, aes(g5, y)) + geom_boxplot_fast()),
  boxplot_200 = list(
    stock = function() ggplot(d, aes(g200, y)) + geom_boxplot(),
    fast = function() ggplot(d, aes(g200, y)) + geom_boxplot_fast()),
  violin_5 = list(
    stock = function() ggplot(d, aes(g5, y)) + geom_violin(),
    fast = function() ggplot(d, aes(g5, y)) + geom_violin_fast()),
  summary_mean_se_50 = list(
    stock = function() ggplot(d, aes(x50, y)) + stat_summary(fun.data = mean_se),
    fast = function() ggplot(d, aes(x50, y)) + stat_summary_fast(fun.data = mean_se))
)

cat("# summary layers benchmark", stamp, "\n")
cat("R", R.version.string, "| ggplot2", as.character(packageVersion("ggplot2")),
    "| ggfast", as.character(packageVersion("ggfast")),
    "| ragg", as.character(packageVersion("ragg")),
    "| threads", ggfast_threads(), "\n")
invisible(render(function() ggplot(data.frame(g = c("a", "b"), y = 1:10), aes(g, y)) +
                   geom_boxplot()))
invisible(render(function() ggplot(data.frame(g = c("a", "b"), y = 1:10), aes(g, y)) +
                   geom_boxplot_fast()))

rows <- list()
too_slow <- character()
for (n in sizes) {
  d <- make_data(n)
  cs <- cells(d)
  if (nzchar(args$cells)) cs <- cs[intersect(names(cs), strsplit(args$cells, ",")[[1]])]
  la_before <- load_avg()
  cat(sprintf("n = %g, load average before: %s\n", n, la_before))
  for (cell in names(cs)) {
    diff <- if (cell %in% too_slow) NA_real_ else max_rel_diff(
      suppressMessages(layer_data(cs[[cell]]$stock())),
      suppressMessages(layer_data(cs[[cell]]$fast())))
    layers <- if (cell %in% too_slow) "fast" else c("fast", "stock")
    if (cell %in% too_slow) {
      cat(sprintf("  %-20s n=%-6g stock skipped: over 300 s at a smaller size\n", cell, n))
    }
    arms <- lapply(setNames(layers, layers), function(layer)
      function(first) suppressMessages(render(cs[[cell]][[layer]])))
    tm <- interleave(arms)
    if ("stock" %in% layers && tm$warm_s[["stock"]] > 300) too_slow <- c(too_slow, cell)
    for (layer in layers) {
      times <- tm$times[[layer]]
      path <- if (layer == "fast") ggfast:::bins_last_build(tm$first$fast$p@layers[[1]]) else NULL
      rows[[length(rows) + 1L]] <- data.frame(
        cell = cell, layer = layer, n = n, time_cols(times),
        rows_to_ggplot2 = if (is.null(path)) n else path$n_out,
        max_rel_diff = diff, load_before = la_before, load_after = NA_character_)
      cat(sprintf("  %-20s n=%-6g %-5s min %8.3f s  median %8.3f  max %8.3f  (%d runs)%s\n",
                  cell, n, layer, min(times), stats::median(times), max(times), length(times),
                  if (is.null(path)) "" else sprintf("  rows to ggplot2 %d, max rel diff %g",
                                                     path$n_out, diff)))
    }
  }
  la_after <- load_avg()
  for (i in seq_along(rows)) if (rows[[i]]$n == n) rows[[i]]$load_after <- la_after
  cat(sprintf("n = %g, load average after: %s\n", n, la_after))
  rm(d, cs); invisible(gc())
}

out <- do.call(rbind, rows)
f <- file.path(args$out, paste0("summaries_", stamp, ".csv"))
utils::write.csv(out, f, row.names = FALSE)
write_conditions(sub("[.]csv$", "", f), start_uptime)
cat("wrote", f, "\n")
