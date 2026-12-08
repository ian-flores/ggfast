#' Use the fast layers for every large plot, without changing any code
#'
#' `ggfast_enable()` makes plain `geom_line()`, `geom_step()`,
#' `geom_area()`, `geom_ribbon()`, `geom_path()` and `geom_point()` layers
#' draw through [geom_line_fast()], [geom_step_fast()], [geom_area_fast()],
#' [geom_ribbon_fast()], [geom_path_fast()] and [geom_point_fast()], and
#' plain `geom_histogram()`, `geom_freqpoly()`, `geom_bin_2d()`,
#' `geom_hex()`, `geom_bar()` and `geom_count()` layers bin or count through
#' [geom_histogram_fast()], [geom_freqpoly_fast()], [geom_bin_2d_fast()],
#' [geom_hex_fast()], [geom_bar_fast()] and [geom_count_fast()], and
#' plain `geom_density()`, `geom_density_2d()` and `geom_density_2d_filled()`
#' layers compute through [geom_density_fast()], [geom_density_2d_fast()]
#' and [geom_density_2d_filled_fast()], plain `geom_boxplot()`,
#' `geom_violin()` and `stat_summary()` layers compute through
#' [geom_boxplot_fast()], [geom_violin_fast()] and [stat_summary_fast()],
#' and plain `geom_segment()`, `geom_spoke()`, `geom_rug()`, `geom_rect()`,
#' `geom_tile()` and `geom_col()` layers draw as [geom_segment_fast()],
#' [geom_spoke_fast()], [geom_rug_fast()], [geom_rect_fast()],
#' [geom_tile_fast()] and [geom_col_fast()],
#' when their data is big, for the rest of the session. Your own code and every
#' package that builds plots with ggplot2 get the fast layers without being
#' edited. `ggfast_disable()` turns it off.
#'
#' @details
#' A layer is switched when it is added to a plot with `+` while the switch
#' is on, and only if it is plain:
#'
#' * its geom is exactly `GeomLine`, `GeomStep`, `GeomPath`, `GeomRibbon`,
#'   `GeomArea` or `GeomPoint` (not `geom_jitter()`, `geom_density()` or
#'   another package's geom);
#' * its stat is the geom's default and its position is identity, except
#'   that `geom_area()` keeps its defaults `stat_align()` and
#'   `position_stack()` (or uses `position_identity()`);
#' * the positions are continuous and, except for points, the coord is
#'   linear (`coord_cartesian()`, `coord_flip()`, `coord_fixed()`); points
#'   are switched on any coord (on a non-linear one, such as
#'   `coord_transform()`, `coord_polar()` or `coord_radial()`, the fast
#'   layer works on the positions after the coord's transform);
#' * for points, the only mapped aesthetics are x, y, `group`, `colour`
#'   (discrete with at most 64 levels, or numeric), `size`, `alpha` and
#'   `fill` (discrete or numeric), `shape` (discrete) and `stroke`
#'   (numeric), and either nothing is set, or `size`, `alpha`, `shape` (0
#'   to 25 or `"."`) or `stroke` is set, optionally with a constant
#'   `colour` and `fill` (`geom_point(colour = "red")` alone is not
#'   switched);
#' * for binned layers, the geom and stat are those of `geom_histogram()`,
#'   `geom_freqpoly()`, `geom_bin_2d()` or `geom_hex()`, or of `stat_bin()`,
#'   `stat_bin_2d()` or `stat_bin_hex()` with their default geoms, or of
#'   `stat_bin()` with `geom = "line"`, `"step"`, `"area"` or `"point"`,
#'   and for count layers those of `geom_bar()` / `stat_count()` and
#'   `geom_count()` / `stat_sum()` (any position, coord and arguments). A
#'   layer with `stat = "bin"` or `stat = "sum"` is only ever switched as a
#'   binned or count layer, never as a line or point layer;
#'   `geom_hex()` is switched only if the hexbin package is installed, so
#'   that a plot that fails without it still fails;
#' * for density layers, the stat is that of `geom_density()` (drawn as a
#'   density, area, line, path, step or points, e.g. `stat_density()` or
#'   `geom_line(stat = "density")`), `geom_density_2d()` or
#'   `geom_density_2d_filled()` (drawn with their default geoms, or as
#'   tiles, raster or points), with any position, coord and arguments. A
#'   layer with a density stat is never switched as a line, area or point
#'   layer; the 2D layers are switched only if MASS is installed;
#' * for summary layers, the geom and stat are those of `geom_boxplot()` /
#'   `stat_boxplot()` or `geom_violin()` / `stat_ydensity()`, or the stat is
#'   `stat_summary()` (any geom) with a summary [stat_summary_fast()]
#'   computes in Rust (e.g. the default `mean_se()`, or `fun = median`);
#'   `stat_summary()` with your own function is left alone. These are never
#'   switched as line or point layers;
#' * for small marks, the geom is exactly `GeomSegment`, `GeomSpoke`,
#'   `GeomRug`, `GeomRect`, `GeomTile`, `GeomCol` or `GeomBar` and the stat
#'   is identity (any position, coord and arguments; stacked bars are also
#'   stacked by [geom_col_fast()]'s vectorised stack).
#'
#' Whether a switched layer then uses the fast path is decided each time
#' the plot is built: only if the switch is still on and the layer has
#' more than `line_rows` (lines, steps, areas, ribbons and paths),
#' `point_rows` (points), `bin_rows` (binned and count layers),
#' `density_rows` (density layers), `summary_rows` (boxplots, violins and
#' summaries) or `mark_rows` (small marks) rows. Otherwise it is
#' drawn exactly as ggplot2 draws it, without a message; compare
#' `nrow(layer_data(p))` with the rows of your data to see whether a layer
#' was reduced. A stacked `geom_area()` that cannot be reduced exactly (see
#' [geom_area_fast()]) is also drawn as ggplot2 draws it, without a message.
#' Everything else is left alone.
#'
#' The switches change the picture by different amounts. The line-family
#' swaps keep every bucket's extremes (paths: every point within 0.35 px),
#' so the drawing looks nearly the same (see the "Not pixel-identical"
#' sections of each layer). Switched lines, steps and paths are drawn as
#' an image under the same conditions as [geom_line_fast()],
#' [geom_step_fast()] and [geom_path_fast()] (a noisy line or a dense
#' path; `raster = FALSE` draws their reduced rows instead), which on ragg
#' gives the same pixels as the stock layer for one
#' opaque colour. The point swap depends on the layer: with
#' nothing set it draws counts per pixel instead of points (one raster per
#' panel with a "count" legend); with a numeric colour, the mean colour
#' value per pixel through the plot's colour scale (same colourbar); with
#' size, alpha, shape or stroke set or size, alpha, shape, stroke or fill
#' mapped, the points themselves as ragg draws them, each in its own colour
#' (within a few levels of 255 per pixel, see [geom_point_fast()]).
#' The binned and count swaps
#' draw the same bars, tiles, hexagons and points as ggplot2 (see the "Same output"
#' sections of each layer); the density swaps the same curves and contours
#' up to rounding (within 1e-9 of each column's largest value, see
#' [geom_density_fast()]); the summary swaps the same boxes, violins and
#' summaries (means and sums to about 1e-12; violins as the density
#' layers); the small-mark swaps draw each segment, rug and rect as ragg
#' draws it, into one image per panel (the same pixels where marks do not
#' overlap, see [geom_segment_fast()] and [geom_rect_fast()]); a panel the
#' image cannot draw is drawn by the stock geom.
#' Turn any family off with its argument, e.g.
#' `points = FALSE`.
#'
#' The default thresholds come from the benchmarks (1600 x 1000 ragg PNG):
#' at 1e5 rows `geom_line()` takes 0.22 s against 0.11 s for
#' [geom_line_fast()], and `geom_point()` 0.51 s against 0.25 s for
#' [geom_point_fast()]; below that the time saved is small and the plain
#' layers show the data exactly.
#'
#' @section How it works and what is not covered:
#' `ggfast_enable()` registers a method of ggplot2's `update_ggplot()`
#' generic, the function `+` calls to add an object to a plot, for ggplot2
#' layers. The method wraps a plain layer and hands it on to ggplot2's own
#' method. No function of ggplot2 is replaced. `ggfast_disable()` removes
#' the method again, and so does unloading ggfast.
#'
#' Not covered: layers that were added to a plot before `ggfast_enable()`
#' ran, and plots whose layer list is assembled without `+`.
#'
#' A plot made while the switch was on can be drawn after
#' `ggfast_disable()`: it is then drawn as ggplot2 draws it. A plot made
#' while the switch was off is never switched.
#'
#' The switch lasts until `ggfast_disable()` or the end of the session. To
#' have it on in every session, add `ggfast::ggfast_enable(quiet = TRUE)` to
#' your `.Rprofile`.
#'
#' @param lines,points Switch `geom_line()` and `geom_point()` layers.
#' @param steps,areas,paths Switch `geom_step()`, `geom_area()` together
#'   with `geom_ribbon()`, and `geom_path()` layers. They follow `lines`
#'   unless given, so `ggfast_enable(lines = FALSE)` leaves the whole line
#'   family alone.
#' @param bins Switch `geom_histogram()`, `geom_freqpoly()`, `geom_bin_2d()`,
#'   `geom_hex()`, `geom_bar()` and `geom_count()` layers, and `stat_bin()`
#'   layers drawn as lines, steps, areas or points.
#' @param line_rows Use the fast path only for line, step, area, ribbon and
#'   path layers with more rows than this.
#' @param point_rows Use the fast path only for point layers with more rows
#'   than this.
#' @param bin_rows Use the fast path only for binned and count layers with
#'   more rows than this.
#' @param density Switch `geom_density()`, `geom_density_2d()` and
#'   `geom_density_2d_filled()` layers, and other layers with their stats.
#' @param density_rows Use the fast path only for density layers with more
#'   rows than this.
#' @param summaries Switch `geom_boxplot()` and `geom_violin()` layers, and
#'   `stat_summary()` layers with a summary computed in Rust.
#' @param summary_rows Use the fast path only for boxplot, violin and summary
#'   layers with more rows than this.
#' @param raster How switched `geom_line()`, `geom_step()` and `geom_path()`
#'   layers are drawn, as the argument of the same name of
#'   [geom_line_fast()], [geom_step_fast()] and [geom_path_fast()]: `NA`
#'   draws a noisy line or a dense path as an image, `TRUE` always when
#'   supported, `FALSE` never (the reduced rows are drawn). Defaults to the
#'   option `ggfast.raster` (`NA` when it is not set), read when
#'   `ggfast_enable()` is called.
#' @param marks Switch `geom_segment()`, `geom_spoke()`, `geom_rug()`,
#'   `geom_rect()`, `geom_tile()`, `geom_col()` and `geom_bar(stat =
#'   "identity")` layers.
#' @param mark_rows Use the fast path only for small-mark layers with more
#'   rows than this.
#' @param quiet If `FALSE` (the default), say what was switched.
#' @param layer Which switch to report: `"any"`, `"lines"`, `"points"`,
#'   `"steps"`, `"areas"`, `"paths"`, `"bins"`, `"density"`, `"summaries"` or
#'   `"marks"`.
#' @return `ggfast_enable()` and `ggfast_disable()` return, invisibly, the
#'   names of the layer functions switched on or off. `ggfast_enabled()`
#'   returns `TRUE` or `FALSE`.
#' @examples
#' \dontshow{.old_theme <- ggplot2::theme_set(ggplot2::theme_minimal() +
#'   ggplot2::theme(
#'     plot.background = ggplot2::element_rect(fill = "#fbf6ec", colour = NA),
#'     panel.background = ggplot2::element_rect(fill = "#f4ecdc", colour = NA),
#'     panel.grid.major = ggplot2::element_line(colour = "#e8dcc4"),
#'     panel.grid.minor = ggplot2::element_blank(),
#'     text = ggplot2::element_text(colour = "#2b1f12"),
#'     axis.text = ggplot2::element_text(colour = "#6b5a45"),
#'     strip.text = ggplot2::element_text(colour = "#2b1f12", hjust = 0),
#'     geom = ggplot2::element_geom(ink = "#bf5a36", paper = "#fbf6ec"),
#'     palette.colour.discrete = c("#bf5a36", "#7c8a4e", "#3f5d72", "#d4a03c"),
#'     palette.fill.continuous = c("#eadbbd", "#d4a03c", "#bf5a36", "#5a2a1c"),
#'     palette.colour.continuous = c("#eadbbd", "#d4a03c", "#bf5a36", "#5a2a1c")))}
#' library(ggplot2)
#' set.seed(1)
#' n <- 5e4
#' walk <- data.frame(x = seq_len(n), y = cumsum(rnorm(n)))
#'
#' # Lower thresholds than the defaults, to keep the example small
#' ggfast_enable(line_rows = 1e4, point_rows = 1e4, bin_rows = 1e4)
#' ggfast_enabled()
#'
#' # Drawn by geom_line_fast()
#' ggplot(walk, aes(x, y)) +
#'   geom_line()
#'
#' # Drawn by geom_point_fast(): counts per pixel
#' ggplot(walk, aes(x, y)) +
#'   geom_point()
#'
#' # Drawn by geom_area_fast()
#' ggplot(walk, aes(x, abs(y))) +
#'   geom_area()
#'
#' # Binned by geom_histogram_fast(): the same bars
#' ggplot(walk, aes(y)) +
#'   geom_histogram(bins = 40)
#'
#' # Alpha set: drawn by geom_point_fast(), the points themselves
#' ggplot(walk, aes(x, y)) +
#'   geom_point(alpha = 0.1)
#'
#' # Not plain (text shapes are not drawn by the fast layer): drawn by
#' # geom_point()
#' ggplot(walk[1:2000, ], aes(x, y)) +
#'   geom_point(shape = "a")
#'
#' ggfast_disable()
#' \dontshow{ggplot2::theme_set(.old_theme)}
#' @export
ggfast_enable <- function(lines = TRUE, points = TRUE, line_rows = 1e5,
                          point_rows = 1e5, quiet = FALSE, steps = lines,
                          areas = lines, paths = lines, bins = TRUE,
                          bin_rows = 1e5, density = TRUE, density_rows = 1e5,
                          summaries = TRUE, summary_rows = 1e5,
                          raster = getOption("ggfast.raster", raster_default()),
                          marks = TRUE, mark_rows = 1e5) {
  check_flag <- function(x, arg) {
    if (!is.logical(x) || length(x) != 1L || is.na(x)) {
      cli::cli_abort("{.arg {arg}} must be TRUE or FALSE.")
    }
  }
  check_rows <- function(x, arg) {
    if (!is.numeric(x) || length(x) != 1L || is.na(x) || x < 0) {
      cli::cli_abort("{.arg {arg}} must be a single number of rows, 0 or more.")
    }
  }
  check_flag(lines, "lines"); check_flag(points, "points"); check_flag(quiet, "quiet")
  check_flag(steps, "steps"); check_flag(areas, "areas"); check_flag(paths, "paths")
  check_flag(bins, "bins"); check_flag(density, "density")
  check_flag(summaries, "summaries"); check_flag(marks, "marks")
  check_rows(line_rows, "line_rows"); check_rows(point_rows, "point_rows")
  check_rows(bin_rows, "bin_rows"); check_rows(density_rows, "density_rows")
  check_rows(summary_rows, "summary_rows"); check_rows(mark_rows, "mark_rows")
  check_raster(raster)
  if (!lines && !points && !steps && !areas && !paths && !bins && !density && !summaries &&
      !marks) {
    ggfast_disable()
    return(invisible(character()))
  }
  if (is.null(.auto$hook)) {
    why <- if (!compat_hook_ok()) {
      .ggfast_state$hook_why %||% "contract check failed"
    } else if (compat_hook_taken()) {
      "another package already has a method of update_ggplot() for ggplot2 layers"
    }
    hook <- if (is.null(why)) {
      tryCatch(compat_hook_add(auto_update_ggplot), error = function(e) {
        why <<- conditionMessage(e)
        NULL
      })
    }
    if (is.null(hook)) {
      cli::cli_inform(c(
        "ggfast_enable() could not hook into ggplot2 {as.character(utils::packageVersion('ggplot2'))}; the switch stays off.",
        "i" = why))
      return(invisible(character()))
    }
    .auto$hook <- hook
    .auto$next_method <- compat_hook_next()
  }
  .auto$lines <- lines
  .auto$points <- points
  .auto$steps <- steps
  .auto$areas <- areas
  .auto$paths <- paths
  .auto$bins <- bins
  .auto$line_rows <- as.double(line_rows)
  .auto$point_rows <- as.double(point_rows)
  .auto$bin_rows <- as.double(bin_rows)
  .auto$density <- density
  .auto$density_rows <- as.double(density_rows)
  .auto$summaries <- summaries
  .auto$summary_rows <- as.double(summary_rows)
  .auto$raster <- raster
  .auto$marks <- marks
  .auto$mark_rows <- as.double(mark_rows)
  on <- auto_switched()
  if (!quiet) {
    rows <- function(x) format(x, big.mark = ",", scientific = FALSE, trim = TRUE)
    binned <- c("geom_histogram", "geom_freqpoly", "geom_bin_2d", "geom_hex", "geom_bar",
                "geom_count")
    dens <- auto_density_layers
    summarised <- auto_summary_layers
    fam <- setdiff(on, c("geom_point", binned, dens, summarised, auto_mark_layers))
    what <- c(if (length(fam)) paste0(paste0(fam, "()", collapse = ", "), " above ",
                                      rows(line_rows), " rows"),
              if (points) paste0("geom_point() above ", rows(point_rows), " rows"),
              if (bins) paste0(paste0(binned, "()", collapse = ", "), " above ",
                               rows(bin_rows), " rows"),
              if (density) paste0(paste0(dens, "()", collapse = ", "), " above ",
                                  rows(density_rows), " rows"),
              if (summaries) paste0(paste0(summarised, "()", collapse = ", "), " above ",
                                    rows(summary_rows), " rows"),
              if (marks) paste0(paste0(auto_mark_layers, "()", collapse = ", "), " above ",
                                rows(mark_rows), " rows"))
    message("ggfast is on for: ", paste(what, collapse = ", "),
            ". Turn it off with ggfast_disable().")
  }
  invisible(on)
}

# The raster argument switched lines, steps and paths use (set by
# ggfast_enable(); a layer made while on and built after disable is not
# reduced, so the fallback does not matter).
auto_raster <- function() {
  r <- .auto$raster
  if (is.null(r)) raster_default() else r
}

# Names of the layer functions the current settings switch.
auto_switched <- function() {
  c(if (isTRUE(.auto$lines)) "geom_line", if (isTRUE(.auto$steps)) "geom_step",
    if (isTRUE(.auto$areas)) c("geom_area", "geom_ribbon"),
    if (isTRUE(.auto$paths)) "geom_path", if (isTRUE(.auto$points)) "geom_point",
    if (isTRUE(.auto$bins)) c("geom_histogram", "geom_freqpoly", "geom_bin_2d", "geom_hex",
                              "geom_bar", "geom_count"),
    if (isTRUE(.auto$density)) auto_density_layers,
    if (isTRUE(.auto$summaries)) auto_summary_layers,
    if (isTRUE(.auto$marks)) auto_mark_layers)
}

auto_mark_layers <- c("geom_segment", "geom_spoke", "geom_rug", "geom_rect", "geom_tile",
                      "geom_col")

auto_density_layers <- c("geom_density", "geom_density_2d", "geom_density_2d_filled")
auto_summary_layers <- c("geom_boxplot", "geom_violin", "stat_summary")

#' @rdname ggfast_enable
#' @export
ggfast_disable <- function() {
  if (is.null(.auto$hook)) return(invisible(character()))
  done <- auto_switched()
  compat_hook_remove(.auto$hook)
  rm(list = ls(.auto, all.names = TRUE), envir = .auto)
  invisible(done)
}

#' @rdname ggfast_enable
#' @export
ggfast_enabled <- function(layer = c("any", "lines", "points", "steps", "areas", "paths",
                                     "bins", "density", "summaries", "marks")) {
  layer <- match.arg(layer)
  if (is.null(.auto$hook)) return(FALSE)
  if (layer == "any") return(length(auto_switched()) > 0L)
  isTRUE(.auto[[layer]])
}

# State while the switch is on: hook (what compat_hook_remove() needs),
# next_method (ggplot2's method for adding a layer), lines, points, steps,
# areas, paths, bins, density, summaries, marks, line_rows, point_rows,
# bin_rows, density_rows, summary_rows, mark_rows. Empty while it is off.
.auto <- new.env(parent = emptyenv())

# Leave no method behind that points into an unloaded namespace.
.onUnload <- function(libpath) ggfast_disable()

# The update_ggplot() method for (LayerInstance, ggplot).
auto_update_ggplot <- function(object, plot, ...) {
  kind <- auto_kind(object)
  if (!is.null(kind)) object <- auto_wrap(object, kind)
  .auto$next_method(object, plot, ...)
}

layer_instance_class <- c("LayerInstance", "Layer", "ggproto", "gg")

# The kind of switch ("lines", "steps", "areas", "ribbons", "paths",
# "points", "bins", "density", "summaries", "marks") or NULL: what is fixed
# when the layer is made.
auto_kind <- function(l) {
  if (!identical(class(l), layer_instance_class)) return(NULL)
  if (!is.null(l$ggfast_auto)) return(NULL)
  if (!is.null(auto_bins_kind(l))) return(if (isTRUE(.auto$bins)) "bins" else NULL)
  # a density stat is only ever switched as a density layer
  if (!is.null(auto_density_kind(l))) return(if (isTRUE(.auto$density)) "density" else NULL)
  if (!is.null(auto_summary_kind(l))) {
    return(if (isTRUE(.auto$summaries)) "summaries" else NULL)
  }
  # small marks drawn as images (stat identity only)
  if (!is.null(mark_auto_geom(l))) return(if (isTRUE(.auto$marks)) "marks" else NULL)
  pos_class <- class(l$position)
  pos_identity <- identical(pos_class, class(ggplot2::PositionIdentity))
  if (identical(l$geom, ggplot2::GeomArea)) {
    ok <- isTRUE(.auto$areas) && identical(l$stat, ggplot2::StatAlign) &&
      (pos_identity || identical(pos_class, class(ggplot2::PositionStack)))
    return(if (ok) "areas" else NULL)
  }
  if (!identical(l$stat, ggplot2::StatIdentity) || !pos_identity) return(NULL)
  g <- l$geom
  if (identical(g, ggplot2::GeomLine) && isTRUE(.auto$lines)) return("lines")
  if (identical(g, ggplot2::GeomStep) && isTRUE(.auto$steps)) return("steps")
  if (identical(g, ggplot2::GeomPath) && isTRUE(.auto$paths)) return("paths")
  if (identical(g, ggplot2::GeomRibbon) && isTRUE(.auto$areas)) return("ribbons")
  if (identical(g, ggplot2::GeomPoint) && isTRUE(.auto$points) &&
      auto_point_params_ok(l$aes_params)) return("points")
  NULL
}

# Set constants of a geom_point() layer that the fast layer draws: none, or
# size / alpha / shape (0 to 25 or ".") / stroke (each a value it
# supports) with optionally a constant colour and fill. A constant colour
# or fill alone is left to geom_point() (the count image would not use it).
auto_point_params_ok <- function(params) {
  if (!length(params)) return(TRUE)
  nm <- names(params)
  ink <- intersect(nm, point_ink_aes)
  length(ink) > 0L && all(nm %in% c(point_ink_aes, "colour", "fill")) &&
    all(vapply(ink, function(a) point_param_ok(a, params[[a]]), TRUE)) &&
    (is.null(params$colour) || length(params$colour) == 1L) &&
    (is.null(params$fill) || length(params$fill) == 1L)
}

# A continuous position: numbers, dates, times; not factors or text.
auto_continuous <- function(v, n) {
  length(v) == n && !is_discrete_vec(v) && is.numeric(unclass(v))
}

# Which switch and row threshold a kind uses.
auto_flag <- function(kind) if (kind == "ribbons") "areas" else kind

# What depends on the data and the plot, checked at each build.
auto_eligible <- function(self, data, plot, kind) {
  rows <- if (kind == "points") .auto$point_rows else .auto$line_rows
  if (!isTRUE(.auto[[auto_flag(kind)]]) || is.null(rows)) return(FALSE)
  if (!is.data.frame(data) || nrow(data) <= rows) return(FALSE)
  n <- nrow(data)
  m <- self$computed_mapping
  if (kind == "ribbons") {
    have <- c(names(m), names(self$aes_params))
    ok_x <- !is.null(m$x) && any(c("ymin", "ymax") %in% have)
    ok_y <- !is.null(m$y) && any(c("xmin", "xmax") %in% have)
    if (!ok_x && !ok_y) return(FALSE)
  } else if (is.null(m$x) || is.null(m$y)) {
    return(FALSE)
  }
  if (kind == "points" &&
      !all(names(m) %in% c("x", "y", "group", "colour", names(point_per_aes)))) return(FALSE)
  ok <- tryCatch({
    # points: any coord (non-linear ones bin or draw after the coord's
    # transform; what the layer cannot do there it leaves to geom_point())
    if (kind != "points" && !compat_coord_is_linear(plot)) stop("non-linear coord")
    pos <- intersect(names(m), c("x", "y", "xmin", "xmax", "ymin", "ymax"))
    xy <- all(vapply(pos, function(a) auto_continuous(eval_mapped(m[[a]], data), n), TRUE))
    col <- TRUE
    if (xy && kind == "points" && !is.null(m$colour) && is.null(self$aes_params$colour)) {
      cv <- eval_mapped(m$colour, data)
      col <- if (length(cv) != n) {
        FALSE
      } else if (is_discrete_vec(cv)) {
        nlev <- if (is.factor(cv)) nlevels(cv) else length(unique(cv))
        nlev <= 64L
      } else {
        # continuous colour: a per-pixel summary, or with size / alpha /
        # shape / stroke set or size / alpha mapped every point in its own
        # colour (as geom_point())
        (is.double(cv) || is.integer(cv)) && !is.object(cv)
      }
    }
    # a mapped size, alpha, shape, stroke or fill (not overridden by a set
    # one): the kinds of values point_mode() draws (point_per_aes), drawn
    # point by point as geom_point() draws them
    for (a in intersect(names(point_per_aes), names(m))) {
      if (!xy || !col || !is.null(self$aes_params[[a]])) next
      v <- eval_mapped(m[[a]], data)
      if (length(v) == 1L) v <- rep(v, n)
      kinds <- point_per_aes[[a]]
      col <- length(v) == n &&
        (("d" %in% kinds && is_discrete_vec(v)) ||
           ("n" %in% kinds && (is.double(v) || is.integer(v)) && !is.object(v)))
    }
    xy && col
  }, error = function(e) FALSE)
  isTRUE(ok)
}

auto_failed <- function(e) {
  inform_once("auto_failed", paste(
    "ggfast_enable(): a layer was drawn by ggplot2 as usual because the fast",
    "path failed:", conditionMessage(e)))
  NULL
}

# A child of the user's layer: same class, fields and stock behaviour; its
# setup_layer() decides at each build whether to reduce the data.
auto_wrap <- function(layer, kind) {
  force(layer)
  if (kind == "bins") return(auto_wrap_bins(layer))
  if (kind == "density") return(auto_wrap_density(layer))
  if (kind == "summaries") return(auto_wrap_bins(layer, auto_summary_kind(layer)))
  if (kind == "marks") return(auto_wrap_marks(layer))
  if (kind %in% c("steps", "areas", "ribbons", "paths")) return(auto_wrap_family(layer, kind))
  if (kind == "lines") {
    store <- new.env(parent = emptyenv())
    return(compat_extend_layer(layer, NULL,
      ggfast_auto = "lines", ggfast_swapped = FALSE,
      n_bins = NULL, multiplier = 4, last_reduction = NULL,
      raster = NA, ggfast_store = store, geom = GeomLineFast,
      geom_params = c(layer$geom_params, list(ggfast_store = store)),
      setup_layer = function(self, data, plot) {
        data <- compat_parent_setup_layer_plain(layer, self, data, plot)
        self$ggfast_swapped <- FALSE
        self$last_reduction <- NULL
        self$raster <- auto_raster()
        if (!auto_eligible(self, data, plot, "lines")) return(data)
        out <- tryCatch(line_fast_reduce(self, data, plot), error = auto_failed)
        if (is.null(out)) return(data)
        self$ggfast_swapped <- TRUE
        out
      }))
  }
  store <- new.env(parent = emptyenv())
  compat_extend_layer(layer, NULL,
    ggfast_auto = "points", ggfast_swapped = FALSE, ggfast_mode = NULL,
    bins = "panel", parallel = TRUE, blend = "linear", colour_fun = "mean",
    geom = GeomPointAutoStock,
    geom_params = list(na.rm = layer$geom_params$na.rm %||% FALSE,
                       ggfast_store = store),
    setup_layer = function(self, data, plot) {
      data <- compat_parent_setup_layer_plain(layer, self, data, plot)
      self$geom <- GeomPointAutoStock
      self$ggfast_swapped <- FALSE
      if (!auto_eligible(self, data, plot, "points")) return(data)
      mapping <- self$computed_mapping
      out <- tryCatch(point_fast_reduce(self, data, plot, store, quiet = TRUE),
                      error = auto_failed)
      if (is.null(out) || identical(self$ggfast_mode, "stock")) {
        self$computed_mapping <- mapping
        return(data)
      }
      # count images use the fast defaults and legend keys; continuous
      # colour and set size / alpha keep geom_point()'s
      if (self$ggfast_mode %in% c("count", "colour")) self$geom <- GeomPointAutoFast
      self$ggfast_swapped <- TRUE
      out
    })
}

# Steps, areas, ribbons and paths: the stock layer with a setup_layer()
# that reduces when eligible (area stacks that cannot be reduced exactly
# stay stock, silently).
auto_wrap_family <- function(layer, kind) {
  force(layer)
  reduce <- switch(kind,
    steps = function(self, data, plot) line_fast_reduce(self, data, plot, "geom_step_fast"),
    areas = function(self, data, plot) area_fast_reduce(self, data, plot, quiet = TRUE),
    ribbons = ribbon_fast_reduce,
    paths = path_fast_reduce)
  # paths and steps can draw a dense layer as an image (raster mode), with
  # the stock geom class
  ink <- switch(kind, steps = GeomStepFast, paths = GeomPathAuto, NULL)
  store <- if (is.null(ink)) NULL else new.env(parent = emptyenv())
  ink_fields <- if (is.null(ink)) list() else list(
    raster = NA, ggfast_store = store, geom = ink,
    geom_params = c(layer$geom_params, list(ggfast_store = store)))
  args <- c(list(layer, NULL,
    ggfast_auto = kind, ggfast_swapped = FALSE,
    n_bins = NULL, multiplier = 4, last_reduction = NULL,
    ggfast_position = layer$position), ink_fields, list(
    setup_layer = function(self, data, plot) {
      data <- compat_parent_setup_layer_plain(layer, self, data, plot)
      self$ggfast_swapped <- FALSE
      self$last_reduction <- NULL
      self$position <- self$ggfast_position
      if (!is.null(self$ggfast_store)) self$raster <- auto_raster()
      if (!auto_eligible(self, data, plot, kind)) return(data)
      out <- tryCatch(reduce(self, data, plot), error = function(e) {
        self$position <- self$ggfast_position
        auto_failed(e)
      })
      if (is.null(out)) return(data)
      self$ggfast_swapped <- TRUE
      out
    }))
  do.call(compat_extend_layer, args)
}

# The geom of a switched point layer: GeomPoint (same class) that can also
# draw geom_point_fast()'s reduced data. Which defaults and legend key it
# uses is fixed per instance (one for each mode; the layer picks one at each
# build); what it draws follows the data (reduced data carries a build
# token), so a plot built in one mode still draws correctly after the layer
# was rebuilt in the other.
auto_point_geom <- function(fast) {
  ggplot2::ggproto(NULL, ggplot2::GeomPoint,
    ggfast_fast = fast,
    setup_params = function(self, data, params) {
      params$ggfast_fast <- self$ggfast_fast
      params
    },
    use_defaults = function(self, data, params = list(), modifiers = ggplot2::aes(),
                            default_aes = NULL, theme = NULL, ...) {
      if (self$ggfast_fast) default_aes <- default_aes %||% GeomPointFast$default_aes
      ggplot2::ggproto_parent(ggplot2::GeomPoint, self)$use_defaults(
        data, params, modifiers, default_aes = default_aes, theme = theme, ...)
    },
    handle_na = function(self, data, params) {
      if (!is.null(data$ggfast_token)) return(data)
      ggplot2::ggproto_parent(ggplot2::GeomPoint, self)$handle_na(data, params)
    },
    draw_panel = function(self, data, panel_params, coord, na.rm = FALSE,
                          ggfast_store = NULL) {
      if (!is.null(data$ggfast_token)) {
        return(GeomPointFast$draw_panel(data, panel_params, coord,
                                        ggfast_store = ggfast_store))
      }
      ggplot2::ggproto_parent(ggplot2::GeomPoint, self)$draw_panel(
        data, panel_params, coord, na.rm = na.rm)
    },
    draw_key = function(data, params, size) {
      if (isTRUE(params$ggfast_fast)) draw_key_fast(data, params, size)
      else ggplot2::draw_key_point(data, params, size)
    })
}
GeomPointAutoStock <- auto_point_geom(FALSE)
GeomPointAutoFast <- auto_point_geom(TRUE)

# "hist", "bin2d" or "hex" for a plain geom_histogram(), geom_freqpoly(),
# geom_bin_2d() or geom_hex() layer, or stat_bin(), stat_bin_2d() or
# stat_bin_hex() with its default geom (the geom and stat those functions
# make); "count" for geom_bar() / stat_count() (GeomBar + StatCount) and
# "sum" for geom_count() / stat_sum() (GeomPoint + StatSum); else NULL.
# stat_bin() with geom "line", "step", "area" or "point" is also "hist": the
# stat is the same and the geom only sees its output. Checked before the
# point switch, which only takes GeomPoint with StatIdentity.
auto_bins_kind <- function(l) {
  g <- l$geom
  st <- l$stat
  if (identical(st, ggplot2::StatBin) &&
      any(vapply(auto_bin_geoms(), function(k) identical(g, k), TRUE))) return("hist")
  if ((identical(g, ggplot2::GeomBin2d) || identical(g, ggplot2::GeomTile)) &&
      identical(st, ggplot2::StatBin2d)) return("bin2d")
  if (identical(g, ggplot2::GeomHex) && identical(st, ggplot2::StatBinhex) &&
      requireNamespace("hexbin", quietly = TRUE)) return("hex")
  if (identical(g, ggplot2::GeomBar) && identical(st, ggplot2::StatCount)) return("count")
  if (identical(g, ggplot2::GeomPoint) && identical(st, ggplot2::StatSum)) return("sum")
  NULL
}

# "boxplot" for geom_boxplot() / stat_boxplot() (GeomBoxplot + StatBoxplot);
# "ydensity" for geom_violin() / stat_ydensity() (GeomViolin + StatYdensity);
# "summary" for a stat_summary() layer (any geom) whose summary
# stat_summary_fast() computes in Rust; else NULL. Checked before the line
# and point switches, which only take StatIdentity.
auto_summary_kind <- function(l) {
  if (identical(l$geom, ggplot2::GeomBoxplot) && identical(l$stat, ggplot2::StatBoxplot)) {
    return("boxplot")
  }
  if (identical(l$geom, ggplot2::GeomViolin) && identical(l$stat, ggplot2::StatYdensity)) {
    return("ydensity")
  }
  if (identical(l$stat, ggplot2::StatSummary) && !is.null(summ_spec(l$stat_params))) {
    return("summary")
  }
  NULL
}

auto_bin_geoms <- function() {
  list(ggplot2::GeomBar, ggplot2::GeomPath, ggplot2::GeomLine, ggplot2::GeomStep,
       ggplot2::GeomArea, ggplot2::GeomPoint)
}

# A binned, count or summary layer: the stock layer, whose setup_layer()
# swaps in the fast stat and reduces the data when the layer is big enough
# (the same steps as bins_fast_layer()); otherwise the stock stat computes it.
auto_wrap_bins <- function(layer, kind = auto_bins_kind(layer)) {
  force(layer)
  flag <- if (kind %in% summ_kinds) "summaries" else "bins"
  rows_key <- if (flag == "summaries") "summary_rows" else "bin_rows"
  stock <- layer$stat
  fast <- bins_stats[[kind]]
  stash <- new.env(parent = emptyenv())
  # the name the stat's messages use
  if (kind == "hist" && !identical(layer$geom, ggplot2::GeomBar)) {
    stash$fname <- if (identical(layer$geom, ggplot2::GeomPath)) "geom_freqpoly_fast" else "ggfast_enable"
  }
  compat_extend_layer(layer, NULL,
    ggfast_auto = flag, ggfast_swapped = FALSE, ggfast_bins = stash,
    ggfast_mapping = NULL,
    stat_params = c(layer$stat_params, list(ggfast_stash = stash)),
    setup_layer = function(self, data, plot) {
      data <- compat_parent_setup_layer_plain(layer, self, data, plot)
      self$stat <- stock
      self$ggfast_swapped <- FALSE
      self$ggfast_mapping <- NULL
      bins_clear(stash)
      stash$mode <- NULL
      stash$paths <- list()
      rows <- .auto[[rows_key]]
      if (!isTRUE(.auto[[flag]]) || is.null(rows) || !is.data.frame(data) ||
          nrow(data) <= rows || !bins_ok(kind)) return(data)
      mapping <- self$computed_mapping
      out <- tryCatch(bins_reduce(self, data, plot, kind), error = function(e) {
        self$computed_mapping <- mapping
        self$ggfast_mapping <- NULL
        bins_clear(stash)
        auto_failed(e)
      })
      if (is.null(out)) return(data)
      self$stat <- fast
      self$ggfast_swapped <- TRUE
      out
    },
    compute_aesthetics = function(self, data, plot) {
      out <- compat_parent_compute_aesthetics(layer, self, data, plot)
      if (!is.null(self$ggfast_mapping)) self$computed_mapping <- self$ggfast_mapping
      out
    })
}

# "density", "density2d" or "density2d_filled" for a layer with the stat of
# geom_density(), geom_density_2d() or geom_density_2d_filled() and a geom
# that only sees the stat's output, else NULL.
auto_density_kind <- function(l) {
  g <- l$geom
  st <- l$stat
  is_one_of <- function(gs) any(vapply(gs, function(k) identical(g, k), TRUE))
  grid_geoms <- list(ggplot2::GeomRaster, ggplot2::GeomTile, ggplot2::GeomPoint)
  if (identical(st, ggplot2::StatDensity)) {
    ok <- is_one_of(list(ggplot2::GeomDensity, ggplot2::GeomArea, ggplot2::GeomLine,
                         ggplot2::GeomPath, ggplot2::GeomStep, ggplot2::GeomPoint))
    return(if (ok) "density")
  }
  if (identical(st, ggplot2::StatDensity2d)) {
    ok <- is_one_of(c(list(ggplot2::GeomDensity2d), grid_geoms)) &&
      requireNamespace("MASS", quietly = TRUE)
    return(if (ok) "density2d")
  }
  if (identical(st, ggplot2::StatDensity2dFilled)) {
    ok <- is_one_of(c(list(ggplot2::GeomDensity2dFilled), grid_geoms)) &&
      requireNamespace("MASS", quietly = TRUE)
    return(if (ok) "density2d_filled")
  }
  NULL
}

# A density layer: the stock layer, whose setup_layer() swaps in the fast
# stat and reduces the data when the layer is big enough (the steps of
# dens_fast_layer()); otherwise the stock stat computes it.
auto_wrap_density <- function(layer) {
  force(layer)
  kind <- auto_density_kind(layer)
  stock <- layer$stat
  fast <- dens_stats[[kind]]
  stash <- new.env(parent = emptyenv())
  stash$fname <- "ggfast_enable"
  compat_extend_layer(layer, NULL,
    ggfast_auto = "density", ggfast_swapped = FALSE, ggfast_bins = stash,
    ggfast_mapping = NULL,
    stat_params = c(layer$stat_params, list(ggfast_stash = stash)),
    setup_layer = function(self, data, plot) {
      data <- compat_parent_setup_layer_plain(layer, self, data, plot)
      self$stat <- stock
      self$ggfast_swapped <- FALSE
      self$ggfast_mapping <- NULL
      bins_clear(stash)
      stash$mode <- NULL
      stash$paths <- list()
      rows <- .auto$density_rows
      if (!isTRUE(.auto$density) || is.null(rows) || !is.data.frame(data) ||
          nrow(data) <= rows || !dens_ok(kind)) return(data)
      mapping <- self$computed_mapping
      out <- tryCatch(bins_reduce(self, data, plot, dens_reduce_kind(kind)),
        error = function(e) {
          self$computed_mapping <- mapping
          self$ggfast_mapping <- NULL
          bins_clear(stash)
          auto_failed(e)
        })
      if (is.null(out)) return(data)
      self$stat <- fast
      self$ggfast_swapped <- TRUE
      out
    },
    compute_aesthetics = function(self, data, plot) {
      out <- compat_parent_compute_aesthetics(layer, self, data, plot)
      if (!is.null(self$ggfast_mapping)) self$computed_mapping <- self$ggfast_mapping
      out
    })
}
