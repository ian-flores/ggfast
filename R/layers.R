# ggplot2 layers for the spike.
#
# Shortcuts taken (spike, not product):
# * stat_m4 default n_bins is the current device width in pixels (or 2000 if
#   no device is open). The panel is narrower than the device, so this is a
#   conservative over-estimate of the pixel width, not an exact match.
# * stat_m4 buckets over the x range of the whole layer (all groups/panels),
#   per group and panel, and keeps NA y rows so the line breaks there.
# * geom_point_raster colours by log1p(count) with a fixed palette and draws
#   no legend for density; colour/alpha/size aesthetics are ignored.
# * The raster from geom_point_raster is computed at draw time at the actual
#   viewport pixel size, so it is pixel-exact for the panel; it ignores
#   non-linear coords beyond what coord$transform() does to the points.

# ---------------------------------------------------------------------------
# stat_m4
# ---------------------------------------------------------------------------

default_n_bins <- function() {
  if (grDevices::dev.cur() > 1L) {
    px <- grDevices::dev.size("px")[1]
    if (is.finite(px) && px > 0) return(as.integer(ceiling(px)))
  }
  2000L
}

#' @rdname stat_m4
#' @format NULL
#' @usage NULL
#' @export
StatM4 <- ggplot2::ggproto("StatM4", ggplot2::Stat,
  required_aes = c("x", "y"),
  # Skip Stat$compute_layer's remove_missing() so NA y rows reach the kernel
  # and still break the line (as with geom_line + stat_identity).
  compute_layer = function(self, data, params, layout) {
    self$compute_panel(data = data, scales = list(), n_bins = params$n_bins,
                       multiplier = params$multiplier %||% 1)
  },
  compute_panel = function(self, data, scales, n_bins = NULL, multiplier = 1) {
    if (is.null(n_bins)) n_bins <- as.integer(ceiling(default_n_bins() * multiplier))
    if (!nrow(data)) return(data)
    g <- combine_ids(list(data$PANEL, data$group), nrow(data))
    idx <- m4_grouped_raw(as.double(data$x), as.double(data$y), g$id,
                          as.integer(g$n), NaN, NaN, as.integer(n_bins), numeric())
    data[idx, , drop = FALSE]
  }
)

#' M4 reduction as a stat, after ggplot2 has trained its scales
#'
#' Reduces each group of a line to the first, last, lowest and highest row
#' of every x bucket (at most `4 * n_bins` rows), as [geom_line_fast()] does,
#' but inside ggplot2's stat step, after the scales have been trained on
#' every row; it is therefore slower. Use as `stat_m4()` or
#' `geom_line(stat = "m4")`. It is also the fallback of [geom_line_fast()]
#' when ggplot2's internals change.
#'
#' @inheritParams ggplot2::stat_identity
#' @param inherit.aes If `FALSE`, the layer does not combine its mapping
#'   with the plot's default aesthetics (as in ggplot2 layers).
#' @param n_bins Number of x buckets. `NULL` uses the device width in pixels.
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
#' n <- 1e5
#' walk <- data.frame(x = seq_len(n), y = cumsum(rnorm(n)))
#'
#' # Reduces after ggplot2 has trained its scales on every row;
#' # geom_line_fast() reduces before that and is faster.
#' ggplot(walk, aes(x, y)) +
#'   geom_line(stat = "m4")
#'
#' # A fixed number of buckets
#' ggplot(walk, aes(x, y)) +
#'   stat_m4(n_bins = 100)
#' \dontshow{ggplot2::theme_set(.old_theme)}
#' @export
stat_m4 <- function(mapping = NULL, data = NULL, geom = "line",
                    position = "identity", ..., n_bins = NULL,
                    na.rm = FALSE, show.legend = NA, inherit.aes = TRUE) {
  ggplot2::layer(
    stat = StatM4, data = data, mapping = mapping, geom = geom,
    position = position, show.legend = show.legend, inherit.aes = inherit.aes,
    params = list(n_bins = n_bins, na.rm = na.rm, ...)
  )
}

# ---------------------------------------------------------------------------
# Density raster helpers
# ---------------------------------------------------------------------------

density_palette <- function(n = 256) grDevices::hcl.colors(n, "viridis")

# counts: w x h matrix from bin2d (x down rows, y bottom-to-top along cols).
# Returns a character raster matrix (h rows top-to-bottom, w cols) with zero
# cells transparent.
counts_to_raster <- function(counts, palette = density_palette()) {
  w <- nrow(counts); h <- ncol(counts)
  v <- log1p(as.double(counts))
  mx <- max(v)
  col <- rep(NA_character_, length(v))
  nz <- v > 0
  if (mx > 0) {
    k <- pmax(1L, as.integer(ceiling(v[nz] / mx * length(palette))))
    col[nz] <- palette[k]
  }
  dim(col) <- c(w, h)
  # to image layout: row 1 = top (largest y), col 1 = left
  t(col)[h:1, , drop = FALSE]
}

# ---------------------------------------------------------------------------
# geom_point_raster: bin at draw time, at the panel's pixel size
# ---------------------------------------------------------------------------

#' @rdname geom_point_raster
#' @format NULL
#' @usage NULL
#' @export
GeomPointRaster <- ggplot2::ggproto("GeomPointRaster", ggplot2::Geom,
  required_aes = c("x", "y"),
  default_aes = ggplot2::aes(),
  draw_key = ggplot2::draw_key_blank,
  draw_panel = function(data, panel_params, coord, parallel = FALSE,
                        palette = NULL) {
    coords <- coord$transform(data[c("x", "y")], panel_params)
    grid::gTree(
      x = coords$x, y = coords$y, parallel = parallel,
      palette = if (is.null(palette)) density_palette() else palette,
      cl = "ggfast_density_raster", name = "ggfast_density_raster"
    )
  }
)

#' @importFrom grid makeContent
#' @export
makeContent.ggfast_density_raster <- function(x) {
  w_in <- grid::convertWidth(grid::unit(1, "npc"), "inches", valueOnly = TRUE)
  h_in <- grid::convertHeight(grid::unit(1, "npc"), "inches", valueOnly = TRUE)
  dpi <- if (grDevices::dev.cur() > 1L) {
    grDevices::dev.size("px")[1] / grDevices::dev.size("in")[1]
  } else 72
  w <- max(1L, as.integer(round(w_in * dpi)))
  h <- max(1L, as.integer(round(h_in * dpi)))
  counts <- bin2d(x$x, x$y, 0, 1, 0, 1, w, h, parallel = x$parallel)
  img <- counts_to_raster(counts, x$palette)
  grid::setChildren(x, grid::gList(
    grid::rasterGrob(img, x = 0, y = 0, width = 1, height = 1,
                     just = c("left", "bottom"), interpolate = FALSE)
  ))
}

#' Scatter binned at draw time into one count image
#'
#' Draws each panel as one image of point counts per device pixel, like
#' [geom_point_fast()] with x and y only, but without a count legend. The
#' points pass through ggplot2 as usual, so the scales train on every row;
#' they are binned in Rust only when the panel is drawn, which is slower.
#' It is also the fallback of [geom_point_fast()] when ggplot2's internals
#' change.
#'
#' @inheritParams ggplot2::geom_point
#' @param inherit.aes If `FALSE`, the layer does not combine its mapping
#'   with the plot's default aesthetics (as in ggplot2 layers).
#' @param parallel Use the rayon kernel.
#' @param palette Character vector of colours for log1p(count).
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
#' n <- 1e5
#' k <- sample(3, n, replace = TRUE)
#' pts <- data.frame(
#'   x = rnorm(n, c(0, 3, 1)[k], c(1, 0.6, 0.4)[k]),
#'   y = rnorm(n, c(0, 2, -2)[k], c(1, 0.6, 0.4)[k]),
#'   cluster = factor(c("a", "b", "c")[k])
#' )
#'
#' # Bins at draw time; geom_point_fast() bins earlier and adds a count legend.
#' ggplot(pts, aes(x, y)) +
#'   geom_point_raster(palette = c("#fbf6ec", "#d4a03c", "#bf5a36", "#5a2a1c"))
#' \dontshow{ggplot2::theme_set(.old_theme)}
#' @export
geom_point_raster <- function(mapping = NULL, data = NULL, stat = "identity",
                              position = "identity", ..., parallel = FALSE,
                              palette = NULL, na.rm = FALSE,
                              show.legend = NA, inherit.aes = TRUE) {
  ggplot2::layer(
    geom = GeomPointRaster, stat = stat, data = data, mapping = mapping,
    position = position, show.legend = show.legend, inherit.aes = inherit.aes,
    params = list(parallel = parallel, palette = palette, na.rm = na.rm, ...)
  )
}

# ---------------------------------------------------------------------------
# Pre-reduction helpers (reduce BEFORE ggplot2 sees the data)
# ---------------------------------------------------------------------------

#' Reduce a line to its M4 rows before plotting
#'
#' Returns the rows of `data` that M4 keeps for `n_bins` buckets along `x`:
#' per bucket the first, last, lowest and highest row (see [m4_indices()]).
#'
#' @param data Data frame.
#' @param x,y Column names.
#' @param n_bins Number of buckets (pixel width).
#' @return `data` subset to the M4 rows.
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
#' n <- 1e5
#' walk <- data.frame(x = seq_len(n), y = cumsum(rnorm(n)))
#'
#' small <- m4_reduce(walk, n_bins = 500)
#' nrow(small)
#' ggplot(small, aes(x, y)) +
#'   geom_line()
#' \dontshow{ggplot2::theme_set(.old_theme)}
#' @export
m4_reduce <- function(data, x = "x", y = "y", n_bins = 1600L) {
  data[m4_indices(data[[x]], data[[y]], n_bins), , drop = FALSE]
}

