# Diagnostic: geom_point_fast bins vs device pixels covered by the raster,
# per panel. Usage: Rscript bench/point_grid_diag.R   (env MODES=estimate,panel)
suppressPackageStartupMessages({library(ggplot2); library(ggfast)})
set.seed(2); n <- 1e6; k <- sample.int(3, n, TRUE)
s <- data.frame(x = rnorm(n, c(0, 3, 1)[k]), y = rnorm(n, c(0, 2, -2)[k]),
                f = sample(c("p", "q", "r"), n, TRUE), g = sample(c("u", "v"), n, TRUE))
# unequal panels: panel p has 10x the x range of q and r
s$x2 <- ifelse(s$f == "p", s$x * 10, s$x)
small <- data.frame(yint = c(-1, 1), lab = c("a long legend label number one", "b"))
big_line <- data.frame(x = seq(-4, 8, length.out = 1e6), y = cumsum(rnorm(1e6)) / 300,
                       series = sample(c("a long series name 1", "series 2"), 1e6, TRUE))
cases <- list(
  "default theme + count legend" = function(...) ggplot(s, aes(x, y)) + geom_point_fast(...),
  "no legend" = function(...) ggplot(s, aes(x, y)) + geom_point_fast(..., show.legend = FALSE),
  "facet_wrap(~f), 3 panels" = function(...) ggplot(s, aes(x, y)) + geom_point_fast(...) + facet_wrap(~f),
  "theme_void, no legend" = function(...) ggplot(s, aes(x, y)) + geom_point_fast(..., show.legend = FALSE) + theme_void(),
  "long y labels" = function(...) ggplot(s, aes(x, y * 1e6)) + geom_point_fast(...),
  "facet_grid space=free_x scales=free_x" = function(...) ggplot(s, aes(x2, y)) + geom_point_fast(...) +
    facet_grid(g ~ f, scales = "free_x", space = "free_x"),
  "facet_wrap scales=free" = function(...) ggplot(s, aes(x2, y)) + geom_point_fast(...) + facet_wrap(~f, scales = "free"),
  "other small layer with own legend" = function(...) ggplot(s, aes(x, y)) + geom_point_fast(...) +
    geom_hline(aes(yintercept = yint, linetype = lab), data = small),
  "other BIG layer (1e6 rows, own legend), sampled in proxy" = function(...) ggplot(s, aes(x, y)) + geom_point_fast(...) +
    geom_line_fast(aes(x, y, colour = series), data = big_line),
  "other layer with function data (resolved in proxy)" = function(...) ggplot(s, aes(x, y)) + geom_point_fast(...) +
    geom_hline(aes(yintercept = yint, linetype = lab), data = function(d) small)
)
modes <- list(estimate = list(bins = "estimate"), panel = list(bins = "panel"))
modes <- modes[intersect(names(modes), strsplit(Sys.getenv("MODES", "estimate,panel"), ",")[[1]])]
res <- list()
for (cn in names(cases)) for (mn in names(modes)) {
  p <- do.call(cases[[cn]], modes[[mn]])
  f <- tempfile(fileext = ".png")
  t0 <- proc.time()[[3]]
  ragg::agg_png(f, 1600, 1000, res = 72); print(p); dev.off()
  el <- proc.time()[[3]] - t0
  g <- last_draw_geometry(p@layers[[1]])
  res[[length(res) + 1]] <- data.frame(case = cn, mode = mn, g[c("panel", "cells_w", "cells_h")],
    px_w = round(g$raster_px_w, 2), px_h = round(g$raster_px_h, 2),
    ratio_w = round(g$ratio_w, 4), ratio_h = round(g$ratio_h, 4), render_s = round(el, 3))
}
res <- do.call(rbind, res)
options(width = 200); print(res, row.names = FALSE)
write.csv(res, file.path("bench", "results", "point_grid_diag.csv"), row.names = FALSE)
