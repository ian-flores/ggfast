# Plots of a Parquet file: collect() then ggplot2, collect() then the fast
# layer, and the fast layer reading a ggfast_source() in batches.
#
# Each run of a cell is a fresh R process under /usr/bin/time -l (macOS),
# which gives its wall time and peak resident memory; the cell itself
# reports the seconds from opening the file to the drawn PNG. The cells of a
# run are timed in turn (see bench/timing.R: one untimed warm-up process
# each, which also warms the file cache, then interleaved runs; the minimum
# is the headline). peak_mb is the largest peak over the timed runs.
# Results go to bench/results/sources_<YYYYMMDD>.csv (cells already there
# from the same day are kept, the ones run are replaced).
#
# Usage, from the package root, with ggfast, duckdb, dbplyr, arrow and
# nanoarrow installed in the library R uses:
#   Rscript bench/sources.R make <dir>     # writes <dir>/rows_1e7.parquet, rows_1e8.parquet
#   Rscript bench/sources.R run <dir> [rows]   # runs every cell (or those of
#                                             # 1e+07 or 1e+08 rows), adds to the CSV
#   Rscript bench/sources.R cell <file> <engine> <layer> <mode>   # one cell
# The files are 0.24 GB and 2.4 GB; keep them outside the repository.

args <- commandArgs(TRUE)

layers <- list(
  points = list(cols = c("x", "y"), aes = quote(ggplot2::aes(x, y)),
                stock = function() ggplot2::geom_point(),
                fast = function() ggfast::geom_point_fast()),
  histogram = list(cols = "x", aes = quote(ggplot2::aes(x)),
                   stock = function() ggplot2::geom_histogram(bins = 100),
                   fast = function() ggfast::geom_histogram_fast(bins = 100)),
  bars = list(cols = "k", aes = quote(ggplot2::aes(k)),
              stock = function() ggplot2::geom_bar(),
              fast = function() ggfast::geom_bar_fast()),
  line = list(cols = c("t", "y"), aes = quote(ggplot2::aes(t, y)),
              stock = function() ggplot2::geom_line(),
              fast = function() ggfast::geom_line_fast(raster = FALSE)))

make_files <- function(dir) {
  dir.create(dir, showWarnings = FALSE, recursive = TRUE)
  con <- DBI::dbConnect(duckdb::duckdb())
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
  for (n in c(1e7, 1e8)) {
    f <- file.path(dir, sprintf("rows_%s.parquet", format(n, scientific = TRUE)))
    if (file.exists(f)) next
    DBI::dbExecute(con, sprintf(paste(
      "COPY (SELECT i::DOUBLE / %d AS t, sin(i / 1e5) + random() AS y,",
      "random() * 10 AS x, (random() * 4)::INTEGER AS k FROM range(%d) r(i))",
      "TO '%s' (FORMAT parquet)"), as.integer(n), as.integer(n), f))
  }
}

run_cell <- function(file, engine, layer, mode) {
  t0 <- proc.time()[["elapsed"]]
  spec <- layers[[layer]]
  lazy <- if (engine == "duckdb") {
    con <- DBI::dbConnect(duckdb::duckdb())
    dplyr::tbl(con, dplyr::sql(paste0("SELECT * FROM read_parquet('", file, "')")))
  } else {
    arrow::open_dataset(file)
  }
  data <- if (mode == "stream") {
    ggfast::ggfast_source(lazy)
  } else {
    as.data.frame(dplyr::collect(dplyr::select(lazy, dplyr::all_of(spec$cols))))
  }
  geom <- if (mode == "stock") spec$stock() else spec$fast()
  p <- ggplot2::ggplot(data, eval(spec$aes)) + geom
  out <- tempfile(fileext = ".png")
  ragg::agg_png(out, width = 1000, height = 600, res = 96)
  print(p)
  grDevices::dev.off()
  cat(sprintf("RESULT %.3f\n", proc.time()[["elapsed"]] - t0))
}

run_all <- function(dir, rows = NULL) {
  source(file.path("bench", "timing.R"))
  stem <- file.path("bench", "results", paste0("sources_", format(Sys.Date(), "%Y%m%d")))
  res_file <- paste0(stem, ".csv")
  cells <- expand.grid(rows = c("1e+07", "1e+08"), engine = c("duckdb", "arrow"),
                       layer = names(layers), mode = c("stock", "collect", "stream"),
                       stringsAsFactors = FALSE)
  # arrow: points and histogram only; ggplot2's own layers at 1e7 rows only
  # (geom_point() and geom_line() of 1e8 rows do not fit in 16 GB)
  cells <- cells[!(cells$engine == "arrow" & !cells$layer %in% c("points", "histogram")), ]
  cells <- cells[!(cells$mode == "stock" & cells$rows == "1e+08"), ]
  cells <- cells[!(cells$mode == "stock" & cells$engine == "arrow"), ]
  # geom_line() of this noisy line of 1e7 rows ran for over 19 minutes
  # without finishing (stopped); not run
  cells <- cells[!(cells$mode == "stock" & cells$layer == "line"), ]
  if (!is.null(rows)) cells <- cells[cells$rows == rows, ]
  before <- bench_uptime()
  one_run <- function(cl) {
    file <- file.path(dir, sprintf("rows_%s.parquet", cl$rows))
    tf <- tempfile()
    so <- system2("/usr/bin/time", c("-l", "caffeinate", "-is", file.path(R.home("bin"), "Rscript"),
                                     "bench/sources.R", "cell", file, cl$engine, cl$layer, cl$mode),
                  stdout = TRUE, stderr = tf)
    err <- readLines(tf)
    unlink(tf)
    plot_s <- suppressWarnings(as.numeric(sub("RESULT ", "", grep("^RESULT", so, value = TRUE))))
    rss <- as.numeric(sub("^ *([0-9]+) +maximum resident set size.*", "\\1",
                          grep("maximum resident set size", err, value = TRUE)))
    wall <- as.numeric(sub("^ *([0-9.]+) real.*", "\\1", grep(" real ", err, value = TRUE)))
    list(t = if (length(plot_s) == 1L) plot_s else NA_real_,
         wall = if (length(wall)) wall else NA_real_,
         mb = if (length(rss)) rss / 2^20 else NA_real_)
  }
  keys <- paste(cells$rows, cells$engine, cells$layer, cells$mode)
  extra <- setNames(rep(list(list(wall = numeric(), mb = numeric())), nrow(cells)), keys)
  arms <- lapply(setNames(seq_len(nrow(cells)), keys), function(i) function(first) {
    r <- one_run(cells[i, ])
    if (!first) {
      extra[[keys[i]]]$wall <<- c(extra[[keys[i]]]$wall, r$wall)
      extra[[keys[i]]]$mb <<- c(extra[[keys[i]]]$mb, r$mb)
    }
    r
  })
  tm <- interleave(arms)
  new <- do.call(rbind, lapply(seq_len(nrow(cells)), function(i) {
    t <- tm$times[[keys[i]]]
    ok <- length(t) > 0 && !anyNA(t)
    data.frame(cells[i, ], seconds = if (ok) min(t) else NA_real_,
               median_s = if (ok) stats::median(t) else NA_real_,
               max_s = if (ok) max(t) else NA_real_, runs = length(t),
               wall_seconds = min(extra[[keys[i]]]$wall),
               peak_mb = round(max(extra[[keys[i]]]$mb)), ok = ok)
  }))
  print(new, row.names = FALSE)
  out <- if (file.exists(res_file)) utils::read.csv(res_file, colClasses = c(rows = "character"))
  if (!is.null(out)) {
    key <- function(d) paste(d$rows, d$engine, d$layer, d$mode)
    out <- out[!key(out) %in% key(cells), ]
  }
  out <- rbind(out, new)
  utils::write.csv(out, res_file, row.names = FALSE)
  cond <- paste0(stem, "_", gsub("[+]", "", rows %||% "all"))
  write_conditions(cond, before, paste("cells:", rows %||% "all"))
  invisible(out)
}

if (length(args) && args[1] == "make") make_files(args[2])
`%||%` <- function(a, b) if (is.null(a)) b else a
if (length(args) && args[1] == "run") run_all(args[2], if (length(args) > 2) args[3])
if (length(args) && args[1] == "cell") run_cell(args[2], args[3], args[4], args[5])
