# Constructors of the density layers (stats in R/density.R).

#' Smoothed density layer that bins in Rust
#'
#' A drop-in for `geom_density()`: the same curves, computed faster on large
#' data. `stat_density()` calls `stats::density()`, which bins the data
#' linearly onto a grid of 512 or more points and convolves the grid with
#' the kernel by FFT. This layer runs the same steps: the passes over all
#' rows (the bandwidth rule's variance and quartiles, the weight sums and
#' the linear binning) in Rust, in parallel, and the convolution,
#' interpolation and reflection at `bounds` with R's and ggplot2's own code.
#' As the binned layers do, it replaces the data ggplot2 processes with a
#' few rows per group and panel, so the scales are trained to the same
#' range. See the
#' [internals article](https://ian-flores.github.io/ggfast/articles/internals.html#densities).
#'
#' @section Same output as geom_density(), to 1e-9:
#' The layer data (`layer_data()`) equals that of `geom_density()` with the
#' same arguments, up to floating-point rounding: every numeric column is
#' within 1e-9 times the largest absolute value of that column (the tests
#' check this; the differences measured are about 1e-14), and every other
#' column is identical. This holds for every `kernel`, `bw` (`"nrd0"`,
#' `"nrd"`, `"ucv"`, `"bcv"`, `"SJ"`, `"SJ-ste"`, `"SJ-dpi"` or a number),
#' `adjust`, `n`, `trim` and `bounds`, with weights, groups, fill or colour
#' by a discrete variable, `position_stack()`, `position_fill()` and
#' `position_identity()`, facets, `orientation = "y"`, transformed scales,
#' Date and date-time x, and the same "Removed n rows" and bounds warnings.
#' The differences come from the order in which sums are added: Rust adds
#' per thread chunk, R in row order (in extended precision on x86), and the
#' FFT spreads such last-bit differences over the grid.
#'
#' What changes the method, not the result:
#' * `bw = "ucv"`, `"bcv"` or `"SJ*"` run R's own selectors
#'   (`stats::bw.ucv()` etc.) on a copy of the group's values; they cost
#'   what they cost in `geom_density()`.
#' * Scale limits, a scale `na.value`, a binned position scale, an
#'   aesthetic computed with `stage()`, a continuous aesthetic other than
#'   x / y / weight / group (e.g. `colour = z`), weights that are not all
#'   finite, or an x that is not a number, Date or date-time: the data is
#'   not reduced, ggplot2 processes every row and only the sums run in Rust.
#' * Groups with fewer than two values (inside `bounds`), negative or
#'   missing weights, or arguments that `stats::density()` rejects are
#'   handed to ggplot2's own code, which gives its own result, warning or
#'   error.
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

#' 2D density contours with the kernel sums in Rust
#'
#' Drop-ins for `geom_density_2d()` and `geom_density_2d_filled()`: the same
#' contour lines and bands, computed faster on large data.
#' `stat_density_2d()` evaluates `MASS::kde2d()`, the exact Gaussian
#' product kernel of every row at every point of an `n` x `n` grid (no
#' binning), and draws contours of that grid with ggplot2's contour code.
#' These layers compute the same kernel sums in Rust, in parallel, without
#' the two `n` x rows matrices kde2d allocates (at 1e7 rows those take
#' 16 GB), and hand the grid to ggplot2's own contour code, so `bins`,
#' `binwidth`, `breaks`, `contour_var` and `contour = FALSE` behave as in
#' the stock layers. As the binned layers do, they replace the data ggplot2
#' processes with a few rows per group and panel. The bandwidth follows
#' ggplot2 (`MASS::bandwidth.nrd()` per axis, times `adjust`, unless `h` is
#' given).
#'
#' @section Same output as geom_density_2d(), to 1e-9:
#' The density grid (with `contour = FALSE`) equals that of the stock layer
#' up to floating-point rounding: every numeric column within 1e-9 times
#' its largest absolute value (the differences measured are about 1e-14),
#' with groups, facets, `h`, `adjust`, `n` and transformed scales. The
#' contours are computed from that grid by ggplot2, so their coordinates
#' agree to the same order. A grid value that lies within rounding of a
#' contour level could, in principle, put a contour vertex on the other
#' side of the level than in the stock layer; with real data this is not
#' expected to occur.
#'
#' The cases that are not reduced are those listed for
#' [geom_density_fast()]; groups with fewer than two rows, invalid `h`, `n`
#' or `adjust` go to ggplot2's own code. `MASS` must be installed, as for
#' the stock layers.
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
