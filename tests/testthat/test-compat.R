library(ggplot2)

# ---- canaries: fail loudly if a ggplot2 contract we rely on changes --------

canary <- function(ok, contract) {
  if (!isTRUE(ok)) {
    fail(paste0("CANARY: ggplot2 ", as.character(packageVersion("ggplot2")),
                " broke contract ", contract,
                ". See R/compat-ggplot2.R; ggfast will fall back to slow paths."))
  } else succeed()
}

test_that("canary: contract probe passes on this ggplot2", {
  ggfast:::compat_reset()
  canary(ggfast:::compat_ok(), paste("probe:", ggfast:::.ggfast_state$why %||% ""))
})

test_that("canary C12: the scale list seen in setup_layer() is trained and maps as ggplot2", {
  ggfast:::compat_reset()
  canary(ggfast:::compat_draw_ok(), paste("C12:", ggfast:::.ggfast_state$draw_why %||% ""))
})

test_that("canary C13: an aesthetic added in setup_layer() reaches draw_panel(); coord$clip", {
  ggfast:::compat_reset()
  canary(ggfast:::compat_path_ink_ok(), paste("C13:", ggfast:::.ggfast_state$path_ink_why %||% ""))
})

test_that("canary C16: ggplot2 draws lines and steps with the vertices the raster mode makes", {
  ggfast:::compat_reset()
  canary(ggfast:::compat_line_ink_ok(), paste("C16:", ggfast:::.ggfast_state$line_ink_why %||% ""))
})

test_that("C16 probe notices a different expansion; failing, lines and steps draw M4 rows", {
  ggfast:::compat_reset()
  on.exit(ggfast:::compat_reset())
  real <- ggfast:::line_ink_vertices
  local({
    # "hv" and "vh" swapped
    local_mocked_bindings(line_ink_vertices = function(x, y, step = 0L, run_y = FALSE) {
      real(x, y, c(0L, 2L, 1L, 3L)[step + 1L], run_y)
    }, .package = "ggfast")
    expect_error(ggfast:::compat_line_ink_probe(), "geom_step")
  })
  local({
    # no stable sort of ties
    local_mocked_bindings(line_ink_vertices = function(x, y, step = 0L, run_y = FALSE) {
      o <- order(if (run_y) y else x, if (run_y) -x else -y)
      real(x[o], y[o], step, run_y)
    }, .package = "ggfast")
    expect_error(ggfast:::compat_line_ink_probe(), "geom_line")
  })
  local_mocked_bindings(compat_line_ink_probe = function() stop("simulated"), .package = "ggfast")
  set.seed(1)
  d <- data.frame(x = seq_len(2e4), y = cumsum(rnorm(2e4)))
  p <- ggplot(d, aes(x, y)) + geom_line_fast(raster = TRUE, n_bins = 100)
  expect_message(layer_data(p), "does not behave as expected")
  expect_identical(p@layers[[1]]$last_reduction$mode, "rows")
  # paths do not depend on C16
  p <- ggplot(d, aes(x, y)) + geom_path_fast(raster = TRUE, n_bins = 100)
  expect_no_message(layer_data(p))
  expect_identical(p@layers[[1]]$last_reduction$mode, "raster")
})

test_that("C12 failing: continuous colour and set alpha draw with geom_point()", {
  ggfast:::compat_reset()
  on.exit(ggfast:::compat_reset())
  local_mocked_bindings(compat_draw_probe = function() stop("simulated"), .package = "ggfast")
  d <- data.frame(x = rnorm(500), y = rnorm(500), z = runif(500))
  expect_message(ld <- layer_data(ggplot(d, aes(x, y, colour = z)) + geom_point_fast()),
                 "does not behave as expected")
  expect_identical(nrow(ld), 500L)
  expect_message(ld <- layer_data(ggplot(d, aes(x, y)) + geom_point_fast(alpha = 0.5)),
                 "does not behave as expected")
  expect_identical(nrow(ld), 500L)
})

test_that("canary C1/C2: setup_layer gets (data, plot) before scale training", {
  rec <- new.env(); rec$order <- character()
  StatRec <- ggproto("StatRec", Stat, required_aes = c("x", "y"),
    compute_layer = function(self, data, params, layout) {
      rec$order <- c(rec$order, "stat")
      rec$trained_at_stat <- !is.null(layout$panel_scales_x[[1]]$range$range)
      data
    })
  base <- layer(geom = GeomPoint, stat = StatRec, position = "identity", params = list())
  l <- ggproto("Rec", base, setup_layer = function(self, data, plot) {
    out <- ggproto_parent(base, self)$setup_layer(data, plot)
    rec$order <- c(rec$order, "setup")
    rec$plot_ok <- inherits(plot, "ggplot2::ggplot")
    rec$n <- nrow(data)
    rec$untrained <- is.null(plot@scales$get_scales("x")$range$range)
    rec$mapping <- names(self$computed_mapping)
    out
  })
  invisible(ggplot_build(ggplot(mtcars, aes(mpg, wt)) + l + scale_x_continuous()))
  canary(identical(rec$order, c("setup", "stat")), "C1 (setup_layer runs before the stat)")
  canary(isTRUE(rec$plot_ok), "C1 (setup_layer receives the plot)")
  canary(identical(rec$n, nrow(mtcars)), "C1 (setup_layer receives the raw layer data)")
  canary(isTRUE(rec$untrained), "C1 (scales untrained at setup_layer)")
  canary(isTRUE(rec$trained_at_stat), "C1 (scales trained before the stat)")
  canary(all(c("x", "y") %in% rec$mapping), "C2 (computed_mapping after parent setup_layer)")
})

test_that("canary C3-C6 and label attribute", {
  p <- ggplot(mtcars, aes(mpg, wt)) + scale_x_log10(limits = c(1, 100)) +
    coord_cartesian(ylim = c(2, 3)) + facet_grid(am ~ cyl)
  canary(inherits(ggfast:::compat_get_scale(p, "x"), "ScaleContinuousPosition"), "C3 (get_scales)")
  canary(isTRUE(all.equal(ggfast:::compat_scale_limits(ggfast:::compat_get_scale(p, "x")), c(0, 2))),
         "C4 (scale limits stored transformed)")
  canary(identical(ggfast:::compat_coord_limits(p, "y"), c(2, 3)), "C5 (coord limits)")
  fq <- ggfast:::compat_facet_quos(p)
  canary(identical(names(fq$rows), "am") && identical(names(fq$cols), "cyl"), "C6 (facet params)")
  canary(isTRUE(ggfast:::compat_facet_quos(ggplot() + facet_wrap(~cyl))$wrap), "C6 (facet_wrap params)")
  d <- data.frame(a = 1:2, b = 1:2); attr(d$a, "label") <- "LBL"
  canary(identical(get_labs(ggplot(d, aes(a, b)) + geom_point())$x, "LBL"),
         "label attribute as default axis title")
})

# ---- simulated missing internals: graceful, idempotent fallback ------------

walk <- function(n = 2e4) { set.seed(1); data.frame(x = seq_len(n) / n, y = cumsum(rnorm(n))) }

test_that("constructor-time fallback when the contract probe fails", {
  ggfast:::compat_reset()
  local_mocked_bindings(compat_ok = function() FALSE)
  d <- walk()
  expect_warning(l1 <- geom_line_fast(n_bins = 100), "slower fallback")
  expect_no_warning(l2 <- geom_line_fast(n_bins = 100))  # once per session
  expect_s3_class(l1$stat, "StatM4")
  ld <- layer_data(ggplot(d, aes(x, y)) + l2)
  expect_identical(ld, layer_data(ggplot(d, aes(x, y)) + geom_line(stat = "m4", n_bins = 100)))
  expect_no_warning(lp <- geom_point_fast())
  expect_s3_class(lp$geom, "GeomPointRaster")
  f <- tempfile(fileext = ".png"); ragg::agg_png(f, 600, 400)
  expect_no_error(print(ggplot(d, aes(x, y)) + l2))
  expect_no_error(print(ggplot(d, aes(x, y)) + lp))
  dev.off()
  ggfast:::compat_reset()
})

test_that("build-time fallback when an internal accessor breaks", {
  ggfast:::compat_reset()
  invisible(ggfast:::compat_ok())
  local_mocked_bindings(compat_get_scale = function(plot, aes) {
    ggfast:::compat_abort("simulated: get_scales missing")
  })
  d <- walk()
  p <- ggplot(d, aes(x, y)) + geom_line_fast(n_bins = 100)
  expect_warning(ld <- layer_data(p), "unreduced")
  expect_identical(ld, layer_data(ggplot(d, aes(x, y)) + geom_line()))  # correct, just slow
  expect_no_warning(ld2 <- layer_data(p))                               # idempotent
  expect_identical(ld2, ld)
  pp <- ggplot(d, aes(x, y)) + geom_point_fast()
  expect_no_warning(g1 <- layer_grob(pp)[[1]])
  expect_s3_class(g1, "ggfast_density_raster")
  expect_no_warning(g2 <- layer_grob(pp)[[1]])
  expect_s3_class(g2, "ggfast_density_raster")
  f <- tempfile(fileext = ".png"); ragg::agg_png(f, 600, 400)
  expect_no_error(print(pp)); dev.off()
  ggfast:::compat_reset()
})

test_that("line-family layers: stock layer when the probe fails, unreduced when an accessor breaks", {
  d <- walk()
  d$lo <- d$y - 1; d$hi <- d$y + 1; d$ay <- abs(d$y)
  cases <- list(
    list(fast = function() geom_step_fast(n_bins = 100), stock = function() geom_step(), m = aes(x, y)),
    list(fast = function() geom_area_fast(n_bins = 100), stock = function() geom_area(), m = aes(x, ay)),
    list(fast = function() geom_ribbon_fast(n_bins = 100), stock = function() geom_ribbon(),
         m = aes(x, ymin = lo, ymax = hi)),
    list(fast = function() geom_path_fast(n_bins = 100), stock = function() geom_path(), m = aes(x, y)))
  ggfast:::compat_reset()
  local({
    local_mocked_bindings(compat_ok = function() FALSE)
    expect_warning(cases[[1]]$fast(), "slower fallback")
    for (cs in cases) {
      l <- expect_no_warning(cs$fast())
      expect_identical(class(l), class(cs$stock()))
      expect_identical(layer_data(ggplot(d, cs$m) + l), layer_data(ggplot(d, cs$m) + cs$stock()))
    }
  })
  ggfast:::compat_reset()
  invisible(ggfast:::compat_ok())
  local_mocked_bindings(compat_get_scale = function(plot, aes) {
    ggfast:::compat_abort("simulated: get_scales missing")
  })
  for (i in seq_along(cases)) {
    cs <- cases[[i]]
    p <- ggplot(d, cs$m) + cs$fast()
    if (i == 1) expect_warning(ld <- layer_data(p), "unreduced") else expect_no_warning(ld <- layer_data(p))
    expect_identical(ld, layer_data(ggplot(d, cs$m) + cs$stock()))
  }
  ggfast:::compat_reset()
})

test_that("canary C9: position_stack() stacks areas as stack_panel_fast() does", {
  ggfast:::compat_reset()
  canary(ggfast:::stack_fast_ok(), "C9 (position_stack() for areas; see R/stack_fast.R)")
  ggfast:::compat_reset()
})

# ---- canary C8: the update_ggplot() hook behind ggfast_enable() ------------

test_that("canary C8: update_ggplot() hook can be added and removed", {
  ggfast:::compat_reset()
  canary(ggfast:::compat_hook_ok(), paste("C8 probe:", ggfast:::.ggfast_state$hook_why %||% ""))
  canary(identical(class(geom_line()), c("LayerInstance", "Layer", "ggproto", "gg")),
         "C8 (geom_line() returns a plain LayerInstance)")
  l <- geom_line(); pt <- geom_point()
  canary(identical(l$geom, GeomLine) && identical(l$stat, StatIdentity) &&
           identical(class(l$position), class(PositionIdentity)) &&
           identical(pt$geom, GeomPoint) && !length(pt$aes_params),
         "C8 (plain layers hold GeomLine/GeomPoint, StatIdentity, PositionIdentity)")
  canary(!ggfast:::compat_hook_taken(), "C8 (no other method for LayerInstance)")
  # the real hook: dispatch reaches it for a layer added with +
  hits <- 0L
  hook <- ggfast:::compat_hook_add(function(object, plot, ...) {
    hits <<- hits + 1L
    ggfast:::compat_hook_next()(object, plot, ...)
  })
  p <- ggplot(mtcars, aes(mpg, wt)) + geom_point() + list(geom_line())
  ggfast:::compat_hook_remove(hook)
  canary(identical(hits, 2L), "C8 (+ dispatches layers to a LayerInstance method)")
  canary(length(p@layers) == 2L, "C8 (ggplot2's Layer method adds the layer)")
  p2 <- ggplot(mtcars, aes(mpg, wt)) + geom_point()
  canary(identical(hits, 2L), "C8 (removed method is no longer called)")
  ggfast:::compat_reset()
})

# ---- C10 / C11: the binned layers -------------------------------------------

test_that("canary C10/C11: the fast binned stats give ggplot2's layer data", {
  ggfast:::compat_reset()
  for (k in c("hist", "bin2d", "hex")) {
    canary(ggfast:::bins_ok(k), paste("C10/C11 probe:", ggfast:::.ggfast_state$bins_why %||% ""))
  }
  canary(identical(class(geom_histogram()$stat), class(ggfast:::StatBinFast)) &&
           identical(class(geom_bin_2d()$stat), class(ggfast:::StatBin2dFast)) &&
           identical(class(geom_hex()$stat), class(ggfast:::StatBinhexFast)),
         "C10 (stock stats StatBin, StatBin2d, StatBinhex)")
  fp <- geom_freqpoly()
  canary(identical(fp$stat, StatBin) && identical(fp$geom, GeomPath) &&
           isTRUE(fp$stat_params$pad),
         "C10 (geom_freqpoly() is stat_bin(pad = TRUE) drawn by GeomPath)")
  canary(identical(names(formals(environment(StatBin$compute_group)$f)),
                   c("data", "scales", "binwidth", "bins", "center", "boundary", "closed",
                     "pad", "breaks", "flipped_aes", "drop")),
         "C10 (StatBin$compute_group arguments)")
  ggfast:::compat_reset()
})

test_that("canary C14: the fast count stats give ggplot2's layer data", {
  ggfast:::compat_reset()
  for (k in c("count", "sum")) {
    canary(ggfast:::bins_ok(k), paste("C14 probe:", ggfast:::.ggfast_state$bins_why %||% ""))
  }
  canary(identical(geom_bar()$stat, StatCount) && identical(geom_count()$stat, StatSum) &&
           identical(class(StatCount), class(ggfast:::StatCountFast)) &&
           identical(class(StatSum), class(ggfast:::StatSumFast)),
         "C14 (stock stats StatCount, StatSum)")
  canary(identical(names(formals(environment(StatCount$compute_group)$f)),
                   c("self", "data", "scales", "width", "flipped_aes")) &&
           identical(names(formals(environment(StatSum$compute_panel)$f)),
                     c("data", "scales")),
         "C14 (StatCount$compute_group / StatSum$compute_panel arguments)")
  canary(isTRUE(scale_x_discrete()$na.translate) &&
           isFALSE(scale_x_discrete(na.translate = FALSE)$na.translate),
         "C14 (discrete scale field na.translate)")
  ggfast:::compat_reset()
})

test_that("count layers: stock layers when the probe fails", {
  ggfast:::compat_reset()
  local_mocked_bindings(bins_ok = function(kind) FALSE)
  expect_warning(l <- geom_bar_fast(), "slower fallback")
  expect_identical(l$stat, StatCount)
  expect_no_warning(l2 <- geom_count_fast())
  expect_identical(l2$stat, StatSum)
  ggfast:::compat_reset()
})

# ---- C17: the summary layers -------------------------------------------------

test_that("canary C17: the fast summary stats give ggplot2's layer data", {
  ggfast:::compat_reset()
  for (k in c("boxplot", "summary")) {
    canary(ggfast:::bins_ok(k), paste("C17 probe:", ggfast:::.ggfast_state$bins_why %||% ""))
  }
  canary(identical(geom_boxplot()$stat, StatBoxplot) && identical(stat_summary()$stat, StatSummary) &&
           identical(class(StatBoxplot), class(ggfast:::StatBoxplotFast)) &&
           identical(class(StatSummary), class(ggfast:::StatSummaryFast)),
         "C17 (stock stats StatBoxplot, StatSummary)")
  canary(identical(names(formals(environment(StatBoxplot$compute_group)$f)),
                   c("data", "scales", "width", "na.rm", "coef", "flipped_aes",
                     "quantile.type")) &&
           identical(names(formals(environment(StatSummary$compute_panel)$f)),
                     c("data", "scales", "fun", "na.rm", "flipped_aes")),
         "C17 (StatBoxplot$compute_group / StatSummary$compute_panel arguments)")
  canary(identical(names(formals(mean_se)), c("x", "mult")) &&
           identical(names(formals(environment(StatSummary$setup_params)$f)),
                     c("data", "params")),
         "C17 (mean_se() and StatSummary$setup_params arguments)")
  ggfast:::compat_reset()
})

test_that("summary layers: stock layers when the probe fails", {
  ggfast:::compat_reset()
  local_mocked_bindings(bins_ok = function(kind) FALSE)
  expect_warning(l <- geom_boxplot_fast(), "slower fallback")
  expect_identical(l$stat, StatBoxplot)
  expect_no_warning(l2 <- stat_summary_fast())
  expect_identical(l2$stat, StatSummary)
  ggfast:::compat_reset()
})

test_that("summary layers: a stand-in row that arrives changed stops the build", {
  d <- data.frame(g = rep(c("a", "b"), 50), v = rnorm(100))
  l <- geom_boxplot_fast()
  p <- ggplot(d, aes(g, v)) + l
  local_mocked_bindings(bins_verify = function(data, stash) {
    ggfast:::compat_abort("a stand-in row reached the stat with a value the reduction did not compute")
  })
  expect_error(layer_data(p), "did not compute")
})

test_that("binned layers: stock layers when the probe fails, full data when an accessor breaks", {
  d <- data.frame(x = rnorm(500), y = rnorm(500))
  ggfast:::compat_reset()
  local({
    local_mocked_bindings(bins_ok = function(kind) FALSE)
    expect_warning(l <- geom_histogram_fast(bins = 10), "slower fallback")
    expect_identical(class(l$stat), class(StatBin))
    expect_identical(l$stat, StatBin)
    expect_no_warning(l2 <- geom_bin_2d_fast())
    expect_identical(l2$stat, StatBin2d)
    expect_identical(geom_hex_fast()$stat, StatBinhex)
  })
  ggfast:::compat_reset()
  invisible(ggfast:::compat_ok()); invisible(ggfast:::bins_ok("hist"))
  local_mocked_bindings(compat_get_scale = function(plot, aes) {
    ggfast:::compat_abort("simulated: get_scales missing")
  })
  l <- geom_histogram_fast(bins = 10)
  expect_warning(ld <- suppressMessages(layer_data(ggplot(d, aes(x)) + l)), "binned the full data")
  expect_identical(ld, suppressWarnings(layer_data(ggplot(d, aes(x)) + geom_histogram(bins = 10))))
  expect_identical(ggfast:::bins_last_build(l)$mode, "full")
  ggfast:::compat_reset()
})

test_that("binned layers: a stand-in row that arrives changed stops the build", {
  # simulates a scale that changes values on the way to the stat although
  # the reduction was told it does not (here: na.value = 0 maps NA x to 0)
  d <- data.frame(x = c(1, 2, 3, NA))
  local_mocked_bindings(compat_scale_na_value_is_na = function(sc) TRUE)
  p <- ggplot(d, aes(x)) + geom_histogram_fast(bins = 3) + scale_x_continuous(na.value = 0)
  expect_error(suppressWarnings(layer_data(p)), "stand-in row reached the stat")
})

test_that("binned layers: breaks that differ from ggplot2's send the group to ggplot2's code", {
  d <- data.frame(x = c(1, 2, 2, 3, 5))
  l <- geom_histogram_fast(bins = 3)
  local_mocked_bindings(bins_check_breaks = function(b, ref) FALSE)
  expect_message(ld <- layer_data(ggplot(d, aes(x)) + l), "did not match")
  expect_identical(ld, layer_data(ggplot(d, aes(x)) + geom_histogram(bins = 3)))
  expect_identical(ggfast:::bins_last_build(l)$stock, 1L)
})

# ---- C15: the density layers --------------------------------------------------

test_that("canary C15: the fast density stats give ggplot2's layer data", {
  ggfast:::compat_reset()
  for (k in c("density", "density2d", "density2d_filled")) {
    canary(ggfast:::dens_ok(k), paste("C15 probe:", ggfast:::.ggfast_state$dens_why %||% ""))
  }
  canary(identical(names(formals(environment(StatDensity$compute_group)$f)),
                   c("data", "scales", "bw", "adjust", "kernel", "n", "trim", "na.rm",
                     "bounds", "flipped_aes")),
         "C15 (StatDensity$compute_group arguments)")
  canary(identical(names(formals(environment(StatDensity2d$compute_group)$f)),
                   c("data", "scales", "na.rm", "h", "adjust", "n", "...")),
         "C15 (StatDensity2d$compute_group arguments)")
  canary(identical(names(formals(getS3method("density", "default")))[1:6],
                   c("x", "bw", "adjust", "kernel", "weights", "window")),
         "C15 (stats::density.default arguments)")
  ggfast:::compat_reset()
})

test_that("density layers: stock layers when the probe fails", {
  ggfast:::compat_reset()
  local({
    local_mocked_bindings(dens_ok = function(kind) FALSE)
    expect_warning(l <- geom_density_fast(), "slower fallback")
    expect_identical(l$stat, StatDensity)
    expect_no_warning(l2 <- geom_density_2d_fast())
    expect_identical(l2$stat, StatDensity2d)
    expect_identical(geom_density_2d_filled_fast()$stat, StatDensity2dFilled)
  })
  ggfast:::compat_reset()
})

test_that("canary C20: a ggfast_source() reaches setup_layer() as plot data", {
  ggfast:::compat_reset()
  canary(ggfast:::compat_source_ok(), paste("C20:", ggfast:::.ggfast_state$source_why %||% ""))
})

test_that("C20 failing: ggfast_source() data is read whole, with a message", {
  for (p in c("duckdb", "DBI", "dplyr", "dbplyr")) skip_if_not_installed(p)
  con <- DBI::dbConnect(duckdb::duckdb())
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
  DBI::dbWriteTable(con, "t", data.frame(x = c(1, 2, 2), y = 1:3))
  src <- ggfast_source(dplyr::tbl(con, "t"))
  ggfast:::compat_reset()
  on.exit(ggfast:::compat_reset(), add = TRUE)
  assign("source_ok", FALSE, envir = ggfast:::.ggfast_state)
  expect_message(p <- ggplot(src, aes(x)) + geom_bar_fast(), "reads every row")
  expect_s3_class(p@data, "data.frame")
  expect_equal(layer_data(p)$count, c(1, 2))
})

# ---- canaries C18 / C19: the small-mark layers ------------------------------

test_that("canary C18: position_stack() stacks bars as stack_bars_fast() does", {
  ggfast:::compat_reset()
  canary(ggfast:::stack_fast_ok("bars"), "C18 (position_stack() for bars; see R/stack_fast.R)")
  ggfast:::compat_reset()
})

test_that("canary C19: the stock rect, segment and rug grobs are what the images draw", {
  ggfast:::compat_reset()
  canary(ggfast:::compat_marks_ok(), paste0("C19 (", ggfast:::.ggfast_state$marks_why %||% "",
                                            "; see compat_marks_probe())"))
  ggfast:::compat_reset()
})
