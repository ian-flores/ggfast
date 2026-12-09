# 1e8 rows, Rust-backed layers only, with a build / gtable / draw split and
# the kernels timed alone. The cells of each dataset are timed in turn (see
# bench/timing.R: one warm-up each, then interleaved runs; the minimum total
# is the headline, and its run gives the split). Writes progress markers to
# the file given as first argument (read by bench/run_1e8.sh).
# Usage: bench/run_1e8.sh   (do not run directly unless you watch memory)
suppressPackageStartupMessages({library(ggplot2); library(ggfast)})
source(file.path("bench", "timing.R"))
args <- commandArgs(TRUE)
prog <- if (length(args)) args[1] else tempfile()
n <- if (length(args) >= 2) as.numeric(args[2]) else 1e8
stamp <- if (length(args) >= 3) args[3] else format(Sys.time(), "%Y%m%d-%H%M%S")
start_uptime <- bench_uptime()
mark <- function(...) cat(..., "\n", file = prog, append = TRUE)
el <- function(expr) { t0 <- proc.time()[["elapsed"]]; force(expr); proc.time()[["elapsed"]] - t0 }
W <- 1600L; H <- 1000L
rows <- list()
# one render, split into stages; returns list(t = total, parts, rows_drawn)
render_split <- function(name, make_plot) {
  mark("START", name, format(Sys.time(), "%s"))
  f <- tempfile(fileext = ".png")
  ragg::agg_png(f, W, H, res = 72)
  t_obj <- el(p <- make_plot())
  t_build <- el(b <- ggplot_build(p))
  t_gt <- el(g <- ggplot_gtable(b))
  t_draw <- el({ grid::grid.newpage(); grid::grid.draw(g); grDevices::dev.off() })
  mark("END", name, format(Sys.time(), "%s"))
  unlink(f)
  parts <- c(build = t_obj + t_build, gtable = t_gt, draw = t_draw)
  list(t = sum(parts), parts = parts, rows_drawn = nrow(b$data[[1]]))
}
run_cells <- function(makers) {
  parts <- setNames(rep(list(list()), length(makers)), names(makers))
  arms <- lapply(setNames(names(makers), names(makers)), function(nm) function(first) {
    r <- render_split(nm, makers[[nm]])
    if (!first) parts[[nm]][[length(parts[[nm]]) + 1]] <<- r$parts
    r
  })
  tm <- interleave(arms)
  for (nm in names(makers)) {
    reps <- do.call(rbind, parts[[nm]])
    tot <- rowSums(reps)
    best <- reps[which.min(tot), ]
    r <- data.frame(cell = nm, n = n, build_s = best[["build"]], gtable_s = best[["gtable"]],
                    draw_s = best[["draw"]], total_s = sum(best), runs = length(tot),
                    median_total_s = stats::median(tot), max_total_s = max(tot),
                    rows_drawn = tm$first[[nm]]$rows_drawn, load = bench_load())
    print(r, row.names = FALSE)
    rows[[length(rows) + 1]] <<- r
  }
  invisible(gc(FALSE))
}
# ---- line data --------------------------------------------------------------
mark("START gen_line", format(Sys.time(), "%s"))
t_gen_line <- el({ set.seed(1); d <- data.frame(x = seq_len(n) / n, y = cumsum(rnorm(n))) })
mark("END gen_line", format(Sys.time(), "%s"))
cat(sprintf("line data generation: %.2f s\n", t_gen_line))
t_m4 <- el(i <- m4_indices(d$x, d$y, 6400L)); cat(sprintf("m4 kernel alone (6400 bins): %.3f s\n", t_m4))
t_aes <- el({ xx <- rlang::eval_tidy(rlang::quo(x), d); yy <- rlang::eval_tidy(rlang::quo(y), d) })
cat(sprintf("aesthetic evaluation x,y (column lookup): %.4f s\n", t_aes))
# the package default of raster (option ggfast.raster unset): an image for
# this random walk; and the M4 rows (raster = FALSE)
options(ggfast.raster = NULL)
run_cells(list(j_line_fast_layer = function() ggplot(d, aes(x, y)) + geom_line_fast(),
               j2_line_fast_m4_rows = function() ggplot(d, aes(x, y)) + geom_line_fast(raster = FALSE)))
rm(d, i, xx, yy); invisible(gc(FALSE))
# ---- scatter data -----------------------------------------------------------
mark("START gen_scatter", format(Sys.time(), "%s"))
t_gen_sc <- el({
  set.seed(2); k <- sample.int(3L, n, replace = TRUE)
  s <- data.frame(x = rnorm(n, c(0, 3, 1)[k], c(1, 0.6, 0.4)[k]))
  s$y <- rnorm(n, c(0, 2, -2)[k], c(1, 0.6, 0.4)[k])
  s$cl <- structure(k, levels = c("a", "b", "c"), class = "factor"); rm(k)
})
mark("END gen_scatter", format(Sys.time(), "%s"))
cat(sprintf("scatter data generation: %.2f s\n", t_gen_sc))
t_bin <- el(bin2d(s$x, s$y, -6, 8, -6, 6, 1500L, 960L, parallel = TRUE))
cat(sprintf("bin2d kernel alone (rayon, %d threads): %.3f s\n", ggfast_threads(), t_bin))
run_cells(list(k_point_fast_layer = function() ggplot(s, aes(x, y)) + geom_point_fast(),
               k3_point_fast_colour = function() ggplot(s, aes(x, y, colour = cl)) + geom_point_fast()))
res <- do.call(rbind, rows)
cat("\n## 1e8 results\n"); print(res, row.names = FALSE, digits = 4)
f <- file.path("bench", "results", sprintf("bench_1e8_%s.csv", stamp))
write.csv(res, f, row.names = FALSE)
write_conditions(sub("[.]csv$", "", f), start_uptime,
                 "peak memory: see the matching bench_1e8_<stamp>_time.txt (/usr/bin/time -l)")
mark("DONE", format(Sys.time(), "%s"))
