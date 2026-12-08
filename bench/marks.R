# Benchmark of the small-mark layers against their ggplot2 counterparts:
# geom_segment() (one colour; three mapped colours with alpha 0.5),
# geom_rug() (both default sides), geom_rect() (random rects, three fills),
# geom_tile() (a square grid with a continuous fill) and geom_col() (four
# stacked groups at n / 4 x positions).
#
# Usage (from the package root, after R CMD INSTALL .):
#   Rscript bench/marks.R [--sizes=1e6,1e7] [--out=bench/results] [--cells=segment,tile]
#
# Render target: ragg::agg_png 1600x1000 @72dpi. Timed region: build the
# ggplot object, open the device, print(), dev.off(). Data generation is not
# timed. Each cell is run 3 times and the median reported; a run over 60 s
# is not repeated, and a stock cell whose first run takes over 300 s is not
# run at the next size. geom_col() stock is run at 1e6 only: it stacks with
# one R call per x position (17 s at 1e6 here); a single run at 1e7 was
# stopped after 9 minutes on 2026-12-08.
# Fidelity: where both layers ran at a size, the PNGs of their first runs
# are compared: the largest difference of any channel (0-255) and the share
# of pixels that differ at all. The load average is recorded before and
# after each size, as the machine may not be idle.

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

# Times one render; keeps the PNG when `keep` is a path.
render <- function(make, keep = NULL) {
  f <- if (is.null(keep)) tempfile(fileext = ".png") else keep
  if (is.null(keep)) on.exit(unlink(f))
  t0 <- proc.time()[["elapsed"]]
  p <- make()
  ragg::agg_png(f, width = 1600, height = 1000, res = 72)
  print(p)
  grDevices::dev.off()
  proc.time()[["elapsed"]] - t0
}

make_data <- function(n) {
  set.seed(1)
  d <- data.frame(x = runif(n), y = runif(n), g = sample(c("a", "b", "c"), n, TRUE))
  d$xend <- d$x + runif(n, -0.02, 0.02)
  d$yend <- d$y + runif(n, -0.02, 0.02)
  k <- round(sqrt(n))
  grid <- expand.grid(x = seq_len(k), y = seq_len(k))
  grid$z <- sin(grid$x / k * 12) + cos(grid$y / k * 9) + rnorm(nrow(grid), sd = 0.3)
  m <- n / 4
  bars <- data.frame(x = rep(seq_len(m), 4), y = rexp(n), g = rep(c("a", "b", "c", "d"), each = m))
  list(d = d, grid = grid, bars = bars)
}

cells <- function(D) {
  d <- D$d
  seg <- aes(x, y, xend = xend, yend = yend)
  rect <- aes(xmin = x, xmax = x + (xend - x) / 4, ymin = y, ymax = y + (yend - y) / 4, fill = g)
  list(
    segment = list(
      stock = function() ggplot(d, seg) + geom_segment(),
      fast = function() ggplot(d, seg) + geom_segment_fast()),
    segment_colour = list(
      stock = function() ggplot(d, seg) + geom_segment(aes(colour = g), alpha = 0.5),
      fast = function() ggplot(d, seg) + geom_segment_fast(aes(colour = g), alpha = 0.5)),
    rug = list(
      stock = function() ggplot(d, aes(x, y)) + geom_rug(),
      fast = function() ggplot(d, aes(x, y)) + geom_rug_fast()),
    rect = list(
      stock = function() ggplot(d, rect) + geom_rect(),
      fast = function() ggplot(d, rect) + geom_rect_fast()),
    tile = list(
      stock = function() ggplot(D$grid, aes(x, y, fill = z)) + geom_tile(),
      fast = function() ggplot(D$grid, aes(x, y, fill = z)) + geom_tile_fast()),
    col = list(
      stock = function() ggplot(D$bars, aes(x, y, fill = g)) + geom_col(),
      fast = function() ggplot(D$bars, aes(x, y, fill = g)) + geom_col_fast()))
}

pixel_cmp <- function(f1, f2) {
  a <- png::readPNG(f1) * 255
  b <- png::readPNG(f2) * 255
  d <- apply(abs(a - b), c(1, 2), max)
  c(max_diff = max(d), share_px_diff = mean(d > 0))
}

cat("# small marks benchmark", stamp, "\n")
cat("R", R.version.string, "| ggplot2", as.character(packageVersion("ggplot2")),
    "| ggfast", as.character(packageVersion("ggfast")),
    "| ragg", as.character(packageVersion("ragg")),
    "| threads", ggfast_threads(), "\n")
warm <- data.frame(x = 1:10, y = 1:10)
invisible(render(function() ggplot(warm, aes(x, y, xend = y, yend = x)) + geom_segment()))
invisible(render(function() ggplot(warm, aes(x, y, xend = y, yend = x)) + geom_segment_fast()))

rows <- list()
too_slow <- character()
for (n in sizes) {
  D <- make_data(n)
  cs <- cells(D)
  if (nzchar(args$cells)) cs <- cs[intersect(names(cs), strsplit(args$cells, ",")[[1]])]
  la_before <- load_avg()
  cat(sprintf("n = %g, load average before: %s\n", n, la_before))
  for (cell in names(cs)) {
    pngs <- c(fast = tempfile(fileext = ".png"), stock = tempfile(fileext = ".png"))
    for (layer in c("fast", "stock")) {
      skip <- if (layer == "stock" && cell %in% too_slow) "over 300 s at a smaller size" else
        if (layer == "stock" && cell == "col" && n > 1e6) "over 9 minutes (see the header)"
      if (!is.null(skip)) {
        cat(sprintf("  %-15s n=%-6g %-5s skipped: %s\n", cell, n, layer, skip))
        next
      }
      t1 <- render(cs[[cell]][[layer]], keep = pngs[[layer]])
      times <- t1
      if (layer == "stock" && t1 > 300) too_slow <- c(too_slow, cell)
      if (t1 <= 60) for (i in 1:2) times <- c(times, render(cs[[cell]][[layer]]))
      rows[[length(rows) + 1L]] <- data.frame(
        cell = cell, layer = layer, n = n, runs = length(times),
        median_s = stats::median(times), min_s = min(times), max_s = max(times),
        max_diff = NA_real_, share_px_diff = NA_real_,
        load_before = la_before, load_after = NA_character_)
      cat(sprintf("  %-15s n=%-6g %-5s median %8.3f s  min %8.3f  max %8.3f  (%d runs)\n",
                  cell, n, layer, stats::median(times), min(times), max(times), length(times)))
    }
    if (all(file.exists(pngs))) {
      pc <- pixel_cmp(pngs[["stock"]], pngs[["fast"]])
      k <- which(vapply(rows, function(r) r$cell == cell && r$n == n && r$layer == "fast", TRUE))
      rows[[k]]$max_diff <- pc[["max_diff"]]
      rows[[k]]$share_px_diff <- pc[["share_px_diff"]]
      cat(sprintf("  %-15s n=%-6g pixels: max difference %g of 255, %.4f%% of pixels differ\n",
                  cell, n, pc[["max_diff"]], 100 * pc[["share_px_diff"]]))
    }
    unlink(pngs)
  }
  la_after <- load_avg()
  for (i in seq_along(rows)) if (rows[[i]]$n == n) rows[[i]]$load_after <- la_after
  cat(sprintf("n = %g, load average after: %s\n", n, la_after))
  rm(D, cs); invisible(gc())
}

out <- do.call(rbind, rows)
f <- file.path(args$out, paste0("marks_", stamp, ".csv"))
utils::write.csv(out, f, row.names = FALSE)
cat("wrote", f, "\n")
