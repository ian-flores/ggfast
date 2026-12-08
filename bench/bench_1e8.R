# 1e8 rows, Rust-backed layers only, single run per cell, with a
# build / gtable / draw split and the kernels timed alone. Writes progress
# markers to the file given as first argument (read by bench/run_1e8.sh).
# Usage: bench/run_1e8.sh   (do not run directly unless you watch memory)
suppressPackageStartupMessages({library(ggplot2); library(ggfast)})
args <- commandArgs(TRUE)
prog <- if (length(args)) args[1] else tempfile()
n <- if (length(args) >= 2) as.numeric(args[2]) else 1e8
mark <- function(...) cat(..., "\n", file = prog, append = TRUE)
el <- function(expr) { t0 <- proc.time()[["elapsed"]]; force(expr); proc.time()[["elapsed"]] - t0 }
W <- 1600L; H <- 1000L
rows <- list()
run_cell <- function(name, make_plot) {
  mark("START", name, format(Sys.time(), "%s"))
  gc(FALSE)
  f <- tempfile(fileext = ".png")
  ragg::agg_png(f, W, H, res = 72)
  t_obj <- el(p <- make_plot())
  t_build <- el(b <- ggplot_build(p))
  t_gt <- el(g <- ggplot_gtable(b))
  t_draw <- el({ grid::grid.newpage(); grid::grid.draw(g); grDevices::dev.off() })
  mark("END", name, format(Sys.time(), "%s"))
  r <- data.frame(cell = name, n = n, build_s = t_build, gtable_s = t_gt, draw_s = t_draw,
                  total_s = t_obj + t_build + t_gt + t_draw, rows_drawn = nrow(b$data[[1]]))
  print(r, row.names = FALSE)
  rows[[length(rows) + 1]] <<- r
  unlink(f); rm(p, b, g); invisible(gc(FALSE))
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
run_cell("j_line_fast_layer", function() ggplot(d, aes(x, y)) + geom_line_fast())
run_cell("j2_line_fast_m4_rows", function() ggplot(d, aes(x, y)) + geom_line_fast(raster = FALSE))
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
run_cell("k_point_fast_layer", function() ggplot(s, aes(x, y)) + geom_point_fast())
run_cell("k3_point_fast_colour", function() ggplot(s, aes(x, y, colour = cl)) + geom_point_fast())
res <- do.call(rbind, rows)
cat("\n## 1e8 results\n"); print(res, row.names = FALSE, digits = 4)
write.csv(res, file.path("bench", "results", "bench_1e8.csv"), row.names = FALSE)
mark("DONE", format(Sys.time(), "%s"))
