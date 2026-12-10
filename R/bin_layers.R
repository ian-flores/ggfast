# Constructors of the binned layers and the once-per-session check of the
# fast binned and count stats against ggplot2 (contracts C10, C11 and C14).

# TRUE if the fast layer of `kind` ("hist", "bin2d", "hex", "count", "sum",
# or a summary kind: "boxplot", "summary", "ydensity", see summ_probe())
# gives
# ggplot2's layer_data() on a probe plot (cached per session and kind; one
# faceted, grouped, weighted plot each, about 0.05 s). Probe failures make
# the constructors return the stock layers, with one warning per session.
bins_ok <- function(kind = c("hist", "bin2d", "hex", "count", "sum", "boxplot", "summary",
                             "ydensity")) {
  kind <- match.arg(kind)
  key <- paste0("bins_ok_", kind)
  if (!is.null(.ggfast_state[[key]])) return(.ggfast_state[[key]])
  ok <- tryCatch(bins_probe(kind), error = function(e) {
    .ggfast_state$bins_why <- paste0(kind, ": ", conditionMessage(e))
    FALSE
  })
  .ggfast_state[[key]] <- isTRUE(ok)
  .ggfast_state[[key]]
}

bins_probe <- function(kind) {
  if (!compat_ok()) stop(.ggfast_state$why %||% "ggplot2 contract check failed")
  if (kind %in% summ_kinds) return(summ_probe(kind))
  d <- data.frame(
    x = c(-3, -1, 0, 0, 0.5, 1, 1, 2.5, 3, NA, 4, 0.25),
    y = c(1, 2, 2, 3, NA, 1, 0, 2, 5, 1, 3, 2),
    w = c(1, 2, 1, 1, 3, 1, 2, 1, 1, 1, 2, 4),
    g = c("a", "b", "a", "b", "a", "b", "a", "b", "a", "b", "a", "b"),
    f = rep(c("p", "q"), each = 6))
  same <- function(stock, base) {
    fast_layer <- bins_fast_layer(stock, kind, NULL, "probe")
    a <- suppressWarnings(suppressMessages(ggplot2::layer_data(base + stock)))
    b <- suppressWarnings(suppressMessages(ggplot2::layer_data(base + fast_layer)))
    st <- bins_last_build(fast_layer)
    if (!identical(a, b)) stop("layer_data() differs from ggplot2's")
    if (!identical(st$mode, "reduced") || st$stock > 0L || st$rust < 1L) {
      stop("the reduced Rust path was not used")
    }
    TRUE
  }
  aes_w <- ggplot2::aes(weight = w)
  switch(kind,
    hist = same(ggplot2::geom_histogram(aes_w, binwidth = 1, boundary = 0, closed = "left",
                                        pad = TRUE, position = "dodge"),
                ggplot2::ggplot(d, ggplot2::aes(x, fill = g)) + ggplot2::facet_wrap(~f)) &&
      same(ggplot2::geom_freqpoly(aes_w, bins = 5),
           ggplot2::ggplot(d, ggplot2::aes(x, colour = g)) + ggplot2::facet_wrap(~f)),
    bin2d = same(ggplot2::geom_bin_2d(aes_w, binwidth = c(1, 2), drop = FALSE),
                 ggplot2::ggplot(d, ggplot2::aes(x, y, group = g)) + ggplot2::facet_wrap(~f)),
    hex = {
      # without hexbin there is no stock result to compare with
      if (!requireNamespace("hexbin", quietly = TRUE)) return(TRUE)
      same(ggplot2::geom_hex(aes_w, binwidth = c(1, 1.5)),
           ggplot2::ggplot(d, ggplot2::aes(x, y, group = g)) + ggplot2::facet_wrap(~f))
    },
    # discrete x with weights and dodged fill; continuous x (with a missing
    # and repeated values) stacked by fill
    count = same(ggplot2::geom_bar(aes_w, position = "dodge"),
                 ggplot2::ggplot(d, ggplot2::aes(g, fill = f)) + ggplot2::facet_wrap(~f)) &&
      same(ggplot2::geom_bar(),
           ggplot2::ggplot(d, ggplot2::aes(y, fill = g)) + ggplot2::facet_wrap(~f)),
    sum = same(ggplot2::geom_count(aes_w),
               ggplot2::ggplot(d, ggplot2::aes(g, y, colour = f)) + ggplot2::facet_wrap(~f)))
}

bins_fallback <- function(fname, stock) {
  compat_warn_once(paste0("Falling back to ", stock, "(): ",
                          .ggfast_state$bins_why %||% .ggfast_state$why %||%
                            "contract check failed"))
}

#' Fast histogram layer for large data
#'
#' A drop-in for [ggplot2::geom_histogram()]: the same bars, with every row
#' counted in Rust. `layer_data()` is identical to `geom_histogram()`'s,
#' except that sums of non-integer weights can differ in the last digits.
#'
#' A few cases are not sped up as much: with function-valued `bins`,
#' `binwidth` or `breaks`, scale limits, or a continuous `fill`, ggplot2
#' processes every row and only the counting runs in Rust. A group whose
#' bins don't match ggplot2's, or with infinite weights, is binned by
#' ggplot2's own code, with a message.
#'
#' @inheritParams ggplot2::geom_histogram
#' @param inherit.aes If `FALSE`, the layer does not combine its mapping
#'   with the plot's default aesthetics (as in ggplot2 layers).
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
#'     palette.fill.discrete = c("#bf5a36", "#7c8a4e", "#3f5d72", "#d4a03c"),
#'     palette.fill.continuous = c("#eadbbd", "#d4a03c", "#bf5a36", "#5a2a1c"),
#'     palette.colour.continuous = c("#eadbbd", "#d4a03c", "#bf5a36", "#5a2a1c")))}
#' library(ggplot2)
#' set.seed(1)
#' n <- 1e5
#' d <- data.frame(
#'   x = c(rnorm(n), rnorm(n, 3)),
#'   g = rep(c("a", "b"), each = n)
#' )
#' ggplot(d, aes(x)) +
#'   geom_histogram_fast(bins = 60)
#'
#' # Groups, stacked as with geom_histogram()
#' ggplot(d, aes(x, fill = g)) +
#'   geom_histogram_fast(binwidth = 0.25, boundary = 0)
#'
#' # Same layer data as geom_histogram()
#' p <- ggplot(d, aes(x)) + geom_histogram(bins = 60)
#' q <- ggplot(d, aes(x)) + geom_histogram_fast(bins = 60)
#' identical(layer_data(p), layer_data(q))
#' \dontshow{ggplot2::theme_set(.old_theme)}
#' @export
geom_histogram_fast <- function(mapping = NULL, data = NULL, position = "stack", ...,
                                binwidth = NULL, bins = NULL, orientation = NA,
                                lineend = "butt", linejoin = "mitre", na.rm = FALSE,
                                show.legend = NA, inherit.aes = TRUE) {
  data <- source_arg(data)
  base <- ggplot2::geom_histogram(
    mapping = mapping, data = data, position = position, ..., binwidth = binwidth,
    bins = bins, orientation = orientation, lineend = lineend, linejoin = linejoin,
    na.rm = na.rm, show.legend = show.legend, inherit.aes = inherit.aes)
  if (!bins_ok("hist")) {
    bins_fallback("geom_histogram_fast", "geom_histogram")
    return(base)
  }
  bins_fast_layer(base, "hist", "LayerHistogramFast", "geom_histogram_fast")
}

#' Fast frequency polygon layer for large data
#'
#' A drop-in for [ggplot2::geom_freqpoly()]: the same lines, counted as
#' [geom_histogram_fast()] counts them, with the same exceptions.
#'
#' @inheritParams ggplot2::geom_freqpoly
#' @inheritParams geom_histogram_fast
#' @param stat The statistical transformation. Only the default, `"bin"`,
#'   is binned by `ggfast`; with any other stat the layer is
#'   [ggplot2::geom_freqpoly()]'s, with a message.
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
#'     palette.colour.discrete = c("#bf5a36", "#7c8a4e", "#3f5d72", "#d4a03c")))}
#' library(ggplot2)
#' set.seed(1)
#' n <- 1e5
#' d <- data.frame(
#'   x = c(rnorm(n), rnorm(n, 3)),
#'   g = rep(c("a", "b"), each = n)
#' )
#' ggplot(d, aes(x, colour = g)) +
#'   geom_freqpoly_fast(binwidth = 0.2)
#'
#' # Same layer data as geom_freqpoly()
#' p <- ggplot(d, aes(x, colour = g)) + geom_freqpoly(bins = 60)
#' q <- ggplot(d, aes(x, colour = g)) + geom_freqpoly_fast(bins = 60)
#' identical(layer_data(p), layer_data(q))
#' \dontshow{ggplot2::theme_set(.old_theme)}
#' @export
geom_freqpoly_fast <- function(mapping = NULL, data = NULL, stat = "bin",
                               position = "identity", ..., na.rm = FALSE,
                               show.legend = NA, inherit.aes = TRUE) {
  data <- source_arg(data)
  base <- ggplot2::geom_freqpoly(
    mapping = mapping, data = data, stat = stat, position = position, ...,
    na.rm = na.rm, show.legend = show.legend, inherit.aes = inherit.aes)
  if (!identical(base$stat, ggplot2::StatBin)) {
    inform_once("freqpoly_stat", paste(
      "{.fn geom_freqpoly_fast} bins only with {.code stat = \"bin\"};",
      "other stats are drawn by {.fn geom_freqpoly}."))
    return(base)
  }
  if (!bins_ok("hist")) {
    bins_fallback("geom_freqpoly_fast", "geom_freqpoly")
    return(base)
  }
  bins_fast_layer(base, "hist", "LayerFreqpolyFast", "geom_freqpoly_fast")
}

#' Fast 2D bin layer for large data
#'
#' A drop-in for [ggplot2::geom_bin_2d()]: the same tiles, with every row
#' counted in Rust. The exceptions are those of [geom_histogram_fast()];
#' here a missing or infinite weight sends its group to ggplot2's code.
#'
#' @inheritParams ggplot2::geom_bin_2d
#' @inheritParams geom_histogram_fast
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
#'     palette.fill.continuous = c("#eadbbd", "#d4a03c", "#bf5a36", "#5a2a1c"),
#'     palette.colour.continuous = c("#eadbbd", "#d4a03c", "#bf5a36", "#5a2a1c")))}
#' library(ggplot2)
#' set.seed(1)
#' n <- 2e5
#' d <- data.frame(x = rnorm(n), y = rnorm(n))
#' d$y <- d$y + d$x^2 / 2
#' ggplot(d, aes(x, y)) +
#'   geom_bin_2d_fast(bins = 80)
#'
#' # Same layer data as geom_bin_2d()
#' p <- ggplot(d, aes(x, y)) + geom_bin_2d(bins = 80)
#' q <- ggplot(d, aes(x, y)) + geom_bin_2d_fast(bins = 80)
#' identical(layer_data(p), layer_data(q))
#' \dontshow{ggplot2::theme_set(.old_theme)}
#' @export
geom_bin_2d_fast <- function(mapping = NULL, data = NULL, position = "identity", ...,
                             lineend = "butt", linejoin = "mitre", na.rm = FALSE,
                             show.legend = NA, inherit.aes = TRUE) {
  data <- source_arg(data)
  base <- ggplot2::geom_bin_2d(
    mapping = mapping, data = data, position = position, ..., lineend = lineend,
    linejoin = linejoin, na.rm = na.rm, show.legend = show.legend,
    inherit.aes = inherit.aes)
  if (!bins_ok("bin2d")) {
    bins_fallback("geom_bin_2d_fast", "geom_bin_2d")
    return(base)
  }
  bins_fast_layer(base, "bin2d", "LayerBin2dFast", "geom_bin_2d_fast")
}

#' Fast hexagon layer for large data
#'
#' A drop-in for [ggplot2::geom_hex()]: the same hexagons, with every row
#' counted in Rust, and without needing the hexbin package. The exceptions
#' are those of [geom_histogram_fast()]. Groups with missing or infinite
#' weights are binned by ggplot2's code, which needs hexbin.
#'
#' @inheritParams ggplot2::geom_hex
#' @inheritParams geom_histogram_fast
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
#'     palette.fill.continuous = c("#eadbbd", "#d4a03c", "#bf5a36", "#5a2a1c"),
#'     palette.colour.continuous = c("#eadbbd", "#d4a03c", "#bf5a36", "#5a2a1c")))}
#' library(ggplot2)
#' set.seed(1)
#' n <- 2e5
#' d <- data.frame(x = rnorm(n), y = rnorm(n))
#' d$y <- d$y + d$x^2 / 2
#' ggplot(d, aes(x, y)) +
#'   geom_hex_fast(bins = 50)
#' \dontshow{ggplot2::theme_set(.old_theme)}
#' @export
geom_hex_fast <- function(mapping = NULL, data = NULL, position = "identity", ...,
                          lineend = "butt", linejoin = "mitre", linemitre = 10,
                          na.rm = FALSE, show.legend = NA, inherit.aes = TRUE) {
  data <- source_arg(data)
  base <- ggplot2::geom_hex(
    mapping = mapping, data = data, position = position, ..., lineend = lineend,
    linejoin = linejoin, linemitre = linemitre, na.rm = na.rm,
    show.legend = show.legend, inherit.aes = inherit.aes)
  if (!bins_ok("hex")) {
    bins_fallback("geom_hex_fast", "geom_hex")
    return(base)
  }
  bins_fast_layer(base, "hex", "LayerHexFast", "geom_hex_fast")
}
