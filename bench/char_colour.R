# Character vs factor colour mapping in geom_point_fast() at 1e7 rows.
#
# Usage (from the package root, after R CMD INSTALL .):
#   Rscript bench/char_colour.R [n] [reps]
# Defaults: n = 1e7, reps = 5. Render target: ragg::agg_png 1600x1000 @72dpi.
# Timed region: build the ggplot object, open the device, print(), dev.off().
# Data generation is not timed. One untimed warm-up render per mode at 1e4.
# Writes bench/results/char_colour_<stamp>.csv (one row per rep) and prints
# the median per mode.
suppressPackageStartupMessages({library(ggplot2); library(ggfast)})
args <- commandArgs(TRUE)
n <- if (length(args) >= 1) as.numeric(args[1]) else 1e7
reps <- if (length(args) >= 2) as.integer(args[2]) else 5L
W <- 1600L; H <- 1000L
stamp <- format(Sys.time(), "%Y%m%d-%H%M%S")
out <- file.path("bench", "results", sprintf("char_colour_%s.csv", stamp))

make_data <- function(n) {
  set.seed(3)
  k <- sample.int(5L, n, replace = TRUE)
  lv <- c("a", "b", "c", "d", "e")
  data.frame(x = rnorm(n, c(0, 3, 1, -2, 2)[k], 0.8),
             y = rnorm(n, c(0, 2, -2, 1, -1)[k], 0.8),
             g_chr = lv[k],
             g_fct = factor(lv[k], levels = lv),
             stringsAsFactors = FALSE)
}
modes <- list(
  character = function(d) ggplot(d, aes(x, y, colour = g_chr)) + geom_point_fast(),
  factor = function(d) ggplot(d, aes(x, y, colour = g_fct)) + geom_point_fast()
)
render_once <- function(make_plot, d) {
  f <- tempfile(fileext = ".png")
  gc(FALSE)
  t0 <- proc.time()[["elapsed"]]
  p <- make_plot(d)
  ragg::agg_png(f, width = W, height = H, res = 72)
  print(p)
  grDevices::dev.off()
  el <- proc.time()[["elapsed"]] - t0
  unlink(f)
  el
}

cat("Load at start:", system("uptime", intern = TRUE), "\n")
dw <- make_data(1e4)
for (m in names(modes)) invisible(render_once(modes[[m]], dw))
d <- make_data(n)
stopifnot(is.character(d$g_chr), is.factor(d$g_fct))
rows <- list()
# Interleave modes so drift in background load hits both equally.
for (r in seq_len(reps)) {
  for (m in names(modes)) {
    t <- render_once(modes[[m]], d)
    rows[[length(rows) + 1]] <- data.frame(mode = m, n = n, rep = r, elapsed_s = t)
    cat(sprintf("rep %d %-9s %.3f s\n", r, m, t))
  }
}
res <- do.call(rbind, rows)
write.csv(res, out, row.names = FALSE)
med <- aggregate(elapsed_s ~ mode, res, median)
mn <- aggregate(elapsed_s ~ mode, res, min)
mx <- aggregate(elapsed_s ~ mode, res, max)
summ <- data.frame(mode = med$mode, n = n, reps = reps, median_s = med$elapsed_s,
                   min_s = mn$elapsed_s, max_s = mx$elapsed_s)
cat("\n## Character vs factor colour, geom_point_fast()\n")
print(summ, row.names = FALSE, digits = 4)
write.csv(summ, sub("\\.csv$", "_summary.csv", out), row.names = FALSE)
cat("Load at end:", system("uptime", intern = TRUE), "\n")
cat("Wrote", out, "\n")
