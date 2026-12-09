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

#' Histogram layer that bins in Rust
#'
#' A drop-in for `geom_histogram()`: the same bars, computed faster on large
#' data. The bins are computed exactly as `stat_bin()` computes them; only
#' the counting runs in Rust (in parallel). Before ggplot2 processes the
#' data, the layer replaces it with a few rows per group and panel that
#' give the scales the same range and the same levels; the values of all
#' rows are kept aside and counted when the stat runs. See the
#' [internals article](https://ian-flores.github.io/ggfast/articles/internals.html#histograms-2d-bins-and-hexagons).
#'
#' @section Same output as geom_histogram():
#' The layer data (`layer_data()`) equals that of `geom_histogram()` with the
#' same arguments: every column (`count`, `density`, `ncount`, `ndensity`,
#' `width`, `x`, `xmin`, `xmax`, ...), with the same `bins`, `binwidth`,
#' `breaks`, `center`, `boundary`, `closed`, `pad`, `drop` and orientation,
#' with weights, groups and `position_stack()` / `position_dodge()` /
#' `position_fill()`, facets with fixed or free scales, transformed scales
#' (e.g. `scale_x_log10()`), Date and date-time x, and the same "Removed n
#' rows" warnings for missing and infinite values. Weighted counts are sums
#' of doubles: they can differ from ggplot2's in the last bits, because the
#' order of the additions differs (R also adds in extended precision on
#' x86). Unweighted counts and integer weights are exact.
#'
#' What changes the method, not the result:
#' * With function-valued `bins`, `binwidth` or `breaks`, scale limits
#'   (`xlim()`, `limits =`), a scale `na.value`, a binned position scale, an
#'   aesthetic computed with `stage()`, a continuous aesthetic other than
#'   x / y / weight / group (e.g. `fill = z`), non-finite weights, or an x
#'   that is not a number, Date or date-time, the data is not reduced:
#'   ggplot2 processes every row and only the counting runs in Rust.
#' * A group whose bins do not match ggplot2's (checked at every build) or
#'   whose weights include infinite values is binned by ggplot2's own code,
#'   with a message.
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

#' Frequency polygon layer that bins in Rust
#'
#' A drop-in for `geom_freqpoly()`: the same lines, computed faster on large
#' data. `geom_freqpoly()` is `stat_bin()` with `pad = TRUE` drawn with
#' `geom_path()`; this layer bins with the same fast stat and the same data
#' reduction as [geom_histogram_fast()], and draws with `geom_path()`.
#'
#' @section Same output as geom_freqpoly():
#' The layer data equals that of `geom_freqpoly()` with the same arguments,
#' in the same cases and with the same exceptions as listed for
#' [geom_histogram_fast()] (sums of non-integer weights can differ in the
#' last bits). With a `stat` other than `"bin"` there is nothing to bin, and
#' the layer is `geom_freqpoly()`'s, with a message.
#'
#' `stat_bin()` with `geom = "line"`, `"step"`, `"area"` or `"point"` uses
#' the same stat; [ggfast_enable()] switches those layers too.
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

#' Heatmap of 2D bin counts that bins in Rust
#'
#' A drop-in for `geom_bin_2d()`: the same tiles, computed faster on large
#' data. The bins are computed exactly as `stat_bin_2d()` computes them;
#' only the counting runs in Rust (in parallel), on the values of all rows,
#' after the layer has replaced the data ggplot2 processes with a few rows
#' per group and panel (as [geom_histogram_fast()] does).
#'
#' @section Same output as geom_bin_2d():
#' The layer data equals that of `geom_bin_2d()` with the same arguments
#' (`bins`, `binwidth`, `breaks`, `boundary`, `center`, `closed` and
#' `drop`, each for one or both axes), with weights, groups, facets with
#' fixed or free scales, transformed scales, Date and date-time positions,
#' and the same warnings. As for [geom_histogram_fast()], sums of
#' non-integer weights can differ from ggplot2's in the last bits;
#' unweighted counts and integer weights are exact. The cases that are not
#' reduced, or binned by ggplot2's own code, are those listed for
#' [geom_histogram_fast()]; here any weight that is missing or infinite
#' sends the group to ggplot2's code.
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

#' Hexagon heatmap that bins in Rust, without the hexbin package
#'
#' A drop-in for `geom_hex()`: the same hexagons, computed faster on large
#' data and without needing the hexbin package. `stat_bin_hex()` hands the
#' binning to `hexbin::hexbin()`; this layer computes the same hexagon
#' lattice in R and assigns rows to hexagons in Rust with the same
#' arithmetic as hexbin's Fortran code, after replacing the data ggplot2
#' processes with a few rows per group and panel (as
#' [geom_histogram_fast()] does).
#'
#' @section Same output as geom_hex():
#' The layer data equals that of `geom_hex()` with the same `bins` and
#' `binwidth`, with weights, groups, facets with fixed or free scales,
#' transformed scales and the same warnings. As for
#' [geom_histogram_fast()], sums of non-integer weights can differ from
#' ggplot2's in the last bits; unweighted counts and integer weights are
#' exact.
#'
#' hexbin's Fortran code decides which of two hexagons a point near their
#' common edge belongs to by comparing squared distances. Compilers on
#' arm64 (e.g. Apple silicon, as used for the hexbin binaries there) fuse
#' the multiply and add in that comparison and compilers on x86 do not, so
#' a point within about 1e-16 (relative) of a hexagon edge can land in a
#' different hexagon on the two platforms. This layer does the same as
#' hexbin on each: fused on arm64, not fused elsewhere.
#'
#' Groups whose weights are missing or infinite, or whose data does not fit
#' hexbin's lattice (hexbin would stop with an error), are binned by
#' ggplot2's own code, which needs hexbin. The cases that are not reduced
#' are those listed for [geom_histogram_fast()].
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
