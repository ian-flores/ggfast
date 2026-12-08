# ggfast spike benchmark.
#
# Usage (from the package root, after R CMD INSTALL .):
#   Rscript bench/bench.R --sizes=1e5,1e6,1e7 --big=1e8 --split=1e6 \
#     --kernels=1e6,1e7 --out=bench/results
# Any section can be disabled by passing an empty value, e.g. --big= --kernels=
#
# Render target: ragg::agg_png 1600x1000 @72dpi. Timed region for plot cells:
# build the ggplot object (including any pre-reduction), open the device,
# print(), dev.off(). Data generation is not timed.
# Each cell: one run; if it took < 30 s, two more runs (3 total), report
# median/min/max. Otherwise the single run is reported and marked.
# A cell is skipped (and marked) if its projected time exceeds 180 s. The
# projection is linear in n from one previous size, or an affine fit through
# the last two measured sizes when available.

suppressPackageStartupMessages({
  library(ggplot2)
  library(ggfast)
  library(data.table)
  library(scattermore)
})
# "default" cells measure the package defaults, whatever the session sets
options(ggfast.raster = NULL)

# ---- args -----------------------------------------------------------------
parse_args <- function(args) {
  out <- list(sizes = "1e5,1e6,1e7", big = "1e8", split = "1e6,1e7",
              kernels = "1e6,1e7", out = file.path("bench", "results"),
              cells = "", reps = "3", skip_over = "180", single_over = "30")
  for (a in args) {
    kv <- regmatches(a, regexec("^--([a-z_]+)=(.*)$", a))[[1]]
    if (length(kv) == 3) out[[kv[2]]] <- kv[3]
  }
  num <- function(s) if (nzchar(s)) as.numeric(strsplit(s, ",")[[1]]) else numeric()
  list(sizes = num(out$sizes), big = num(out$big), split = num(out$split),
       kernels = num(out$kernels), out = out$out,
       cells = if (nzchar(out$cells)) strsplit(out$cells, ",")[[1]] else NULL,
       reps = as.integer(out$reps), skip_over = as.numeric(out$skip_over),
       single_over = as.numeric(out$single_over))
}
opt <- parse_args(commandArgs(TRUE))
dir.create(opt$out, recursive = TRUE, showWarnings = FALSE)
stamp <- format(Sys.time(), "%Y%m%d-%H%M%S")
log_file <- file.path(opt$out, sprintf("bench_%s.txt", stamp))
say <- function(...) {
  txt <- paste0(...)
  cat(txt, "\n", sep = "")
  cat(txt, "\n", sep = "", file = log_file, append = TRUE)
}
say_print <- function(x, ...) {
  txt <- capture.output(print(x, ...))
  say(paste(txt, collapse = "\n"))
}

W <- 1600L; H <- 1000L
say("# ggfast spike benchmark ", stamp)
say("R ", R.version.string, " | ggplot2 ", as.character(packageVersion("ggplot2")),
    " | ragg ", as.character(packageVersion("ragg")),
    " | scattermore ", as.character(packageVersion("scattermore")),
    " | data.table ", as.character(packageVersion("data.table")),
    " (threads=", getDTthreads(), ")",
    " | rayon threads = all cores (", parallel::detectCores(), ")")
say("Load at start: ", paste(system("uptime", intern = TRUE), collapse = ""),
    " | swap: ", paste(system("sysctl -n vm.swapusage", intern = TRUE), collapse = ""))
say("Machine: ", paste(system("sysctl -n machdep.cpu.brand_string", intern = TRUE),
                       collapse = ""), ", ",
    round(as.numeric(system("sysctl -n hw.memsize", intern = TRUE)) / 2^30), " GB")

# ---- data -----------------------------------------------------------------
make_line <- function(n) {
  set.seed(1)
  data.frame(x = seq_len(n) / n, y = cumsum(rnorm(n)))
}
make_scatter <- function(n) {
  set.seed(2)
  k <- sample.int(3L, n, replace = TRUE)
  data.frame(x = rnorm(n, c(0, 3, 1)[k], c(1, 0.6, 0.4)[k]),
             y = rnorm(n, c(0, 2, -2)[k], c(1, 0.6, 0.4)[k]),
             cl = factor(c("a", "b", "c"))[k])
}


# Cell i helper (was ggfast::density_raster_layer, removed from the package
# in phase 3): bins in Rust before ggplot2, one annotation_raster.
density_raster_layer <- function(x, y, w = 1600L, h = 1000L, parallel = FALSE,
                                 palette = grDevices::hcl.colors(256, "viridis")) {
  xr <- range(x[is.finite(x)]); yr <- range(y[is.finite(y)])
  counts <- bin2d(x, y, xr[1], xr[2], yr[1], yr[2], w, h, parallel = parallel)
  img <- ggfast:::counts_to_raster(counts, palette)
  corners <- data.frame(x = xr, y = yr)
  list(
    ggplot2::annotation_raster(img, xr[1], xr[2], yr[1], yr[2], interpolate = FALSE),
    ggplot2::geom_blank(ggplot2::aes(x = x, y = y), data = corners, inherit.aes = FALSE)
  )
}

# ---- cells ----------------------------------------------------------------
# Each cell: function(d) returning a ggplot (all reduction happens inside).
NB <- W  # M4 buckets = device width in px for pre-reduced paths
line_cells <- list(
  a_line_plain = function(d) ggplot(d, aes(x, y)) + geom_line(),
  b_line_stat_m4 = function(d) ggplot(d, aes(x, y)) + geom_line(stat = "m4"),
  c_line_pre_rust = function(d) {
    i <- m4_indices(d$x, d$y, NB)
    ggplot(data.frame(x = d$x[i], y = d$y[i]), aes(x, y)) + geom_line()
  },
  d1_line_pre_baseR = function(d) {
    i <- m4_indices_r(d$x, d$y, NB)
    ggplot(data.frame(x = d$x[i], y = d$y[i]), aes(x, y)) + geom_line()
  },
  d2_line_pre_dt = function(d) {
    i <- m4_indices_dt(d$x, d$y, NB)
    ggplot(data.frame(x = d$x[i], y = d$y[i]), aes(x, y)) + geom_line()
  },
  # geom_line_fast() as a user gets it: the package default of raster (the
  # option ggfast.raster is unset below). On this random walk raster = NA
  # draws the full line as an image.
  j_line_fast_layer = function(d) ggplot(d, aes(x, y)) + geom_line_fast(),
  # geom_line_fast() drawing its M4 rows (raster = FALSE; what
  # j_line_fast_layer measured before the raster mode existed)
  j2_line_fast_m4_rows = function(d) ggplot(d, aes(x, y)) + geom_line_fast(raster = FALSE)
)
scatter_cells <- list(
  e_pt_plain = function(d) ggplot(d, aes(x, y)) + geom_point(),
  f_pt_scattermore = function(d) ggplot(d, aes(x, y)) +
    geom_scattermore(pixels = c(W, H)),
  g1_bin2d_400x250 = function(d) ggplot(d, aes(x, y)) +
    geom_bin_2d(bins = c(400, 250)),
  g2_bin2d_1445x880 = function(d) ggplot(d, aes(x, y)) +
    geom_bin_2d(bins = c(1445, 880)),
  h_raster_in_layer = function(d) ggplot(d, aes(x, y)) + geom_point_raster(),
  i_raster_pre_rust = function(d) ggplot() +
    density_raster_layer(d$x, d$y, W, H),
  k_point_fast_layer = function(d) ggplot(d, aes(x, y)) + geom_point_fast(),
  k2_point_fast_estimate = function(d) ggplot(d, aes(x, y)) + geom_point_fast(bins = "estimate"),
  k3_point_fast_colour = function(d) ggplot(d, aes(x, y, colour = cl)) + geom_point_fast()
)
big_cells <- c("c_line_pre_rust", "i_raster_pre_rust", "j_line_fast_layer",
               "j2_line_fast_m4_rows", "k_point_fast_layer")
all_cells <- c(line_cells, scatter_cells)
if (!is.null(opt$cells)) all_cells <- all_cells[names(all_cells) %in% opt$cells]
is_line <- function(nm) nm %in% names(line_cells)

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

# ---- warm-up (untimed) ------------------------------------------------------
say("\n## Warm-up at n = 1e4 (untimed)")
local({
  dl <- make_line(1e4); ds <- make_scatter(1e4)
  for (nm in names(all_cells)) {
    render_once(all_cells[[nm]], if (is_line(nm)) dl else ds)
  }
})

# ---- plot cells -------------------------------------------------------------
results <- list()
prev <- list()  # last measured median per cell, with its size
run_cell <- function(nm, n, d) {
  rec <- data.frame(cell = nm, n = n, iters = 0L, median_s = NA_real_,
                    min_s = NA_real_, max_s = NA_real_, spread = NA_real_,
                    status = "", stringsAsFactors = FALSE)
  if (!is.null(prev[[nm]])) {
    pv <- prev[[nm]]
    k <- length(pv$t)
    proj <- if (k >= 2) {
      # affine fit through the last two measured sizes (handles fixed costs)
      slope <- max(0, (pv$t[k] - pv$t[k - 1]) / (pv$n[k] - pv$n[k - 1]))
      pv$t[k] + slope * (n - pv$n[k])
    } else pv$t[k] * n / pv$n[k]
    if (proj > opt$skip_over) {
      rec$status <- sprintf("SKIPPED (projected %.0f s)", proj)
      say(sprintf("  %-20s n=%-8g %s", nm, n, rec$status))
      return(rec)
    }
  }
  t1 <- tryCatch(render_once(all_cells[[nm]], d),
                 error = function(e) { rec$status <<- paste("ERROR:", conditionMessage(e)); NA })
  if (is.na(t1)) { say("  ", nm, " n=", n, " ", rec$status); return(rec) }
  ts <- t1
  if (t1 < opt$single_over && opt$reps > 1) {
    for (k in seq_len(opt$reps - 1)) ts <- c(ts, render_once(all_cells[[nm]], d))
    rec$status <- "ok"
  } else {
    rec$status <- "SINGLE RUN (>= 30 s)"
  }
  rec$iters <- length(ts)
  rec$median_s <- median(ts); rec$min_s <- min(ts); rec$max_s <- max(ts)
  rec$spread <- if (length(ts) > 1) (max(ts) - min(ts)) / median(ts) else NA
  if (!is.na(rec$spread) && rec$spread > 0.25) rec$status <- "ok, HIGH SPREAD"
  prev[[nm]] <<- list(t = c(prev[[nm]]$t, rec$median_s), n = c(prev[[nm]]$n, n))
  say(sprintf("  %-20s n=%-8g median %8.3f s  min %8.3f  max %8.3f  (%d it) %s",
              nm, n, rec$median_s, rec$min_s, rec$max_s, rec$iters, rec$status))
  rec
}

for (n in opt$sizes) {
  say(sprintf("\n## Plot cells, n = %g", n))
  dl <- make_line(n); ds <- make_scatter(n)
  for (nm in names(all_cells)) {
    results[[length(results) + 1]] <- run_cell(nm, n, if (is_line(nm)) dl else ds)
  }
  rm(dl, ds); invisible(gc(FALSE))
}

# ---- big size: only pre-reduced Rust paths ----------------------------------
for (n in opt$big) {
  say(sprintf("\n## Big n = %g (pre-reduced Rust paths only; other cells not run)", n))
  # plain lists (no data.frame) to avoid copies; ~1.6 GB per dataset
  for (nm in intersect(big_cells, names(all_cells))) {
    d <- if (is_line(nm)) {
      set.seed(1); y <- cumsum(rnorm(n)); list(x = seq_len(n) / n, y = y)
    } else {
      set.seed(2); k <- sample.int(3L, n, replace = TRUE)
      x <- rnorm(n, c(0, 3, 1)[k], c(1, 0.6, 0.4)[k])
      y <- rnorm(n, c(0, 2, -2)[k], c(1, 0.6, 0.4)[k]); rm(k)
      list(x = x, y = y)
    }
    invisible(gc(FALSE))
    results[[length(results) + 1]] <- run_cell(nm, n, d)
    rm(d); invisible(gc(FALSE))
  }
  for (nm in setdiff(names(all_cells), big_cells)) {
    results[[length(results) + 1]] <- data.frame(
      cell = nm, n = n, iters = 0L, median_s = NA, min_s = NA, max_s = NA,
      spread = NA, status = "NOT RUN (1e8 only for pre-reduced Rust paths)")
  }
}

res <- do.call(rbind, results)
if (!is.null(res) && nrow(res)) {
  write.csv(res, file.path(opt$out, sprintf("bench_plots_%s.csv", stamp)), row.names = FALSE)
  say("\n## Plot-cell table (seconds, wall clock, includes print() + dev.off())")
  wide <- reshape(res[c("cell", "n", "median_s")], idvar = "cell", timevar = "n",
                  direction = "wide")
  say_print(res, row.names = FALSE, digits = 4)
  say("\n## Medians, wide (s; NA = skipped/not run, see status above)")
  say_print(wide, row.names = FALSE, digits = 4)
}

# ---- time split -------------------------------------------------------------
split_cells_old <- c("a_line_plain", "b_line_stat_m4", "e_pt_plain", "h_raster_in_layer")
split_cells_new <- c("j_line_fast_layer", "j2_line_fast_m4_rows", "k_point_fast_layer",
                     "k3_point_fast_colour")
for (n in opt$split) {
  # old cells only at the first split size (a and e take 15-45 s at 1e7)
  split_cells <- if (n == opt$split[1]) c(split_cells_old, split_cells_new) else split_cells_new
  say(sprintf("\n## Time split at n = %g: ggplot_build / ggplot_gtable / draw+dev.off (median of 3, s)", n))
  dl <- make_line(n); ds <- make_scatter(n)
  sp <- do.call(rbind, lapply(intersect(split_cells, names(all_cells)), function(nm) {
    d <- if (is_line(nm)) dl else ds
    reps <- t(vapply(1:3, function(r) {
      f <- tempfile(fileext = ".png"); gc(FALSE)
      ragg::agg_png(f, width = W, height = H, res = 72)  # open first: stat_m4 reads dev width
      t0 <- proc.time()[["elapsed"]]
      p <- all_cells[[nm]](d)
      b <- ggplot_build(p)
      t1 <- proc.time()[["elapsed"]]
      g <- ggplot_gtable(b)
      t2 <- proc.time()[["elapsed"]]
      grid::grid.newpage(); grid::grid.draw(g); grDevices::dev.off()
      t3 <- proc.time()[["elapsed"]]
      unlink(f)
      c(build = t1 - t0, gtable = t2 - t1, draw = t3 - t2)
    }, numeric(3)))
    data.frame(cell = nm, n = n, build_s = median(reps[, 1]), gtable_s = median(reps[, 2]),
               draw_s = median(reps[, 3]), total_s = median(rowSums(reps)),
               rows_after_stat = nrow(layer_data(all_cells[[nm]](d))))
  }))
  say_print(sp, row.names = FALSE, digits = 4)
  write.csv(sp, file.path(opt$out, sprintf("bench_split_%s.csv", stamp)), row.names = FALSE)

  # Where inside ggplot_build does time go? Rprof of plain geom_line / geom_point.
  prof_cells <- if (n == opt$split[1]) c("a_line_plain", "e_pt_plain", "b_line_stat_m4") else character()
  for (nm in intersect(c(prof_cells, split_cells_new), names(all_cells))) {
    d <- if (is_line(nm)) dl else ds
    pf <- tempfile()
    p <- all_cells[[nm]](d)
    ragg::agg_png(tempfile(fileext = ".png"), width = W, height = H, res = 72)
    Rprof(pf, interval = 0.005)
    invisible(ggplot_build(p))
    Rprof(NULL)
    grDevices::dev.off()
    s <- summaryRprof(pf)$by.total
    keep <- grepl(paste0("compute_aesthetics|transform_df|train_position|map_position|",
                         "compute_statistic|map_statistic|compute_geom|compute_position|",
                         "finish_statistics|setup_data|add_group|train_df|map_df|",
                         "setup_layer|by_layer|ggplot_build|order|split"), rownames(s))
    say(sprintf("\n### Rprof of ggplot_build for %s at n = %g (by.total, selected ggplot2 steps)", nm, n))
    say_print(head(s[keep, c("total.time", "total.pct")], 25))
    say("Top 12 by self time:")
    say_print(head(summaryRprof(pf)$by.self[, c("self.time", "self.pct")], 12))
  }
  rm(dl, ds); invisible(gc(FALSE))
}

# ---- kernel microbenchmarks -------------------------------------------------
for (n in opt$kernels) {
  say(sprintf("\n## Kernel microbenchmark at n = %g (bench::mark, results checked equal first)", n))
  dl <- make_line(n); ds <- make_scatter(n)
  x <- dl$x; y <- dl$y
  r1 <- m4_indices(x, y, NB); r2 <- m4_indices_r(x, y, NB); r3 <- m4_indices_dt(x, y, NB)
  stopifnot(identical(r1, as.integer(r2)), identical(r1, as.integer(r3)))
  m4b <- bench::mark(
    m4_rust = m4_indices(x, y, NB),
    m4_baseR = m4_indices_r(x, y, NB),
    m4_datatable = m4_indices_dt(x, y, NB),
    check = FALSE, min_iterations = 5, max_iterations = 50, min_time = 1,
    filter_gc = FALSE
  )
  sx <- ds$x; sy <- ds$y
  xr <- range(sx); yr <- range(sy)
  args <- list(sx, sy, xr[1], xr[2], yr[1], yr[2], W, H)
  k1 <- do.call(bin2d, args)
  stopifnot(identical(k1, do.call(bin2d, c(args, parallel = TRUE))),
            identical(k1, do.call(bin2d_r, args)),
            identical(k1, do.call(bin2d_dt, args)))
  fi_mismatch <- sum(k1 != do.call(bin2d_findinterval, args))
  b2b <- bench::mark(
    bin2d_rust = bin2d(sx, sy, xr[1], xr[2], yr[1], yr[2], W, H),
    bin2d_rust_rayon = bin2d(sx, sy, xr[1], xr[2], yr[1], yr[2], W, H, parallel = TRUE),
    bin2d_baseR_tabulate = bin2d_r(sx, sy, xr[1], xr[2], yr[1], yr[2], W, H),
    bin2d_baseR_findInterval = bin2d_findinterval(sx, sy, xr[1], xr[2], yr[1], yr[2], W, H),
    bin2d_datatable = bin2d_dt(sx, sy, xr[1], xr[2], yr[1], yr[2], W, H),
    check = FALSE, min_iterations = 5, max_iterations = 50, min_time = 1,
    filter_gc = FALSE
  )
  kb <- rbind(m4b, b2b)
  tab <- data.frame(kernel = as.character(kb$expression), n = n,
                    min_ms = as.numeric(kb$min) * 1e3,
                    median_ms = as.numeric(kb$median) * 1e3,
                    max_ms = vapply(kb$time, function(t) max(as.numeric(t)), 0) * 1e3,
                    itr = kb$n_itr, gc = kb$n_gc,
                    mem_alloc_MB = as.numeric(kb$mem_alloc) / 2^20)
  say_print(tab, row.names = FALSE, digits = 4)
  say(sprintf("bin2d findInterval-variant cell mismatches vs Rust: %d", fi_mismatch))
  write.csv(tab, file.path(opt$out, sprintf("bench_kernels_%g_%s.csv", n, stamp)), row.names = FALSE)
  rm(dl, ds, x, y, sx, sy); invisible(gc(FALSE))
}
say("Load at end: ", paste(system("uptime", intern = TRUE), collapse = ""))
say("\nDone. Log: ", log_file)
