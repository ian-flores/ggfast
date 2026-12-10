# Constructors of the density layers (stats in R/density.R).

#' Fast density layer for large data
#'
#' A drop-in for [ggplot2::geom_density()]: the same curves. The passes over
#' every row run in Rust, the rest is `stats::density()`'s own code, so
#' `layer_data()` agrees with `geom_density()`'s to rounding.
#'
#' With scale limits, a scale `na.value`, a binned position scale or a
#' continuous aesthetic other than x, y and weight, ggplot2 processes every
#' row and only the sums run in Rust. Groups with fewer than two values,
#' negative or missing weights, or arguments `stats::density()` rejects
#' are left to ggplot2's own code.
#'
#' @inheritParams ggplot2::geom_density
#' @inheritParams geom_histogram_fast
#' @param stat The statistical transformation. Only the default,
#'   `"density"`, is computed by `ggfast`; with any other stat the layer is
#'   [ggplot2::geom_density()]'s, with a message.
#' @return A ggplot2 layer.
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
#'     palette.fill.discrete = c("#bf5a36", "#7c8a4e", "#3f5d72", "#d4a03c")))}
#' library(ggplot2)
#' set.seed(1)
#' n <- 1e5
#' d <- data.frame(
#'   x = c(rnorm(n), rnorm(n, 3)),
#'   g = rep(c("a", "b"), each = n)
#' )
#' ggplot(d, aes(x)) +
#'   geom_density_fast()
#'
#' # Groups, stacked as with geom_density(position = "stack")
#' ggplot(d, aes(x, fill = g)) +
#'   geom_density_fast(position = "stack", alpha = 0.8)
#'
#' # Same layer data as geom_density(), up to rounding
#' p <- ggplot(d, aes(x, colour = g)) + geom_density(bounds = c(-1, Inf))
#' q <- ggplot(d, aes(x, colour = g)) + geom_density_fast(bounds = c(-1, Inf))
#' all.equal(layer_data(p), layer_data(q), tolerance = 1e-9)
#' \dontshow{ggplot2::theme_set(.old_theme)}
#' @export
geom_density_fast <- function(mapping = NULL, data = NULL, stat = "density",
                              position = "identity", ..., outline.type = "upper",
                              lineend = "butt", linejoin = "round", linemitre = 10,
                              na.rm = FALSE, show.legend = NA, inherit.aes = TRUE) {
  data <- source_arg(data)
  base <- ggplot2::geom_density(
    mapping = mapping, data = data, stat = stat, position = position, ...,
    outline.type = outline.type, lineend = lineend, linejoin = linejoin,
    linemitre = linemitre, na.rm = na.rm, show.legend = show.legend,
    inherit.aes = inherit.aes)
  if (!identical(base$stat, ggplot2::StatDensity)) {
    inform_once("density_stat", paste(
      "{.fn geom_density_fast} computes only {.code stat = \"density\"};",
      "other stats are drawn by {.fn geom_density}."))
    return(base)
  }
  if (!dens_ok("density")) {
    dens_fallback("geom_density")
    return(base)
  }
  dens_fast_layer(base, "density", "LayerDensityFast", "geom_density_fast")
}

#' Fast 2D density layers for large data
#'
#' Drop-ins for [ggplot2::geom_density_2d()] and
#' [ggplot2::geom_density_2d_filled()]: the same contour lines and bands.
#' The kernel sums of `MASS::kde2d()` run in Rust, without the large
#' matrices kde2d needs, and ggplot2's own code draws the contours. The
#' density grid agrees with ggplot2's to rounding.
#'
#' The exceptions are those of [geom_density_fast()]. MASS must be
#' installed, as for the ggplot2 layers.
#'
#' @inheritParams ggplot2::geom_density_2d
#' @inheritParams geom_histogram_fast
#' @param stat The statistical transformation. Only the default is computed
#'   by `ggfast`; with any other stat the layer is ggplot2's, with a
#'   message.
#' @return A ggplot2 layer.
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
#'     geom = ggplot2::element_geom(ink = "#bf5a36", paper = "#fbf6ec",
#'                                  accent = "#bf5a36"),
#'     palette.colour.discrete = c("#bf5a36", "#7c8a4e", "#3f5d72", "#d4a03c"),
#'     palette.fill.continuous = c("#eadbbd", "#d4a03c", "#bf5a36", "#5a2a1c")))
#' .old_opts <- options(ggplot2.ordinal.fill = function(...)
#'   ggplot2::scale_fill_discrete(palette = grDevices::colorRampPalette(
#'     c("#eadbbd", "#d4a03c", "#bf5a36", "#5a2a1c")), ...))}
#' library(ggplot2)
#' set.seed(1)
#' n <- 1e5
#' d <- data.frame(x = rnorm(n), y = rnorm(n))
#' d$y <- d$y + d$x^2 / 2
#' ggplot(d, aes(x, y)) +
#'   geom_density_2d_fast()
#'
#' ggplot(d, aes(x, y)) +
#'   geom_density_2d_filled_fast(bins = 6)
#' \dontshow{ggplot2::theme_set(.old_theme); options(.old_opts)}
#' @export
geom_density_2d_fast <- function(mapping = NULL, data = NULL, stat = "density_2d",
                                 position = "identity", ..., contour_var = "density",
                                 lineend = "butt", linejoin = "round", linemitre = 10,
                                 na.rm = FALSE, show.legend = NA, inherit.aes = TRUE) {
  data <- source_arg(data)
  base <- ggplot2::geom_density_2d(
    mapping = mapping, data = data, stat = stat, position = position, ...,
    contour_var = contour_var, lineend = lineend, linejoin = linejoin,
    linemitre = linemitre, na.rm = na.rm, show.legend = show.legend,
    inherit.aes = inherit.aes)
  dens_layer_2d(base, "density2d", "LayerDensity2dFast", "geom_density_2d_fast",
                "geom_density_2d")
}

#' @rdname geom_density_2d_fast
#' @export
geom_density_2d_filled_fast <- function(mapping = NULL, data = NULL,
                                        stat = "density_2d_filled", position = "identity",
                                        ..., contour_var = "density", na.rm = FALSE,
                                        show.legend = NA, inherit.aes = TRUE) {
  data <- source_arg(data)
  base <- ggplot2::geom_density_2d_filled(
    mapping = mapping, data = data, stat = stat, position = position, ...,
    contour_var = contour_var, na.rm = na.rm, show.legend = show.legend,
    inherit.aes = inherit.aes)
  dens_layer_2d(base, "density2d_filled", "LayerDensity2dFilledFast",
                "geom_density_2d_filled_fast", "geom_density_2d_filled")
}

dens_layer_2d <- function(base, kind, class, fname, stock) {
  if (!identical(base$stat, dens_stock_stats()[[kind]])) {
    inform_once(paste0(kind, "_stat"), paste0(
      "{.fn ", fname, "} computes only its default stat; other stats are drawn by {.fn ",
      stock, "}."))
    return(base)
  }
  if (!dens_ok(kind)) {
    dens_fallback(stock)
    return(base)
  }
  dens_fast_layer(base, kind, class, fname)
}
