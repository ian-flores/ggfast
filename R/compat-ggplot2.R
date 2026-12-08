# All access to ggplot2 internals or undocumented-for-extension behaviour
# lives in this file. Everything else in the package uses exported API.
#
# Contracts relied on (checked once per session by compat_ok(), and by the
# canary tests in tests/testthat/test-compat.R):
#  C1 A layer instance returned by ggplot2::layer() can be subclassed with
#     ggproto(), and its setup_layer(self, data, plot) method is called by
#     ggplot_build() once per build, with the raw layer data and the plot,
#     BEFORE scales are trained. (Layer-class docs: "not intended for
#     extension".)
#  C2 After the parent setup_layer(), self$computed_mapping holds the
#     combined mapping (documented field) and may be replaced.
#  C3 plot@scales$get_scales(aes) returns the user-added scale or NULL
#     (ScalesList method, undocumented).
#  C4 A continuous scale's $limits field holds the user limits in transformed
#     space (undocumented field); $get_transformation() is documented.
#  C5 plot@coordinates$limits is list(x =, y =) in data units (shown in the
#     Coord docs' example constructor).
#  C6 plot@facet$params holds facet quosures in $facets (wrap) or $rows /
#     $cols (grid) (params field documented; names are a convention).
#  C7 attr(data, "layout") set by the parent setup_layer must be preserved.
#  C8 (ggfast_enable() only) ggplot2::update_ggplot() is an exported S7
#     generic, documented as the place to add methods for objects added
#     with `+` (its help page registers one with S7::method<-). Dispatch is
#     on the S3 class of the added object, so a method for "LayerInstance"
#     runs before ggplot2's own method for "Layer". S7 has no function to
#     remove a method: compat_hook_remove() deletes the entry from the
#     generic's methods table (S7 property @methods: an environment per
#     dispatch argument keyed by class name; layout undocumented). Checked
#     by compat_hook_probe(), which registers and removes a method for a
#     class of its own.
#  C9 (geom_area_fast() only) PositionStack$compute_panel() stacks area data
#     (ymin / ymax, no width) per x position as R/stack_fast.R replicates in
#     vectorised form. Checked once per session by stack_fast_ok(); if it
#     fails, the stock position is used (same picture, slower).
#  C10 (binned layers only) The fast stats mirror ggplot2 4.0's internal
#     binning code: compute_bins(), bins(), bin_breaks_width(),
#     bin_breaks_bins(), bin_vector() / bin_out(), inner_runs(), the
#     tapply_df() step of StatSummary2d$compute_group(), hexBinSummarise()
#     (with hexbin 1.28's hexbin() and hcell2xy()) and scales::zero_range().
#     The breaks are checked at every build against ggplot2's own
#     StatBin$compute_group() on the scale range (bins_check_breaks());
#     the whole output once per session and layer by bins_ok(), which
#     compares layer_data() of the fast and stock layers on a probe plot. If
#     the probe fails, that fast binned layer is the stock layer. The
#     "hist" probe also checks geom_freqpoly() (GeomPath + StatBin, pad = TRUE).
#  C11 (binned layers only) The reduction adds a column to the layer data in
#     setup_layer() and an aesthetic (ggfast_cell, no scale) to
#     computed_mapping (C2); compute_aesthetics() evaluates it into a column
#     that reaches Stat$compute_layer() unchanged; the layer's
#     compute_aesthetics(data, plot) can be overridden like setup_layer()
#     (C1) and is called once per build after the layout is set up;
#     Layer$compute_statistic() passes a stat_params entry named in the
#     stat's compute_group() formals on to compute_group(); and a continuous
#     position scale without limits and with na.value NA does not change
#     finite or infinite values in map_position(). Also checked by bins_ok();
#     at every build the stat checks each stand-in row's values
#     (bins_verify()). Fields read from a user scale: $limits (NULL when not
#     set) and $na.value (C4).
#  C12 (geom_point_fast() with a continuous colour, or a set or mapped
#     size / alpha / shape / stroke / fill) The ScalesList in plot@scales
#     that setup_layer() receives (C1) is the object ggplot_build() later
#     adds default scales to, trains and sets palettes on (it is not copied
#     after setup_layer()), so the colour, fill, size and alpha scales can
#     be looked up in it when the panel is drawn
#     (ScalesList$get_scales(), C3). A scale's $map(x) maps transformed
#     values as map_df() does, $get_limits() gives its limits in
#     transformed space, $oob(x, range =) is its out-of-bounds function and
#     $na.value its colour for missing values (fields and methods listed in
#     the Scale-class docs; only the identity of the list is undocumented).
#     Checked once per session by compat_draw_ok(); if it fails, those
#     layers draw with geom_point() (one message). geom_point_fast()'s count
#     images (bins = "panel") look up the fill or alpha scale in the same
#     list to colour counts binned again at draw time; if C12 fails they are
#     not binned again (the image is scaled to the panel instead).
#  C13 (geom_path_fast() raster mode) An aesthetic added to computed_mapping
#     in setup_layer() (C2) is evaluated into a column that reaches
#     Geom$draw_panel() unchanged, next to ggplot2's group column, and a
#     draw_panel() parameter passed in the layer's params reaches it. The
#     coord passed to draw_panel() has a $clip field ("on" unless the user
#     sets clip; argument of coord_cartesian(), field undocumented).
#     Checked once per session by compat_path_ink_ok(); if it fails, the
#     layer draws its reduced rows (one message). geom_line_fast() and
#     geom_step_fast() use the same mechanism for their raster mode.
#  C14 (count layers only: geom_bar_fast(), geom_count_fast()) The count
#     stats rely on C11 and on ggplot2 4.0's StatCount and StatSum:
#     StatCount$compute_group() sums data$weight per distinct x (rowsum())
#     and StatSum$compute_panel() sums it per combination of the aesthetic
#     columns, so stand-in rows whose weights are replaced by the sums of
#     the rows they stand for give the same counts; StatCount$setup_params()
#     takes the bar width from resolution() of the layer's positions, which
#     depends only on their distinct values; Stat$compute_layer() removes
#     rows whose position is not finite (and reports how many) before the
#     stat; a discrete position scale maps every value, NA included unless
#     its $na.translate field (undocumented) is FALSE, to a position. Checked
#     once per session by bins_ok("count") and bins_ok("sum") (layer_data()
#     of the fast and stock layers on probe plots); if a probe fails, that
#     layer is the stock layer.
#  C15 (density layers only) The fast density stats mirror ggplot2 4.0's
#     StatDensity$compute_group(), compute_density(), fit_data_to_bounds(),
#     precompute_bw() and reflect_density(), stats::density.default()
#     (R >= 4.2: BinDist, the 2n FFT grid, approx()), bw.nrd0(), bw.nrd(),
#     quantile(type = 7) and var(), and StatDensity2d$compute_group() with
#     precompute_2d_bw(), MASS::kde2d() and MASS::bandwidth.nrd(). They use
#     the stand-in reduction of C11 (bins_reduce()) and leave the contours
#     to StatDensity2d$compute_layer(). Checked once per session and layer
#     by dens_ok(), which compares layer_data() of the fast and stock layers
#     on probe plots within dens_close(); if the probe fails, that fast
#     density layer is the stock layer.
#  C16 (geom_line_fast() / geom_step_fast() raster mode) The vertices
#     ggplot2 draws for a line or step, which the raster mode reproduces
#     in Rust instead of letting ggplot2 make them: GeomLine$setup_data()
#     sorts the rows by PANEL, group and x (order(), stable, NA last;
#     with orientation = "y" by y), before handle_na() drops the rows
#     outside the first and last complete row of each group; GeomStep
#     drops those rows in data order and then, per group, stairstep()
#     sorts by x and makes the stair vertices ("hv": (x1, y1), then
#     (x[k], y[k-1]), (x[k], y[k]); "vh": (x[k-1], y[k]), (x[k], y[k]);
#     "mid": (m, y[k-1]), (m, y[k]) with m = x[k-1] + (x[k] - x[k-1]) / 2,
#     then (x[n], y[n]); orientation "y" swaps x and y and "hv" / "vh").
#     stairstep() is internal. Checked once per session by
#     compat_line_ink_ok(), which compares the polyline ggplot2 draws for
#     small lines and steps (ties, missing values, every direction, both
#     orientations) with line_ink_vertices(), the R statement of the rules
#     the kernel follows; if it fails, lines and steps draw their M4 rows
#     (one message).
#  C17 (summary layers only: geom_boxplot_fast(), stat_summary_fast()) The
#     summary stats rely on C11 and on ggplot2 4.0's StatBoxplot and
#     StatSummary. StatBoxplot: without weights, compute_group() takes R's
#     quantile(type = 7) of y, the outliers beyond coef * IQR and the
#     whisker ends from all rows of the group, and from x only its range,
#     its number of distinct values and data$width; setup_params() takes
#     the orientation from has_flipped_aes() (which looks at whether x or
#     y is constant within groups) and the default width from resolution()
#     of all x values (recomputed from the stored values for a continuous
#     x). StatSummary: compute_panel(data, scales, fun, na.rm, flipped_aes)
#     calls fun(df) once per group and x value (summarise_by_x()) and keeps
#     the columns constant within each; setup_params() takes the orientation
#     from has_flipped_aes(data, params) and builds `fun` with
#     make_summary_fun() from fun.data / fun / fun.min / fun.max /
#     fun.args, which call mean_se(), base functions and Hmisc's
#     smean.sdl(), smean.cl.normal() and smedian.hilow() (mirrored in
#     summ_row()). Stat$compute_panel() binds the first row's constant
#     columns to each group's result. Checked once per session by
#     bins_ok("boxplot") and bins_ok("summary") (layer_data() of the fast and
#     stock layers on probe plots with exact sums); if a probe fails, that
#     layer is the stock layer. At every build the stand-in rows are checked
#     as in C11, every cell must reach the stat in one group (summ_slots())
#     and stat_summary()'s orientation must be the one the reduction
#     assumed.
#  C20 (ggfast_source() only) Plot or layer data that is not a data frame
#     reaches Layer$setup_layer() unchanged: ggplot() and layer() call the
#     fortify() generic (ggfast's method for class "ggfast_source" returns
#     the object), Layer$layer_data() returns it as unrowname() leaves an
#     object without dimnames alone, and Layer$setup_layer() only adds the
#     "layout" attribute. The build then works with such plot data, facets
#     included, when every layer's setup_layer() returns a data frame: the
#     layout uses only the names() of the plot data, which are NULL here
#     (unrowname() and the facet code are internal). Checked once per
#     session by compat_source_ok(); if it fails, fortify() reads the whole
#     source into a data frame, with a message, as ggplot2 does for a lazy
#     table.
#  C18 (geom_col_fast(), and stacked bars switched by ggfast_enable())
#     PositionStack$compute_panel() stacks bar data (xmin / xmax from
#     GeomBar$setup_data()) per sign through collide(): rows sorted by xmin
#     and -group (group with reverse), a warning when the x intervals
#     overlap, pos_stack() per run of one xmin (cumsum() of y with NA as 0,
#     divided by the run's absolute total for position_fill()), rows back
#     in their original order. stack_bars_fast() replicates it (collide()
#     and pos_stack() are internal). Checked once per session by
#     stack_fast_ok("bars"), which compares the two (and their warnings)
#     on a probe; if it fails, the stock position is used.
#  C19 (geom_segment_fast(), geom_spoke_fast(), geom_rug_fast(),
#     geom_rect_fast(), geom_tile_fast(), geom_col_fast()) The image these
#     layers draw reproduces the grobs of the stock draw_panel() methods on
#     a linear coord: GeomRect draws rectGrob(xmin, ymax, width = xmax -
#     xmin, height = ymax - ymin, just = c("left", "top")) from
#     coord$transform() with fill fill_alpha(fill, alpha) and border colour
#     colour; GeomSegment draws segmentsGrob(x, y, xend, yend) after
#     remove_missing(), colour alpha(colour, alpha), lwd linewidth * .pt;
#     GeomRug draws for sides b, t, l, r (in that order) segments from the
#     panel edge (0 or 1 npc) to `length` inside it. A geom's draw_panel()
#     receives the parameters its formals name (documented). Checked once
#     per session by compat_marks_ok(), which compares the stock grobs
#     with what the image layers draw on probe plots; if it fails, the
#     image layers draw with the stock geoms (one message).
#  geom_area_fast() also relies on stat_align() leaving a panel with one
#  group unchanged and aligning several groups at the union of their x
#  values (documented behaviour); the band-boundary tests in
#  tests/testthat/test-area-fast.R compare against the full stock stack.
# If a contract fails, accessors signal a condition of class
# "ggfast_compat_error"; the layers then fall back to a slower but correct
# path with one warning per session.

.ggfast_state <- new.env(parent = emptyenv())

compat_min_ggplot2 <- "4.0.0"

compat_abort <- function(what, parent = NULL) {
  rlang::abort(paste0("ggplot2 internal contract failed: ", what),
               class = "ggfast_compat_error", parent = parent)
}

compat_guard <- function(what, expr) {
  tryCatch(expr, error = function(e) compat_abort(what, parent = e))
}

# One warning per session (idempotent): repeated fallbacks stay silent.
compat_warn_once <- function(detail) {
  if (isTRUE(.ggfast_state$warned)) return(invisible(FALSE))
  .ggfast_state$warned <- TRUE
  cli::cli_warn(c(
    "ggfast could not use its fast path with ggplot2 {as.character(utils::packageVersion('ggplot2'))}; using a slower fallback.",
    "i" = detail,
    "i" = "This warning is shown once per session."))
  invisible(TRUE)
}

# One message per session per topic.
inform_once <- function(topic, msg) {
  key <- paste0("informed_", topic)
  if (isTRUE(.ggfast_state[[key]])) return(invisible(FALSE))
  .ggfast_state[[key]] <- TRUE
  cli::cli_inform(c(msg, "i" = "This message is shown once per session."))
  invisible(TRUE)
}

compat_reset <- function() {
  rm(list = ls(.ggfast_state, all.names = TRUE), envir = .ggfast_state)
  invisible()
}

# --- accessors --------------------------------------------------------------

compat_extend_layer <- function(base, class, ...) {
  ggplot2::ggproto(class, base, ...)
}

compat_parent_setup_layer <- function(base, self, data, plot) {
  out <- compat_guard("Layer$setup_layer(data, plot)",
                      ggplot2::ggproto_parent(base, self)$setup_layer(data, plot))
  # a ggfast_source() (R/sources.R): collected unless the layer reads it in
  # batches
  source_setup_layer(self, out, plot)
}

compat_get_scale <- function(plot, aes) {
  compat_guard("plot@scales$get_scales()", plot@scales$get_scales(aes))
}

# Breaks and labels a continuous scale's legend shows when trained on
# `range` (counts, untransformed), computed on a clone ($clone(), $train(),
# $get_limits(), $get_breaks(), $get_labels() and $get_transformation(),
# listed in the Scale-class docs). Labels are formatted from all breaks and
# breaks outside the limits dropped, as ggplot2's guides do. NULL if that
# fails.
compat_scale_guide_text <- function(sc, range) {
  tryCatch({
    s <- sc$clone()
    tr <- s$get_transformation()
    s$train(if (is.null(tr)) range else tr$transform(range))
    b <- s$get_breaks()
    lab <- s$get_labels(b)
    lim <- s$get_limits()
    keep <- is.finite(b) & b >= min(lim) & b <= max(lim)
    list(b[keep], lab[keep])
  }, error = function(e) NULL)
}

# Resolve a layer's data the way ggplot_build() does (Layer$layer_data,
# listed in the Layer-class docs): plot data, the layer's own data frame, or
# the result of its data function applied to the plot data.
compat_layer_data <- function(layer, plot_data) {
  compat_guard("Layer$layer_data()", layer$layer_data(plot_data))
}

# Adds a default scale to this build's (cloned) scale list. ScalesList$add is
# undocumented (C3).
compat_add_scale <- function(plot, scale) {
  compat_guard("plot@scales$add()", plot@scales$add(scale))
  invisible()
}

compat_scale_transformation <- function(sc) {
  if (is.null(sc)) return(NULL)
  compat_guard("Scale$get_transformation()", sc$get_transformation())
}

compat_scale_limits <- function(sc) {
  if (is.null(sc)) return(NULL)
  lim <- compat_guard("Scale$limits", sc$limits)
  if (is.numeric(lim) && length(lim) == 2) as.double(lim) else NULL
}

# TRUE if the scale has no user limits (C4: NULL field when not set).
compat_scale_limits_unset <- function(sc) {
  if (is.null(sc)) return(TRUE)
  is.null(compat_guard("Scale$limits", sc$limits))
}

compat_scale_na_value_is_na <- function(sc) {
  if (is.null(sc)) return(TRUE)
  v <- compat_guard("Scale$na.value", sc$na.value)
  length(v) == 1L && is.na(v)
}

# A discrete scale's $na.translate (C14): FALSE when NA values become
# missing (and their rows are removed) instead of a position of their own.
compat_scale_na_translate <- function(sc) {
  if (is.null(sc)) return(TRUE)
  v <- compat_guard("Scale$na.translate", sc$na.translate)
  !isFALSE(v)
}

# The stock compute_aesthetics of a layer extended with compat_extend_layer()
# (C11), unguarded like compat_parent_setup_layer_plain(): errors in the
# user's mapping stay ggplot2's.
compat_parent_compute_aesthetics <- function(base, self, data, plot) {
  ggplot2::ggproto_parent(base, self)$compute_aesthetics(data, plot)
}

compat_coord_limits <- function(plot, aes) {
  lim <- compat_guard("Coord$limits", plot@coordinates$limits[[aes]])
  if (is.numeric(lim) && length(lim) == 2) as.double(lim) else NULL
}

compat_coord_is_flipped <- function(plot) inherits(plot@coordinates, "CoordFlip")
compat_coord_is_linear <- function(plot) {
  compat_guard("Coord$is_linear()", isTRUE(plot@coordinates$is_linear()))
}

compat_facet_quos <- function(plot) {
  p <- compat_guard("Facet$params", plot@facet$params)
  q <- c(p$facets, p$rows, p$cols)
  if (length(q) && !all(vapply(q, rlang::is_quosure, logical(1)))) {
    compat_abort("Facet$params facets/rows/cols are not quosures")
  }
  list(all = q, rows = p$rows, cols = p$cols, wrap = !is.null(p$facets),
       nrow = p$nrow, ncol = p$ncol, free_x = isTRUE(p$free$x),
       free_y = isTRUE(p$free$y))
}

# --- static + dynamic contract check, cached per session --------------------

compat_ok <- function() {
  if (!is.null(.ggfast_state$ok)) return(.ggfast_state$ok)
  ok <- tryCatch(compat_probe(), error = function(e) {
    .ggfast_state$why <- conditionMessage(e)
    FALSE
  })
  .ggfast_state$ok <- isTRUE(ok)
  .ggfast_state$ok
}

compat_probe <- function() {
  if (utils::packageVersion("ggplot2") < compat_min_ggplot2) {
    stop("ggplot2 >= ", compat_min_ggplot2, " required")
  }
  stopifnot(
    is.list(ggplot2::facet_wrap(~a)$params$facets),
    rlang::is_quosure(ggplot2::facet_grid(a ~ b)$params$rows[[1]]),
    identical(ggplot2::coord_cartesian(xlim = c(1, 2))$limits$x, c(1, 2)),
    is.function(ggplot2::scale_x_log10()$get_transformation()$transform),
    identical(as.double(ggplot2::scale_x_continuous(limits = c(1, 2))$limits), c(1, 2))
  )
  # dynamic: setup_layer is called with (data, plot) before scale training
  rec <- new.env()
  base <- ggplot2::layer(geom = ggplot2::GeomBlank, stat = ggplot2::StatIdentity,
                         position = "identity", params = list())
  probe <- compat_extend_layer(base, "GgfastProbe",
    setup_layer = function(self, data, plot) {
      out <- ggplot2::ggproto_parent(base, self)$setup_layer(data, plot)
      sc <- plot@scales$get_scales("x")
      rec$called <- TRUE
      rec$is_plot <- inherits(plot, "ggplot2::ggplot")
      rec$untrained <- is.null(sc) || is.null(sc$range$range)
      rec$mapping <- !is.null(self$computed_mapping$x)
      rec$layout_attr <- identical(attr(out, "layout"), self$layout)
      out
    })
  p <- ggplot2::ggplot(data.frame(x = c(1, 2), y = c(1, 2)), ggplot2::aes(x, y)) +
    probe + ggplot2::scale_x_continuous()
  invisible(ggplot2::ggplot_build(p))
  stopifnot(isTRUE(rec$called), isTRUE(rec$is_plot), isTRUE(rec$untrained),
            isTRUE(rec$mapping), isTRUE(rec$layout_attr))
  TRUE
}

# --- the hook behind ggfast_enable() (C8) -----------------------------------

compat_hook_signature <- function(cls) {
  list(S7::new_S3_class(cls), ggplot2::class_ggplot)
}

compat_hook_table <- function() S7::prop(ggplot2::update_ggplot, "methods")

# Registers fun as the update_ggplot() method for (cls, ggplot). Run from an
# environment without a package name, so S7 does not also record the method
# in ggfast's list of methods to register again when ggplot2 is reloaded.
compat_hook_register <- function(cls, fun) {
  where <- new.env(parent = emptyenv())
  do.call(S7::`method<-`,
          list(ggplot2::update_ggplot, compat_hook_signature(cls), fun),
          envir = where)
  invisible()
}

# Adds fun for (cls, ggplot); returns what compat_hook_remove() needs to put
# the methods table back exactly as it was.
compat_hook_add <- function(fun, cls = "LayerInstance") {
  tbl <- compat_hook_table()
  inner <- get0(cls, envir = tbl, inherits = FALSE)
  before <- if (is.environment(inner)) ls(inner, all.names = TRUE) else NULL
  compat_hook_register(cls, fun)
  now <- get0(cls, envir = tbl, inherits = FALSE)
  keys <- setdiff(ls(now, all.names = TRUE), before)
  if (length(keys) != 1L) compat_abort("S7 methods table layout (update_ggplot)")
  list(cls = cls, created = is.null(inner), keys = keys)
}

compat_hook_remove <- function(hook) {
  tbl <- compat_hook_table()
  if (hook$created) {
    rm(list = hook$cls, envir = tbl)
  } else {
    inner <- get0(hook$cls, envir = tbl, inherits = FALSE)
    if (is.environment(inner)) rm(list = intersect(hook$keys, ls(inner, all.names = TRUE)), envir = inner)
  }
  invisible()
}

# ggplot2's own method for adding a layer.
compat_hook_next <- function() {
  S7::method(ggplot2::update_ggplot, compat_hook_signature("Layer"))
}

# A method for (LayerInstance, ggplot) that ggfast did not register: some
# other package hooks layer addition, so leave it alone.
compat_hook_taken <- function() {
  inner <- get0("LayerInstance", envir = compat_hook_table(), inherits = FALSE)
  is.environment(inner) && length(ls(inner, all.names = TRUE)) > 0L
}

# Checks C8 once per session: the generic, the next method, and that a
# method registered for a probe class is used for an object whose class
# starts with it, and is gone after compat_hook_remove().
compat_hook_ok <- function() {
  if (!is.null(.ggfast_state$hook_ok)) return(.ggfast_state$hook_ok)
  ok <- tryCatch(compat_hook_probe(), error = function(e) {
    .ggfast_state$hook_why <- conditionMessage(e)
    FALSE
  })
  .ggfast_state$hook_ok <- isTRUE(ok)
  .ggfast_state$hook_ok
}

compat_hook_probe <- function() {
  if (!compat_ok()) stop(.ggfast_state$why %||% "ggplot2 contract check failed")
  gen <- ggplot2::update_ggplot
  stopifnot(inherits(gen, "S7_generic"),
            identical(S7::prop(gen, "dispatch_args"), c("object", "plot")),
            is.environment(compat_hook_table()),
            is.function(compat_hook_next()))
  tbl <- compat_hook_table()
  before <- ls(tbl, all.names = TRUE)
  cls <- "ggfast_hook_probe"
  if (cls %in% before) stop("probe class already registered")
  rec <- new.env()
  hook <- compat_hook_add(function(object, plot, ...) {
    rec$hit <- TRUE
    plot
  }, cls)
  on.exit(if (cls %in% ls(tbl, all.names = TRUE)) rm(list = cls, envir = tbl))
  obj <- structure(list(), class = c(cls, "LayerInstance", "Layer", "ggproto", "gg"))
  out <- ggplot2::update_ggplot(obj, ggplot2::ggplot(), "probe")
  stopifnot(isTRUE(rec$hit), inherits(out, "ggplot2::ggplot"))
  compat_hook_remove(hook)
  stopifnot(identical(ls(tbl, all.names = TRUE), before))
  rec$hit <- FALSE
  try(ggplot2::update_ggplot(obj, ggplot2::ggplot(), "probe"), silent = TRUE)
  stopifnot(!isTRUE(rec$hit))
  TRUE
}

# --- scales at draw time (C12) ----------------------------------------------

compat_scales_list <- function(plot) compat_guard("plot@scales", plot@scales)

compat_list_scale <- function(scales, aes) {
  compat_guard("ScalesList$get_scales()", scales$get_scales(aes))
}

compat_scale_map <- function(sc, x) compat_guard("Scale$map()", sc$map(x))

compat_scale_get_limits <- function(sc) compat_guard("Scale$get_limits()", sc$get_limits())

compat_scale_oob <- function(sc, x, range) {
  compat_guard("Scale$oob()", sc$oob(x, range = range))
}

compat_scale_na_value <- function(sc) compat_guard("Scale$na.value", sc$na.value)

compat_draw_ok <- function() {
  if (!is.null(.ggfast_state$draw_ok)) return(.ggfast_state$draw_ok)
  ok <- tryCatch(compat_draw_probe(), error = function(e) {
    .ggfast_state$draw_why <- conditionMessage(e)
    FALSE
  })
  .ggfast_state$draw_ok <- isTRUE(ok)
  .ggfast_state$draw_ok
}

# C12: the scale list seen in setup_layer() is the one trained by the build;
# its colour, size and alpha scales map (their map() applies the oob) exactly
# as the stock layer data; default scales added later by ggplot2 are found in
# it too; a position scale's oob censors.
compat_draw_probe <- function() {
  if (!compat_ok()) stop(.ggfast_state$why %||% "ggplot2 contract check failed")
  rec <- new.env()
  base <- ggplot2::layer(geom = ggplot2::GeomPoint, stat = ggplot2::StatIdentity,
                         position = "identity", params = list(na.rm = TRUE))
  probe <- compat_extend_layer(base, "GgfastDrawProbe",
    setup_layer = function(self, data, plot) {
      out <- ggplot2::ggproto_parent(base, self)$setup_layer(data, plot)
      rec$scales <- plot@scales
      out
    })
  d <- data.frame(x = 1:5, y = 1:5, z = c(1, 10, 100, NA, 5))
  p <- ggplot2::ggplot(d, ggplot2::aes(x, y, colour = z)) + probe +
    ggplot2::scale_colour_continuous(transform = "log10", limits = c(1, 50))
  b <- ggplot2::ggplot_build(p)
  sc <- rec$scales$get_scales("colour")
  stopifnot(identical(sc, b$plot@scales$get_scales("colour")))
  got <- sc$map(sc$oob(log10(d$z), range = sc$get_limits()))
  stopifnot(identical(got, b$data[[1]]$colour), identical(got[3], sc$na.value))
  p2 <- ggplot2::ggplot(d, ggplot2::aes(x, y, colour = z)) + probe +
    ggplot2::scale_x_continuous(limits = c(2, 4))
  b2 <- ggplot2::ggplot_build(p2)
  sc2 <- rec$scales$get_scales("colour")
  stopifnot(!is.null(sc2), identical(sc2, b2$plot@scales$get_scales("colour")),
            identical(sc2$map(d$z), b2$data[[1]]$colour))
  sx <- rec$scales$get_scales("x")
  stopifnot(identical(sx$oob(c(1, 3, 5), range = c(2, 4)), c(NA, 3, NA)))
  # the same for size and alpha scales (default ones and one with a
  # transformation and limits)
  p3 <- ggplot2::ggplot(d, ggplot2::aes(x, y, size = z, alpha = z)) + probe +
    ggplot2::scale_alpha_continuous(transform = "log10", limits = c(1, 50))
  b3 <- ggplot2::ggplot_build(p3)
  ss <- rec$scales$get_scales("size")
  sa <- rec$scales$get_scales("alpha")
  stopifnot(!is.null(ss), identical(ss, b3$plot@scales$get_scales("size")),
            identical(ss$map(d$z), b3$data[[1]]$size),
            identical(sa$map(log10(d$z)), b3$data[[1]]$alpha))
  # and for a default continuous fill scale
  p4 <- ggplot2::ggplot(d, ggplot2::aes(x, y, fill = z)) + probe
  b4 <- ggplot2::ggplot_build(p4)
  sf <- rec$scales$get_scales("fill")
  stopifnot(!is.null(sf), identical(sf, b4$plot@scales$get_scales("fill")),
            identical(sf$map(d$z), b4$data[[1]]$fill))
  TRUE
}

# The stock setup_layer of a layer extended with compat_extend_layer(),
# without compat_guard(): errors from the user's data stay ggplot2's.
compat_parent_setup_layer_plain <- function(base, self, data, plot) {
  ggplot2::ggproto_parent(base, self)$setup_layer(data, plot)
}

# --- geom_path_fast() raster mode (C13) --------------------------------------

compat_coord_clip <- function(coord) compat_guard("Coord$clip", coord$clip)

compat_path_ink_ok <- function() {
  if (!is.null(.ggfast_state$path_ink_ok)) return(.ggfast_state$path_ink_ok)
  ok <- tryCatch(compat_path_ink_probe(), error = function(e) {
    .ggfast_state$path_ink_why <- conditionMessage(e)
    FALSE
  })
  .ggfast_state$path_ink_ok <- isTRUE(ok)
  .ggfast_state$path_ink_ok
}

# C13: an aesthetic added in setup_layer() reaches draw_panel() with the
# group column and the layer's own draw_panel() parameter; coord$clip.
compat_path_ink_probe <- function() {
  if (!compat_ok()) stop(.ggfast_state$why %||% "ggplot2 contract check failed")
  rec <- new.env()
  GeomProbe <- ggplot2::ggproto("GgfastInkProbe", ggplot2::GeomPath,
    draw_panel = function(self, data, panel_params, coord, probe_param = NULL) {
      rec$data <- data
      rec$param <- probe_param
      rec$clip <- coord$clip
      grid::nullGrob()
    })
  base <- ggplot2::layer(geom = GeomProbe, stat = "identity", position = "identity",
                         params = list(probe_param = "p"))
  probe <- compat_extend_layer(base, "GgfastInkProbeLayer",
    setup_layer = function(self, data, plot) {
      out <- ggplot2::ggproto_parent(base, self)$setup_layer(data, plot)
      out$.probe_id <- seq_len(nrow(out)) * 10L
      mp <- self$computed_mapping
      mp$ggfast_probe <- rlang::quo(.probe_id)
      self$computed_mapping <- mp
      out
    })
  d <- data.frame(x = 1:4, y = 1:4, g = c("a", "a", "b", "b"))
  p <- ggplot2::ggplot(d, ggplot2::aes(x, y, colour = g)) + probe
  ggplot2::layer_grob(p)
  stopifnot(identical(rec$data$ggfast_probe, c(10L, 20L, 30L, 40L)),
            identical(rec$data$group, c(1L, 1L, 2L, 2L)),
            identical(rec$param, "p"), identical(rec$clip, "on"))
  ggplot2::layer_grob(p + ggplot2::coord_cartesian(clip = "off"))
  stopifnot(identical(rec$clip, "off"))
  TRUE
}

# --- geom_line_fast() / geom_step_fast() raster mode (C16) -------------------

compat_line_ink_ok <- function() {
  if (!is.null(.ggfast_state$line_ink_ok)) return(.ggfast_state$line_ink_ok)
  ok <- tryCatch(compat_line_ink_probe(), error = function(e) {
    .ggfast_state$line_ink_why <- conditionMessage(e)
    FALSE
  })
  .ggfast_state$line_ink_ok <- isTRUE(ok)
  .ggfast_state$line_ink_ok
}

# The vertices line_ink_raw() draws for one group (step: 0 line, 1 "hv",
# 2 "vh", 3 "mid", as stairstep() sees the direction; run_y: sort by y).
# NA marks a break. Used by the C16 probe only.
line_ink_vertices <- function(x, y, step = 0L, run_y = FALSE) {
  r <- if (run_y) y else x
  v <- if (run_y) x else y
  o <- order(r, na.last = TRUE)
  r <- r[o]; v <- v[o]
  n <- length(r)
  if (step == 0L || n < 2L) {
    rr <- r; vv <- v
  } else {
    k <- seq_len(n)[-1]
    rr <- r[1]; vv <- v[1]
    p <- switch(step,
      list(r = rbind(r[k], r[k]), v = rbind(v[k - 1], v[k])),
      list(r = rbind(r[k - 1], r[k]), v = rbind(v[k], v[k])),
      {
        m <- r[k - 1] + (r[k] - r[k - 1]) / 2
        list(r = rbind(m, m), v = rbind(v[k - 1], v[k]))
      })
    rr <- c(rr, as.vector(p$r)); vv <- c(vv, as.vector(p$v))
    if (step == 3L) { rr <- c(rr, r[n]); vv <- c(vv, v[n]) }
  }
  if (run_y) list(x = vv, y = rr) else list(x = rr, y = vv)
}

# C16: the polylines ggplot2 draws for small lines and steps are those of
# line_ink_vertices() (after the rows handle_na() drops).
compat_line_ink_probe <- function() {
  # ties at x = 2, a missing y inside, a missing x, and rows with a missing
  # value first and last in data order (dropped by handle_na() for a step
  # before sorting, and for a line after sorting)
  d <- data.frame(x = c(4, 3, 1, 2, 2, 5, 7, NA, 6, 8),
                  y = c(NA, 1, 4, 2, 3, NA, 5, 1, 2, NA))
  lim <- ggplot2::scale_x_continuous(limits = c(0, 10), expand = c(0, 0))
  limy <- ggplot2::scale_y_continuous(limits = c(0, 10), expand = c(0, 0))
  drawn <- function(layer, flip = FALSE) {
    dd <- if (flip) data.frame(x = d$y, y = d$x) else d
    p <- ggplot2::ggplot(dd, ggplot2::aes(x, y)) + layer + lim + limy
    g <- suppressWarnings(ggplot2::layer_grob(p)[[1]])
    while (inherits(g, "gTree") && length(g$children)) g <- g$children[[1]]
    list(x = as.numeric(g$x) * 10, y = as.numeric(g$y) * 10)
  }
  same <- function(a, b) {
    # grid breaks a polyline at NA: compare the pieces of two or more points
    pieces <- function(v) {
      br <- is.na(v$x) | is.na(v$y)
      id <- cumsum(br)
      out <- split(data.frame(x = v$x, y = v$y)[!br, ], id[!br])
      out <- Filter(function(z) nrow(z) >= 2L, out)
      lapply(out, function(z) { rownames(z) <- NULL; as.matrix(z) })
    }
    pa <- pieces(a); pb <- pieces(b)
    length(pa) == length(pb) &&
      all(mapply(function(u, w) isTRUE(all.equal(u, w, tolerance = 1e-12)), pa, pb))
  }
  keep_mid <- function(ok) {
    w <- which(ok)
    if (!length(w)) return(rep(FALSE, length(ok)))
    seq_along(ok) >= w[1] & seq_along(ok) <= w[length(w)]
  }
  for (flip in c(FALSE, TRUE)) {
    xx <- if (flip) d$y else d$x
    yy <- if (flip) d$x else d$y
    orient <- if (flip) "y" else NA
    run <- if (flip) yy else xx
    # line: sort, then drop rows outside the complete ones
    o <- order(run, na.last = TRUE)
    km <- keep_mid(!is.na(xx[o]) & !is.na(yy[o]))
    want <- line_ink_vertices(xx[o][km], yy[o][km], 0L, flip)
    if (!same(drawn(ggplot2::geom_line(orientation = orient), flip), want)) {
      stop("geom_line() vertices differ (orientation ", if (flip) "y" else "x", ")")
    }
    # step: drop rows outside the complete ones in data order, then sort
    km <- keep_mid(!is.na(xx) & !is.na(yy))
    for (dir in c("hv", "vh", "mid")) {
      sdir <- if (flip) switch(dir, hv = "vh", vh = "hv", dir) else dir
      want <- line_ink_vertices(xx[km], yy[km], match(sdir, c("hv", "vh", "mid")), flip)
      got <- drawn(ggplot2::geom_step(direction = dir, orientation = orient), flip)
      if (!same(got, want)) {
        stop("geom_step(direction = \"", dir, "\") vertices differ (orientation ",
             if (flip) "y" else "x", ")")
      }
    }
  }
  TRUE
}

# C20: an object of class "ggfast_source" given as plot data reaches a
# layer's setup_layer() unchanged, and the plot builds (with facets) once
# setup_layer() returns a data frame.
compat_source_ok <- function() {
  if (!is.null(.ggfast_state$source_ok)) return(.ggfast_state$source_ok)
  if (isTRUE(.ggfast_state$source_probing)) return(TRUE)
  .ggfast_state$source_probing <- TRUE
  on.exit(.ggfast_state$source_probing <- FALSE, add = TRUE)
  ok <- tryCatch(compat_source_probe(), error = function(e) {
    .ggfast_state$source_why <- conditionMessage(e)
    FALSE
  })
  .ggfast_state$source_ok <- isTRUE(ok)
  .ggfast_state$source_ok
}

compat_source_probe <- function() {
  rec <- new.env()
  obj <- structure(list(), class = "ggfast_source")
  base <- ggplot2::layer(geom = ggplot2::GeomPoint, stat = ggplot2::StatIdentity,
                         position = "identity", params = list(na.rm = FALSE))
  probe <- compat_extend_layer(base, "GgfastSourceProbe",
    setup_layer = function(self, data, plot) {
      out <- ggplot2::ggproto_parent(base, self)$setup_layer(data, plot)
      rec$class <- class(out)
      rec$layout <- attr(out, "layout", exact = TRUE)
      out <- data.frame(x = 1:2, y = 3:4, g = c("a", "b"))
      attr(out, "layout") <- rec$layout
      out
    })
  p <- ggplot2::ggplot(obj, ggplot2::aes(x, y)) + probe + ggplot2::facet_wrap(~g)
  ld <- ggplot2::layer_data(p)
  stopifnot(
    identical(rec$class, "ggfast_source"),
    identical(as.double(ld$x), c(1, 2)), identical(as.double(ld$y), c(3, 4)),
    identical(as.integer(ld$PANEL), 1:2))
  TRUE
}

# --- the image-drawing mark layers (C19) -------------------------------------

compat_marks_ok <- function() {
  if (!is.null(.ggfast_state$marks_ok)) return(.ggfast_state$marks_ok)
  # the probe draws the image layers themselves: they may draw meanwhile
  .ggfast_state$marks_ok <- TRUE
  ok <- tryCatch(compat_marks_probe(), error = function(e) {
    .ggfast_state$marks_why <- conditionMessage(e)
    FALSE
  })
  .ggfast_state$marks_ok <- isTRUE(ok)
  .ggfast_state$marks_ok
}

# C19: the stock grobs hold the positions, colours and widths the image
# layers draw.
compat_marks_probe <- function() {
  if (!compat_ok()) stop(.ggfast_state$why %||% "ggplot2 contract check failed")
  near <- function(a, b, what) {
    if (length(a) != length(b) || !isTRUE(all.equal(as.numeric(a), as.numeric(b),
                                                     tolerance = 1e-12))) {
      stop(what, " differ")
    }
  }
  same_col <- function(cols, x, what) {
    want <- grDevices::col2rgb(cols, alpha = TRUE) / 255
    want[, is.na(cols)] <- 0
    got <- matrix(x$pal, 4L)[, rep_len(x$col, length(cols)), drop = FALSE]
    near(got, want, what)
  }
  grob1 <- function(p) {
    g <- ggplot2::layer_grob(p)[[1]]
    g
  }
  d <- data.frame(x = c(1, 2, 4, NA), y = c(1, 3, 2, 2), bx = c(1.5, 3, 5, 2),
                  by = c(2, 4, 2.5, 3), g = c("a", "b", "a", "b"))
  # rects
  p <- ggplot2::ggplot(d[1:3, ], ggplot2::aes(xmin = x, xmax = bx, ymin = y, ymax = by, fill = g))
  s <- grob1(p + ggplot2::geom_rect(alpha = 0.5))
  f <- grob1(p + geom_rect_fast(alpha = 0.5))$x
  if (!inherits(s, "rect") || !identical(s$just, c("left", "top"))) stop("geom_rect() grob")
  near(s$x, f$xmin, "rect xmin"); near(s$y, f$ymax, "rect ymax")
  near(as.numeric(s$x) + as.numeric(s$width), f$xmax, "rect xmax")
  near(as.numeric(s$y) - as.numeric(s$height), f$ymin, "rect ymin")
  same_col(s$gp$fill, f, "rect fills")
  if (!all(is.na(s$gp$col))) stop("geom_rect() border")
  # segments (a missing x is removed with the stock warning)
  p <- ggplot2::ggplot(d, ggplot2::aes(x, y, xend = bx, yend = by, colour = g))
  s <- suppressWarnings(grob1(p + ggplot2::geom_segment(alpha = 0.5, linewidth = 2)))
  f <- suppressWarnings(grob1(p + geom_segment_fast(alpha = 0.5, linewidth = 2)))$x
  if (!inherits(s, "segments")) stop("geom_segment() grob")
  near(s$x0, f$x0, "segment x"); near(s$y0, f$y0, "segment y")
  near(s$x1, f$x1, "segment xend"); near(s$y1, f$y1, "segment yend")
  same_col(s$gp$col, f, "segment colours")
  near(s$gp$lwd, rep_len(f$lwd, length(s$gp$lwd)), "segment widths")
  # rugs: sides in GeomRug's order, from the panel edge to `length`
  len <- grid::unit(2, "mm")
  p <- ggplot2::ggplot(d[1:3, ], ggplot2::aes(x, y))
  s <- grob1(p + ggplot2::geom_rug(sides = "trbl", length = len))
  f <- grob1(p + geom_rug_fast(sides = "trbl", length = len))$x
  ch <- unclass(s$children)
  if (length(ch) != 4L) stop("geom_rug() sides")
  near(ch[[1]]$x0, f$x, "rug x"); near(ch[[2]]$x0, f$x, "rug x")
  near(ch[[3]]$y0, f$y, "rug y"); near(ch[[4]]$y0, f$y, "rug y")
  edge <- function(u) as.character(u)
  if (!identical(edge(ch[[1]]$y0), "0npc") || !identical(edge(ch[[2]]$y0), "1npc") ||
      !identical(edge(ch[[3]]$x0), "0npc") || !identical(edge(ch[[4]]$x0), "1npc") ||
      !identical(edge(ch[[1]]$y1), edge(len)) || !identical(edge(ch[[3]]$x1), edge(len)) ||
      !identical(edge(ch[[2]]$y1), edge(grid::unit(1, "npc") - len)) ||
      !identical(edge(ch[[4]]$x1), edge(grid::unit(1, "npc") - len))) {
    stop("geom_rug() lengths")
  }
  TRUE
}
