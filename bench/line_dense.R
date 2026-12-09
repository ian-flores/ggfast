# Benchmark of geom_line_fast() and geom_step_fast() on dense lines: the M4
# rows (raster = FALSE, the behaviour before the raster mode), the full line
# drawn as an image (raster = TRUE) and the default (raster = NA: an image
# for a noisy line, the M4 rows for a smooth one), against geom_line() and
# geom_step().
#
# Usage (from the package root, after R CMD INSTALL .):
#   Rscript bench/line_dense.R [--sizes=1e6,1e7] [--stock_max=1e7] [--out=bench/results]
#     [--cells=line_walk,line_smooth,line_shuffled,step_walk]
#
# Data: a random walk (noisy: hundreds of rows per pixel column going up
# and down), a sine wave (smooth), the random walk with its rows shuffled
# (speed only: the layers sort it), and the random walk as a step ("hv").
# Render target: ragg::agg_png 1600 x 1000. Timed region: build the ggplot
# object, open the device, print(), dev.off(), at 72 dpi; the layers of a
# cell are timed in turn (see bench/timing.R: one warm-up each, then
# interleaved runs; the minimum is the headline). Fidelity: at sizes up to --stock_max each
# layer is also drawn once at 72 and 144 dpi with plot.margin shifted by 0
# and 0.5 pt, and compared with the stock PNG drawn the same way: largest
# difference over all pixels and channels (0-255), share of pixels that
# differ, and the mean grayscale difference over ink pixels (pixels darker
# than 200 in either image).

suppressPackageStartupMessages({
  library(ggplot2)
  library(ggfast)
})
source(file.path("bench", "timing.R"))

args <- list(sizes = "1e6,1e7", stock_max = "1e7", out = file.path("bench", "results"),
             cells = "line_walk,line_smooth,line_shuffled,step_walk")
for (a in commandArgs(TRUE)) {
  kv <- regmatches(a, regexec("^--([a-z_]+)=(.*)$", a))[[1]]
  if (length(kv) == 3) args[[kv[2]]] <- kv[3]
}
sizes <- as.numeric(strsplit(args$sizes, ",")[[1]])
stock_max <- as.numeric(args$stock_max)
dir.create(args$out, showWarnings = FALSE, recursive = TRUE)
stamp <- format(Sys.time(), "%Y%m%d-%H%M%S")
start_uptime <- bench_uptime()

render <- function(make, res = 72, shift = 0, keep = FALSE) {
  f <- tempfile(fileext = ".png")
  t0 <- proc.time()[["elapsed"]]
  p <- make() + theme(plot.margin = margin(5.5 + shift, 5.5 + shift, 5.5 + shift, 5.5 + shift))
  ragg::agg_png(f, width = 1600 * res / 72, height = 1000 * res / 72, res = res)
  print(p)
  grDevices::dev.off()
  t <- proc.time()[["elapsed"]] - t0
  img <- if (keep) png::readPNG(f)[, , 1:3] * 255 else NULL
  unlink(f)
  list(t = t, p = p, img = img)
}

compare <- function(A, B) {
  dd <- abs(A - B)
  ga <- (A[, , 1] + A[, , 2] + A[, , 3]) / 3
  gb <- (B[, , 1] + B[, , 2] + B[, , 3]) / 3
  ink <- ga < 200 | gb < 200
  c(max_diff = max(dd),
    frac_px_diff = mean(dd[, , 1] > 0 | dd[, , 2] > 0 | dd[, , 3] > 0),
    mad_ink = if (any(ink)) mean(abs(ga - gb)[ink]) else 0)
}

make_data <- function(n) {
  set.seed(1)
  walk <- data.frame(x = seq_len(n), y = cumsum(rnorm(n)))
  smooth <- data.frame(x = seq_len(n), y = sin(seq_len(n) / n * 6 * pi))
  shuffled <- walk[sample(n), ]
  list(walk = walk, smooth = smooth, shuffled = shuffled)
}

cells <- function(d) {
  line <- function(data) list(
    stock = function() ggplot(data, aes(x, y)) + geom_line(),
    m4 = function() ggplot(data, aes(x, y)) + geom_line_fast(raster = FALSE),
    image = function() ggplot(data, aes(x, y)) + geom_line_fast(raster = TRUE),
    default = function() ggplot(data, aes(x, y)) + geom_line_fast())
  st <- list(
    stock = function() ggplot(d$walk, aes(x, y)) + geom_step(),
    m4 = function() ggplot(d$walk, aes(x, y)) + geom_step_fast(raster = FALSE),
    image = function() ggplot(d$walk, aes(x, y)) + geom_step_fast(raster = TRUE),
    default = function() ggplot(d$walk, aes(x, y)) + geom_step_fast())
  sh <- line(d$shuffled)
  sh$stock <- NULL
  list(line_walk = line(d$walk), line_smooth = line(d$smooth), line_shuffled = sh,
       step_walk = st)
}

load_avg <- function() {
  la <- tryCatch(system("uptime", intern = TRUE), error = function(e) "")
  sub(".*load averages?: *", "", la)
}

cat("# line_dense benchmark", stamp, "\n")
cat("R", R.version.string, "| ggplot2", as.character(packageVersion("ggplot2")),
    "| ggfast", as.character(packageVersion("ggfast")),
    "| ragg", as.character(packageVersion("ragg")), "\n")
cat("load average at start:", load_avg(), "\n")
# warm up once per resolution (the first ragg render at a new resolution
# can lay out text differently)
for (res in c(72, 144)) {
  invisible(render(function() ggplot(data.frame(x = 1:10, y = 1:10), aes(x, y)) + geom_line(), res = res))
}

views <- list(c(72, 0), c(72, 0.5), c(144, 0), c(144, 0.5))
rows <- list()
add <- function(...) rows[[length(rows) + 1L]] <<- data.frame(..., load = load_avg())
for (n in sizes) {
  d <- make_data(n)
  cs <- cells(d)[strsplit(args$cells, ",")[[1]]]
  for (cell in names(cs)) {
    fid <- n <= stock_max && !is.null(cs[[cell]]$stock)
    refs <- list()
    arms <- lapply(setNames(names(cs[[cell]]), names(cs[[cell]])), function(layer)
      function(first) render(cs[[cell]][[layer]], keep = first && fid))
    tm <- interleave(arms)
    for (layer in names(cs[[cell]])) {
      make <- cs[[cell]][[layer]]
      r <- tm$first[[layer]]
      times <- tm$times[[layer]]
      lr <- if (layer != "stock") r$p@layers[[1]]$last_reduction else NULL
      add(cell = cell, layer = layer, n = n, res = 72, shift = 0, time_cols(times),
          mode = lr$mode %||% NA_character_, rows_drawn = lr$n_out %||% NA_integer_,
          excess_travel = lr$excess_travel %||% NA_real_,
          max_diff = NA_real_, frac_px_diff = NA_real_, mad_ink = NA_real_)
      cat(sprintf("  %-13s n=%-6g %-8s min %8.3f s  median %8.3f  max %8.3f  (%d runs)%s\n",
                  cell, n, layer, min(times), stats::median(times), max(times), length(times),
                  if (is.null(lr)) "" else sprintf("  mode %s, rows to ggplot2 %d%s", lr$mode, lr$n_out,
                    if (is.null(lr$excess_travel)) "" else sprintf(", excess travel %.3g px", lr$excess_travel))))
      if (!fid) next
      for (v in views) {
        key <- paste(v, collapse = "_")
        img <- if (v[1] == 72 && v[2] == 0) r$img else render(make, v[1], v[2], keep = TRUE)$img
        if (layer == "stock") {
          refs[[key]] <- img
          next
        }
        cmp <- compare(refs[[key]], img)
        add(cell = cell, layer = layer, n = n, res = v[1], shift = v[2], runs = 0L,
            min_s = NA_real_, median_s = NA_real_, max_s = NA_real_,
            mode = lr$mode %||% NA_character_, rows_drawn = lr$n_out %||% NA_integer_,
            excess_travel = lr$excess_travel %||% NA_real_,
            max_diff = cmp[["max_diff"]], frac_px_diff = cmp[["frac_px_diff"]],
            mad_ink = cmp[["mad_ink"]])
        cat(sprintf("      vs stock at %g dpi, shift %g: max diff %g, %.5f of pixels differ, ink MAD %.2f\n",
                    v[1], v[2], cmp[["max_diff"]], cmp[["frac_px_diff"]], cmp[["mad_ink"]]))
      }
      rm(img); invisible(gc())
    }
    rm(tm)
    rm(refs); invisible(gc())
  }
  rm(d, cs); invisible(gc())
}
cat("load average at end:", load_avg(), "\n")

out <- do.call(rbind, rows)
f <- file.path(args$out, paste0("line_dense_", stamp, ".csv"))
utils::write.csv(out, f, row.names = FALSE)
write_conditions(sub("[.]csv$", "", f), start_uptime)
cat("wrote", f, "\n")
