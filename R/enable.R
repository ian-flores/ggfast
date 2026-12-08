#' Use ggfast for every big line and scatter plot, without changing any code
#'
#' `ggfast_enable()` makes plain `geom_line()` and `geom_point()` layers
#' draw through [geom_line_fast()] and [geom_point_fast()] when their data
#' is big, for the rest of the session. Your own code and every package
#' that builds plots with ggplot2 get the fast layers without being edited.
#' `ggfast_disable()` turns it off.
#'
#' @details
#' A layer is switched when it is added to a plot with `+` while the switch
#' is on, and only if it is plain:
#'
#' * its geom is exactly `GeomLine` or `GeomPoint` (not `geom_path()`,
#'   `geom_step()`, `geom_jitter()` or another package's geom), with the
#'   identity stat and identity position;
#' * x and y are continuous and the coord is linear (`coord_cartesian()`,
#'   `coord_flip()`, `coord_fixed()`);
#' * for points, nothing is set (as in `geom_point(size = 2)`) and the only
#'   mapped aesthetics are x, y, `group` and a discrete `colour` with at
#'   most 64 levels.
#'
#' Whether a switched layer then uses the fast path is decided each time
#' the plot is built: only if the switch is still on and the layer has
#' more than `line_rows` (lines) or `point_rows` (points) rows. Otherwise
#' it is drawn exactly as ggplot2 draws it. Everything else is left alone.
#'
#' The two switches change the picture by different amounts. The line
#' swap keeps every bucket's extremes, so the line looks nearly the same
#' (see "Not pixel-identical to geom_line()" in [geom_line_fast()]). The
#' point swap draws counts per pixel instead of points: one raster per
#' panel with a "count" legend. Turn either off with `lines = FALSE` or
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
#' layers. The method wraps a plain line or point layer and hands it on to
#' ggplot2's own method. No function of ggplot2 is replaced.
#' `ggfast_disable()` removes the method again, and so does unloading
#' ggfast.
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
#' @param line_rows,point_rows Use the fast path only for layers with more
#'   rows than this.
#' @param quiet If `FALSE` (the default), say what was switched.
#' @param layer Which switch to report: `"any"`, `"lines"` or `"points"`.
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
#'     palette.fill.continuous = c("#eadbbd", "#d4a03c", "#bf5a36", "#5a2a1c")))}
#' library(ggplot2)
#' set.seed(1)
#' n <- 5e4
#' walk <- data.frame(x = seq_len(n), y = cumsum(rnorm(n)))
#'
#' # Lower thresholds than the defaults, to keep the example small
#' ggfast_enable(line_rows = 1e4, point_rows = 1e4)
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
#' # Not plain (size is set): drawn by geom_point()
#' ggplot(walk[1:2000, ], aes(x, y)) +
#'   geom_point(size = 0.5)
#'
#' ggfast_disable()
#' \dontshow{ggplot2::theme_set(.old_theme)}
#' @export
ggfast_enable <- function(lines = TRUE, points = TRUE, line_rows = 1e5,
                          point_rows = 1e5, quiet = FALSE) {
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
  check_rows(line_rows, "line_rows"); check_rows(point_rows, "point_rows")
  if (!lines && !points) {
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
  .auto$line_rows <- as.double(line_rows)
  .auto$point_rows <- as.double(point_rows)
  on <- c(if (lines) "geom_line", if (points) "geom_point")
  if (!quiet) {
    rows <- function(x) format(x, big.mark = ",", scientific = FALSE, trim = TRUE)
    what <- c(if (lines) paste0("geom_line() above ", rows(line_rows), " rows"),
              if (points) paste0("geom_point() above ", rows(point_rows), " rows"))
    message("ggfast is on for: ", paste(what, collapse = ", "),
            ". Turn it off with ggfast_disable().")
  }
  invisible(on)
}

#' @rdname ggfast_enable
#' @export
ggfast_disable <- function() {
  if (is.null(.auto$hook)) return(invisible(character()))
  done <- c(if (isTRUE(.auto$lines)) "geom_line", if (isTRUE(.auto$points)) "geom_point")
  compat_hook_remove(.auto$hook)
  rm(list = ls(.auto, all.names = TRUE), envir = .auto)
  invisible(done)
}

#' @rdname ggfast_enable
#' @export
ggfast_enabled <- function(layer = c("any", "lines", "points")) {
  layer <- match.arg(layer)
  if (is.null(.auto$hook)) return(FALSE)
  switch(layer,
         any = isTRUE(.auto$lines) || isTRUE(.auto$points),
         lines = isTRUE(.auto$lines),
         points = isTRUE(.auto$points))
}

# State while the switch is on: hook (what compat_hook_remove() needs),
# next_method (ggplot2's method for adding a layer), lines, points,
# line_rows, point_rows. Empty while it is off.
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

# "lines", "points" or NULL: what is fixed when the layer is made.
auto_kind <- function(l) {
  if (!identical(class(l), layer_instance_class)) return(NULL)
  if (!is.null(l$ggfast_auto)) return(NULL)
  if (!identical(l$stat, ggplot2::StatIdentity)) return(NULL)
  if (!identical(class(l$position), class(ggplot2::PositionIdentity))) return(NULL)
  if (identical(l$geom, ggplot2::GeomLine) && isTRUE(.auto$lines)) return("lines")
  if (identical(l$geom, ggplot2::GeomPoint) && isTRUE(.auto$points) &&
      !length(l$aes_params)) return("points")
  NULL
}

# A continuous position: numbers, dates, times; not factors or text.
auto_continuous <- function(v, n) {
  length(v) == n && !is_discrete_vec(v) && is.numeric(unclass(v))
}

# What depends on the data and the plot, checked at each build.
auto_eligible <- function(self, data, plot, kind) {
  rows <- if (kind == "lines") .auto$line_rows else .auto$point_rows
  if (!isTRUE(.auto[[kind]]) || is.null(rows)) return(FALSE)
  if (!is.data.frame(data) || nrow(data) <= rows) return(FALSE)
  n <- nrow(data)
  m <- self$computed_mapping
  if (is.null(m$x) || is.null(m$y)) return(FALSE)
  if (kind == "points" && !all(names(m) %in% c("x", "y", "group", "colour"))) return(FALSE)
  ok <- tryCatch({
    if (!compat_coord_is_linear(plot)) stop("non-linear coord")
    xy <- auto_continuous(eval_mapped(m$x, data), n) &&
      auto_continuous(eval_mapped(m$y, data), n)
    col <- TRUE
    if (xy && kind == "points" && !is.null(m$colour)) {
      cv <- eval_mapped(m$colour, data)
      nlev <- if (is.factor(cv)) nlevels(cv) else length(unique(cv))
      col <- length(cv) == n && is_discrete_vec(cv) && nlev <= 64L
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
  if (kind == "lines") {
    return(compat_extend_layer(layer, NULL,
      ggfast_auto = "lines", ggfast_swapped = FALSE,
      n_bins = NULL, multiplier = 4, last_reduction = NULL,
      setup_layer = function(self, data, plot) {
        data <- compat_parent_setup_layer_plain(layer, self, data, plot)
        self$ggfast_swapped <- FALSE
        if (!auto_eligible(self, data, plot, "lines")) return(data)
        out <- tryCatch(line_fast_reduce(self, data, plot), error = auto_failed)
        if (is.null(out)) return(data)
        self$ggfast_swapped <- TRUE
        out
      }))
  }
  store <- new.env(parent = emptyenv())
  compat_extend_layer(layer, NULL,
    ggfast_auto = "points", ggfast_swapped = FALSE,
    bins = "panel", parallel = TRUE, blend = "linear",
    geom = GeomPointAutoStock,
    geom_params = list(na.rm = layer$geom_params$na.rm %||% FALSE,
                       ggfast_store = store),
    setup_layer = function(self, data, plot) {
      data <- compat_parent_setup_layer_plain(layer, self, data, plot)
      self$geom <- GeomPointAutoStock
      self$ggfast_swapped <- FALSE
      if (!auto_eligible(self, data, plot, "points")) return(data)
      mapping <- self$computed_mapping
      self$geom <- GeomPointAutoFast
      out <- tryCatch(point_fast_reduce(self, data, plot, store), error = auto_failed)
      if (is.null(out)) {
        self$geom <- GeomPointAutoStock
        self$computed_mapping <- mapping
        return(data)
      }
      self$ggfast_swapped <- TRUE
      out
    })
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
