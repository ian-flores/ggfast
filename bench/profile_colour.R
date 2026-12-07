# Profile geom_point_fast colour mode vs count mode (ggplot_build only).
# Usage: Rscript bench/profile_colour.R [n] [tag]
suppressPackageStartupMessages({library(ggplot2); library(ggfast)})
args <- commandArgs(TRUE)
n <- if (length(args)) as.numeric(args[1]) else 1e7
tag <- if (length(args) >= 2) args[2] else "run"
set.seed(2); k <- sample.int(3L, n, replace = TRUE)
s <- data.frame(x = rnorm(n, c(0, 3, 1)[k], c(1, 0.6, 0.4)[k]),
                y = rnorm(n, c(0, 2, -2)[k], c(1, 0.6, 0.4)[k]))
s$cl <- structure(k, levels = c("a", "b", "c"), class = "factor"); rm(k)
s$cl_chr <- as.character(s$cl)
ragg::agg_png(tempfile(), 1600, 1000, res = 72)
cells <- list(count = aes(x, y), colour_factor = aes(x, y, colour = cl),
              colour_character = aes(x, y, colour = cl_chr))
for (nm in names(cells)) {
  p <- ggplot(s, cells[[nm]]) + geom_point_fast()
  invisible(ggplot_build(p))  # warm
  gc(reset = TRUE)
  ts <- replicate(3, { gc(FALSE); system.time(ggplot_build(p))[["elapsed"]] })
  g <- gc(); maxmb <- sum(g[, ncol(g)])   # "max used" Mb since reset
  cat(sprintf("%-17s n=%g build median %.3f s (min %.3f)  R heap max used since reset: %.0f MB\n",
              nm, n, median(ts), min(ts), maxmb))
  if (nm != "count") {
    pf <- tempfile()
    Rprof(pf, interval = 0.005, memory.profiling = TRUE)
    invisible(ggplot_build(p))
    Rprof(NULL)
    sm <- summaryRprof(pf, memory = "both")$by.total
    keep <- grepl("combine_ids|vec_group_id|vec_unique|point_fast_reduce|bin2d_grouped|range2d|eval_mapped|position_values|measure_panels|tiny_frame|rowSums|Reduce|as.integer|setup_layer|lapply", rownames(sm)) |
      rownames(sm) %in% c('"+"', '"-"', '"*"')
    cat("  Rprof by.total (selected):\n")
    print(head(sm[keep, c("total.time", "total.pct", "mem.total")], 18))
  }
}
dev.off()
