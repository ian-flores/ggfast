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
  compat_guard("Layer$setup_layer(data, plot)",
               ggplot2::ggproto_parent(base, self)$setup_layer(data, plot))
}

compat_get_scale <- function(plot, aes) {
  compat_guard("plot@scales$get_scales()", plot@scales$get_scales(aes))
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
