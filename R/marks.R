# Small marks drawn as one image per panel: geom_segment_fast(),
# geom_spoke_fast(), geom_rug_fast(), geom_rect_fast(), geom_tile_fast() and
# geom_col_fast().
#
# These layers keep ggplot2's whole build (stat, position, scales, legend)
# and replace only the drawing: draw_panel() gets every row, as for the
# stock geom, and instead of one grid primitive per row it returns a gTree
# that rasterises the marks in makeContent(), where the panel's position on
# the device is known. The Rust kernels draw each mark the way ragg draws
# it (rect_ink_raw(), segment_ink_raw()), so on ragg the image has the
# pixels of the stock layer (see the layer docs for the exceptions).
# geom_col_fast() also stacks with a vectorised position_stack() (C18).
#
# A panel the image cannot draw (non-linear coord, clip = "off", a dashed
# line, rects with a border, arrows, pattern fills, ...) is drawn by the
# stock geom, with one message (none for layers switched by
# ggfast_enable()). The geometry and colours the kernels draw are checked
# once per session against the grobs of the stock geoms (C19).

# --- colours ----------------------------------------------------------------

# Palette ids for colours with alpha applied as the stock geom applies it
# (alpha(), or fill_alpha() for fills): id (1-based per row, or one id for
# all rows) into pal (straight RGBA in 0..1, 4 per colour). A missing
# colour gets alpha 0 (not drawn).
mark_palette <- function(colour, alpha, fill = FALSE) {
  fa <- if (fill) ggplot2::fill_alpha else ggplot2::alpha
  n <- length(colour)
  if (is.null(alpha)) alpha <- NA
  if (length(alpha) <= 1L || vctrs::vec_unique_count(alpha) == 1L) {
    u <- vctrs::vec_unique(colour)
    cols <- fa(u, alpha[1])
    id <- if (length(u) == 1L) 1L else vctrs::vec_match(colour, u)
  } else {
    key <- data.frame(c = colour, a = rep_len(alpha, n))
    u <- vctrs::vec_unique(key)
    cols <- fa(u$c, u$a)
    id <- vctrs::vec_match(key, u)
  }
  rgba <- grDevices::col2rgb(cols, alpha = TRUE) / 255
  rgba[, is.na(cols)] <- 0
  list(id = as.integer(id), pal = as.double(rgba))
}

# TRUE per value: a colour ragg draws (not missing, alpha above 0).
mark_visible <- function(colour) {
  if (is.null(colour)) return(FALSE)
  u <- vctrs::vec_unique(colour)
  vis <- !is.na(u)
  if (any(vis)) vis[vis] <- grDevices::col2rgb(u[vis], alpha = TRUE)[4, ] > 0
  vis[vctrs::vec_match(colour, u)]
}

mark_solid <- function(lt) {
  if (is.null(lt)) return(TRUE)
  u <- vctrs::vec_unique(lt)
  all(vapply(u, linetype_is_solid, TRUE))
}

# One value when all are equal (keeps the kernels' per-row vectors short).
mark_const <- function(v) {
  if (length(v) <= 1L || vctrs::vec_unique_count(v) == 1L) v[1] else v
}

# --- the panel grob ---------------------------------------------------------

#' @export
makeContent.ggfast_mark <- function(x) {
  a <- x$x
  px <- grDevices::dev.size("px")
  dpi <- px / grDevices::dev.size("in")
  ll <- grid::deviceLoc(grid::unit(0, "npc"), grid::unit(0, "npc"), valueOnly = TRUE)
  ur <- grid::deviceLoc(grid::unit(1, "npc"), grid::unit(1, "npc"), valueOnly = TRUE)
  L <- ll$x * dpi[1]; R <- ur$x * dpi[1]
  B <- px[2] - ll$y * dpi[2]; Tp <- px[2] - ur$y * dpi[2]
  px0 <- floor(L); py0 <- floor(Tp)
  w <- as.integer(ceiling(R) - px0); h <- as.integer(ceiling(B) - py0)
  if (w < 1L || h < 1L) return(grid::setChildren(x, grid::gList()))
  # npc -> device pixels (v down from the top), and the panel edges
  dev <- c(L, R - L, B, -(B - Tp), L, R, Tp, B)
  origin <- as.double(c(px0, py0))
  nr <- switch(a$kind,
    rect = rect_ink_raw(a$xmin, a$xmax, a$ymin, a$ymax, a$col, a$pal, dev, w, h, origin, TRUE),
    segment = segment_ink_raw(a$x0, a$y0, a$x1, a$y1, a$col, a$pal,
                              mark_half_width(a$lwd, dpi[1]), a$cap, dev, w, h, origin,
                              TRUE, FALSE),
    rug = mark_rug_native(a, dpi, dev, w, h, origin))
  nr <- structure(nr, dim = c(h, w), class = "nativeRaster", channels = 4L)
  rg <- grid::rasterGrob(nr,
    x = grid::unit(px0 / dpi[1] - ll$x, "inches"),
    y = grid::unit((px[2] - py0 - h) / dpi[2] - ll$y, "inches"),
    width = grid::unit(w / dpi[1], "inches"), height = grid::unit(h / dpi[2], "inches"),
    just = c("left", "bottom"), interpolate = FALSE, name = "ggfast_mark",
    # the kernels clip to the panel as ragg does; clipping the image again
    # would dim the pixels the panel edges cut
    vp = grid::viewport(clip = "off"))
  grid::setChildren(x, grid::gList(rg))
}

# Half the line width in device pixels (lwd 1 = 1/96 inch).
mark_half_width <- function(lwd, dpi) {
  hw <- lwd * dpi / 96 / 2
  hw[!is.finite(hw)] <- 0
  hw
}

mark_grob <- function(kind, args, name) {
  grid::gTree(x = c(list(kind = kind), args), name = name, cl = "ggfast_mark")
}

# Why a panel cannot be drawn as an image (NULL if it can).
mark_panel_unsupported <- function(coord) {
  if (!compat_marks_ok()) {
    return(paste("this version of ggplot2 (check failed:",
                 paste0(.ggfast_state$marks_why %||% "unknown", ")")))
  }
  if (!isTRUE(coord$is_linear())) return("a non-linear coord")
  if (!identical(compat_coord_clip(coord), "on")) return("a coord that does not clip to the panel")
  NULL
}

# One message per layer function and reason; none for switched layers
# (fname NULL), which then draw as the stock layer, as ggfast_enable()
# promises.
mark_inform <- function(fname, stock, why) {
  if (is.null(fname)) return(invisible(FALSE))
  inform_once(paste0("mark_", fname, "_", why), paste0(
    "{.fn ", fname, "} drew a panel with {.fn ", stock, "}: the image does not support ",
    why, "."))
}

# --- rects (geom_rect, geom_tile, geom_col) ----------------------------------

mark_rect_unsupported <- function(data, coord) {
  why <- mark_panel_unsupported(coord)
  if (!is.null(why)) return(why)
  if (is.list(data$fill)) return("pattern or gradient fills")
  lw <- data$linewidth %||% data$size
  border <- mark_visible(data$colour) & !is.na(lw) & lw > 0
  if (any(border) && !all(vapply(vctrs::vec_unique(data$linetype[border] %||% "solid"),
                                 function(l) l %in% c("blank", "0", 0), TRUE))) {
    return("rect borders (a colour set or mapped)")
  }
  NULL
}

mark_rect_grob <- function(data, panel_params, coord) {
  coords <- coord$transform(data, panel_params)
  pal <- mark_palette(coords$fill, coords$alpha, fill = TRUE)
  mark_grob("rect", list(xmin = as.double(coords$xmin), xmax = as.double(coords$xmax),
                         ymin = as.double(coords$ymin), ymax = as.double(coords$ymax),
                         col = pal$id, pal = pal$pal), "geom_rect")
}

# A child of a rect geom (GeomRect, GeomTile, GeomCol, GeomBar) drawing its
# panels as images. fname / stock: the names its messages use.
mark_rect_geom <- function(parent, fname, stock) {
  force(parent)
  ggplot2::ggproto(NULL, parent,
    draw_panel = function(self, data, panel_params, coord, lineend = "butt",
                          linejoin = "mitre") {
      why <- if (nrow(data)) mark_rect_unsupported(data, coord) else "an empty panel"
      if (is.null(why)) return(mark_rect_grob(data, panel_params, coord))
      if (nrow(data)) mark_inform(fname, stock, why)
      ggplot2::ggproto_parent(parent, self)$draw_panel(
        data, panel_params, coord, lineend = lineend, linejoin = linejoin)
    })
}

# --- segments ----------------------------------------------------------------

mark_segment_grob <- function(data, panel_params, coord, lineend, na.rm) {
  data$xend <- data$xend %||% data$x
  data$yend <- data$yend %||% data$y
  data <- ggplot2::remove_missing(data, na.rm = na.rm,
                                  c("x", "y", "xend", "yend", "linetype", "linewidth"),
                                  name = "geom_segment")
  if (!nrow(data)) return(ggplot2::zeroGrob())
  coords <- coord$transform(data, panel_params)
  pal <- mark_palette(coords$colour, coords$alpha)
  mark_grob("segment", list(x0 = as.double(coords$x), y0 = as.double(coords$y),
                            x1 = as.double(coords$xend), y1 = as.double(coords$yend),
                            col = pal$id, pal = pal$pal,
                            lwd = as.double(mark_const(coords$linewidth * ggplot2::.pt)),
                            cap = match(lineend, c("butt", "round", "square")) - 1L),
            "geom_segment")
}

mark_segment_geom <- function(parent, fname, stock) {
  force(parent)
  ggplot2::ggproto(NULL, parent,
    draw_panel = function(self, data, panel_params, coord, arrow = NULL, arrow.fill = NULL,
                          lineend = "butt", linejoin = "round", na.rm = FALSE) {
      why <- mark_panel_unsupported(coord)
      if (is.null(why) && !is.null(arrow)) why <- "arrows"
      if (is.null(why) && !mark_solid(data$linetype)) why <- "a linetype other than solid"
      if (is.null(why) && !lineend %in% c("butt", "round", "square")) why <- "this lineend"
      if (is.null(why)) return(mark_segment_grob(data, panel_params, coord, lineend, na.rm))
      mark_inform(fname, stock, why)
      ggplot2::ggproto_parent(parent, self)$draw_panel(
        data, panel_params, coord, arrow = arrow, arrow.fill = arrow.fill,
        lineend = lineend, linejoin = linejoin, na.rm = na.rm)
    })
}

# --- rugs ----------------------------------------------------------------------

mark_rug_grob <- function(data, panel_params, coord, lineend, sides, length) {
  coords <- coord$transform(data, panel_params)
  if (inherits(coord, "CoordFlip")) sides <- chartr("tblr", "rlbt", sides)
  pal <- mark_palette(coords$colour, coords$alpha)
  lw <- data$linewidth %||% data$size
  mark_grob("rug", list(x = if (!is.null(coords$x)) as.double(coords$x),
                        y = if (!is.null(coords$y)) as.double(coords$y),
                        sides = sides, length = length, col = pal$id, pal = pal$pal,
                        lwd = as.double(mark_const(lw * ggplot2::.pt)),
                        cap = match(lineend, c("butt", "round", "square")) - 1L),
            "geom_rug")
}

# The rug's strokes in GeomRug's drawing order (x at the bottom, x at the
# top, y on the left, y on the right), as one image.
mark_rug_native <- function(a, dpi, dev, w, h, origin) {
  hlen <- grid::convertHeight(a$length, "npc", valueOnly = TRUE)
  wlen <- grid::convertWidth(a$length, "npc", valueOnly = TRUE)
  sides <- which(c(grepl("b", a$sides), grepl("t", a$sides),
                   grepl("l", a$sides), grepl("r", a$sides))) - 1L
  rug_ink_raw(a$x %||% double(), a$y %||% double(), sides, hlen, wlen, a$col, a$pal,
              mark_half_width(a$lwd, dpi[1]), a$cap, dev, w, h, origin, TRUE, TRUE)
}

mark_rug_geom <- function(fname, stock) {
  parent <- ggplot2::GeomRug
  ggplot2::ggproto(NULL, parent,
    draw_panel = function(self, data, panel_params, coord, lineend = "butt", sides = "bl",
                          outside = FALSE, length = grid::unit(0.03, "npc")) {
      why <- mark_panel_unsupported(coord)
      if (is.null(why) && !isFALSE(outside)) why <- "outside = TRUE"
      if (is.null(why) && !grid::is.unit(length)) why <- "a length that is not a unit"
      if (is.null(why) && !mark_solid(data$linetype)) why <- "a linetype other than solid"
      if (is.null(why) && !lineend %in% c("butt", "round", "square")) why <- "this lineend"
      if (is.null(why)) return(mark_rug_grob(data, panel_params, coord, lineend, sides, length))
      mark_inform(fname, stock, why)
      ggplot2::ggproto_parent(parent, self)$draw_panel(
        data, panel_params, coord, lineend = lineend, sides = sides, outside = outside,
        length = length)
    })
}

# --- layers --------------------------------------------------------------------

# The stock layer drawn by an image-drawing geom (and, for stacked bars,
# stacked by the vectorised stack).
mark_layer <- function(layer, geom, ...) {
  compat_extend_layer(layer, NULL, geom = geom, ...)
}

GeomSegmentMark <- mark_segment_geom(ggplot2::GeomSegment, "geom_segment_fast", "geom_segment")
GeomSpokeMark <- mark_segment_geom(ggplot2::GeomSpoke, "geom_spoke_fast", "geom_spoke")
GeomRugMark <- mark_rug_geom("geom_rug_fast", "geom_rug")
GeomRectMark <- mark_rect_geom(ggplot2::GeomRect, "geom_rect_fast", "geom_rect")
GeomTileMark <- mark_rect_geom(ggplot2::GeomTile, "geom_tile_fast", "geom_tile")
GeomColMark <- mark_rect_geom(ggplot2::GeomCol, "geom_col_fast", "geom_col")

#' Segments, spokes and rugs drawn as one image per panel
#'
#' Drop-ins for `geom_segment()`, `geom_spoke()` and `geom_rug()` that draw
#' the same strokes faster on large data: on ragg the same pixels, except
#' where strokes overlap, which differ by a few levels of 255. ggplot2
#' builds the layer as usual (stat, position, scales, legend); only the
#' drawing changes. Instead of one grid segment per row,
#' each panel is one image in which every segment is stroked the way ragg
#' strokes a line (the same outline, line ends and coverage arithmetic,
#' clipped to the panel as ragg clips it) and composited in data order.
#' The cost of a row is then a few hundred nanoseconds in Rust instead of a
#' call into the graphics device.
#'
#' @section Same pixels as geom_segment(), except where strokes overlap:
#' On ragg every segment covers the same pixels with the same coverage as
#' with the stock layer. Where segments do not overlap the pixels are the
#' same; where several overlap, ragg composites each segment in 8 bits and
#' the image composites in floating point, so overlapping anti-aliased
#' edges and translucent segments differ by a few levels of 255. Measured
#' 2026-12-08 on 3,000 random segments and rugs at 500 x 350 px: at most 2
#' levels for segments of one opaque colour, at most 4 with `alpha = 0.5`
#' and three colours, at most 3 for a rug of one colour and 5 with
#' `alpha = 0.3`. At 1e6 and 1e7 rows (1600 x 1000 px): segments of one
#' colour at most 2 levels, three colours with `alpha = 0.5` at most 8
#' levels. Where many partly covered or translucent strokes pile up, ragg's
#' 8-bit compositing stops short of the full colour (a pixel stays up to
#' about 1 / (2 * a) levels from it, a being the stroke's coverage times
#' its alpha) and the image does not: a rug of 1e6 or 1e7 rows differed by
#' up to 21 levels in 0.09 percent of the pixels.
#' Other devices anti-alias in their own way, so there the image is close
#' to, not the same as, the stock layer's; on vector devices (pdf, svg)
#' the layer is an image.
#'
#' A rug of one colour and line width (the usual case) is drawn by grouping
#' the rows whose strokes have the same integer outline in AGG's subpixel
#' grid: each outline is rasterised once and composited as many times as
#' rows have it, which gives the image of drawing every row up to
#' floating-point rounding (within one level).
#'
#' @section When the ggplot2 layer draws it instead:
#' A panel is drawn by the stock geom, with one message, when the coord is
#' not linear or does not clip to the panel (`clip = "off"`), with arrows,
#' a linetype other than solid, or a rug with `outside = TRUE`.
#'
#' @inheritParams ggplot2::geom_segment
#' @inheritParams ggplot2::geom_rug
#' @return A ggplot2 layer.
#' @seealso [ggfast_enable()] to use them for plain `geom_segment()`,
#'   `geom_spoke()` and `geom_rug()` layers.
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
#' n <- 2e4
#' d <- data.frame(x = rnorm(n), y = rnorm(n))
#' d$xend <- d$x + rnorm(n, sd = 0.1)
#' d$yend <- d$y + rnorm(n, sd = 0.1)
#'
#' ggplot(d, aes(x, y, xend = xend, yend = yend)) +
#'   geom_segment_fast(alpha = 0.3)
#'
#' ggplot(d, aes(x, y)) +
#'   geom_point_fast() +
#'   geom_rug_fast(alpha = 0.1)
#' \dontshow{ggplot2::theme_set(.old_theme)}
#' @export
geom_segment_fast <- function(mapping = NULL, data = NULL, stat = "identity",
                              position = "identity", ..., arrow = NULL, arrow.fill = NULL,
                              lineend = "butt", linejoin = "round", na.rm = FALSE,
                              show.legend = NA, inherit.aes = TRUE) {
  mark_layer(ggplot2::geom_segment(
    mapping = mapping, data = data, stat = stat, position = position, ...,
    arrow = arrow, arrow.fill = arrow.fill, lineend = lineend, linejoin = linejoin,
    na.rm = na.rm, show.legend = show.legend, inherit.aes = inherit.aes), GeomSegmentMark)
}

#' @rdname geom_segment_fast
#' @export
geom_spoke_fast <- function(mapping = NULL, data = NULL, stat = "identity",
                            position = "identity", ..., arrow = NULL, arrow.fill = NULL,
                            lineend = "butt", linejoin = "round", na.rm = FALSE,
                            show.legend = NA, inherit.aes = TRUE) {
  mark_layer(ggplot2::geom_spoke(
    mapping = mapping, data = data, stat = stat, position = position, ...,
    arrow = arrow, arrow.fill = arrow.fill, lineend = lineend, linejoin = linejoin,
    na.rm = na.rm, show.legend = show.legend, inherit.aes = inherit.aes), GeomSpokeMark)
}

#' @rdname geom_segment_fast
#' @export
geom_rug_fast <- function(mapping = NULL, data = NULL, stat = "identity",
                          position = "identity", ..., lineend = "butt", sides = "bl",
                          outside = FALSE, length = grid::unit(0.03, "npc"), na.rm = FALSE,
                          show.legend = NA, inherit.aes = TRUE) {
  mark_layer(ggplot2::geom_rug(
    mapping = mapping, data = data, stat = stat, position = position, ...,
    lineend = lineend, sides = sides, outside = outside, length = length,
    na.rm = na.rm, show.legend = show.legend, inherit.aes = inherit.aes), GeomRugMark)
}

#' Rects, tiles and bars drawn as one image per panel
#'
#' Drop-ins for `geom_rect()`, `geom_tile()` and `geom_col()` that draw the
#' same rects faster on large data: on ragg the same pixels for opaque
#' fills. ggplot2 builds the layer as usual; only the drawing changes: each
#' panel is one image in which every rect is filled the way ragg fills a
#' rect without a border, in data order. `geom_col_fast()` also stacks the
#' bars (`position_stack()`, `position_fill()`) with a vectorised version
#' of ggplot2's stack, which otherwise makes one R call per x position.
#'
#' @section Same pixels as geom_rect():
#' ragg rounds the corners of a rect without a border to whole device
#' pixels (its `snap_rect` option, on by default), so such a rect covers
#' whole pixels, except where the panel edge cuts it. The image applies the
#' same rounding and the same clipping, so on ragg it has the stock layer's
#' pixels: every opaque fill exactly, and translucent fills exactly where
#' they do not overlap. Where translucent rects overlap, or cut by the
#' panel edge, ragg composites in 8 bits and the image in floating point:
#' measured 2026-12-08 at most 3 levels of 255 (300 random rects with
#' `alpha = 0.4`), and 1 level for translucent tiles on the panel edge.
#' Measured the same day at 500 x 350 px and three panel offsets: identical
#' PNGs for `geom_tile()` and stacked `geom_col()` with opaque fills.
#' A rect narrower than half a pixel can vanish in both. Other
#' devices do not round, so there the image is close to, not the same as,
#' the stock layer's; on vector devices (pdf, svg) the layer is an image.
#'
#' The stack of `geom_col_fast()` gives the stock stack's numbers (checked
#' once per session against `position_stack()` and `position_fill()` on a
#' probe; if they differ the stock position is used). It adds the heights
#' in the same order; on x86, R's own `cumsum()` adds in extended
#' precision, so there the heights can differ in the last bits. Dodged
#' bars use the stock position.
#'
#' @section When the ggplot2 layer draws it instead:
#' A panel is drawn by the stock geom, with one message, when a rect has a
#' visible border (`colour` set or mapped, with a line width above 0), the
#' fill is a pattern or gradient, or the coord is not linear or does not
#' clip to the panel.
#'
#' @inheritParams ggplot2::geom_rect
#' @inheritParams ggplot2::geom_col
#' @return A ggplot2 layer.
#' @seealso [ggfast_enable()] to use them for plain `geom_rect()`,
#'   `geom_tile()`, `geom_col()` and `geom_bar(stat = "identity")` layers.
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
#' grid <- expand.grid(x = 1:300, y = 1:200)
#' grid$z <- sin(grid$x / 20) + cos(grid$y / 15) + rnorm(nrow(grid), sd = 0.2)
#' ggplot(grid, aes(x, y, fill = z)) +
#'   geom_tile_fast()
#'
#' sales <- data.frame(day = rep(1:2000, 3), store = rep(c("a", "b", "c"), each = 2000),
#'                     amount = rexp(6000))
#' ggplot(sales, aes(day, amount, fill = store)) +
#'   geom_col_fast()
#' \dontshow{ggplot2::theme_set(.old_theme)}
#' @export
geom_rect_fast <- function(mapping = NULL, data = NULL, stat = "identity",
                           position = "identity", ..., lineend = "butt", linejoin = "mitre",
                           na.rm = FALSE, show.legend = NA, inherit.aes = TRUE) {
  mark_layer(ggplot2::geom_rect(
    mapping = mapping, data = data, stat = stat, position = position, ...,
    lineend = lineend, linejoin = linejoin, na.rm = na.rm, show.legend = show.legend,
    inherit.aes = inherit.aes), GeomRectMark)
}

#' @rdname geom_rect_fast
#' @export
geom_tile_fast <- function(mapping = NULL, data = NULL, stat = "identity",
                           position = "identity", ..., lineend = "butt", linejoin = "mitre",
                           na.rm = FALSE, show.legend = NA, inherit.aes = TRUE) {
  mark_layer(ggplot2::geom_tile(
    mapping = mapping, data = data, stat = stat, position = position, ...,
    lineend = lineend, linejoin = linejoin, na.rm = na.rm, show.legend = show.legend,
    inherit.aes = inherit.aes), GeomTileMark)
}

#' @rdname geom_rect_fast
#' @export
geom_col_fast <- function(mapping = NULL, data = NULL, stat = "identity",
                          position = "stack", ..., just = 0.5, lineend = "butt",
                          linejoin = "mitre", na.rm = FALSE, show.legend = NA,
                          inherit.aes = TRUE) {
  l <- ggplot2::geom_col(
    mapping = mapping, data = data, stat = stat, position = position, ...,
    just = just, lineend = lineend, linejoin = linejoin, na.rm = na.rm,
    show.legend = show.legend, inherit.aes = inherit.aes)
  mark_col_layer(l, GeomColMark)
}

# A bar layer with the image geom, stacked by the vectorised stack when
# its position is position_stack() or position_fill() (C18).
mark_col_layer <- function(l, geom) {
  if (inherits(l$position, "PositionStack") && stack_fast_ok("bars")) {
    return(mark_layer(l, geom, position = position_stack_bars(l$position)))
  }
  mark_layer(l, geom)
}

# --- ggfast_enable() -----------------------------------------------------------

# The stock geoms the marks switch takes over, with their image-drawing
# children for switched layers (no messages: a panel the image cannot draw
# is drawn as the stock layer). The stock geoms are looked up in ggplot2
# when a layer is added: the copies a built package holds are not
# identical() to them.
mark_auto_geoms <- list(
  GeomSegment = mark_segment_geom(ggplot2::GeomSegment, NULL, NULL),
  GeomSpoke = mark_segment_geom(ggplot2::GeomSpoke, NULL, NULL),
  GeomRug = mark_rug_geom(NULL, NULL),
  GeomRect = mark_rect_geom(ggplot2::GeomRect, NULL, NULL),
  GeomTile = mark_rect_geom(ggplot2::GeomTile, NULL, NULL),
  GeomCol = mark_rect_geom(ggplot2::GeomCol, NULL, NULL),
  GeomBar = mark_rect_geom(ggplot2::GeomBar, NULL, NULL))

# The image geom for a plain layer's geom (stat identity), or NULL.
mark_auto_geom <- function(l) {
  if (!identical(l$stat, ggplot2::StatIdentity)) return(NULL)
  for (nm in names(mark_auto_geoms)) {
    if (identical(l$geom, getExportedValue("ggplot2", nm))) return(mark_auto_geoms[[nm]])
  }
  NULL
}

# A child of the user's layer whose setup_layer() decides at each build
# whether the layer is drawn as an image (more than mark_rows rows and the
# switch still on); stacked bars then also use the vectorised stack.
auto_wrap_marks <- function(layer) {
  force(layer)
  geom <- mark_auto_geom(layer)
  stack <- if (inherits(layer$geom, "GeomBar") && inherits(layer$position, "PositionStack")) {
    position_stack_bars(layer$position)
  }
  compat_extend_layer(layer, NULL,
    ggfast_auto = "marks", ggfast_swapped = FALSE,
    setup_layer = function(self, data, plot) {
      data <- compat_parent_setup_layer_plain(layer, self, data, plot)
      self$geom <- layer$geom
      self$position <- layer$position
      self$ggfast_swapped <- FALSE
      rows <- .auto$mark_rows
      if (!isTRUE(.auto$marks) || is.null(rows) || !is.data.frame(data) || nrow(data) <= rows) {
        return(data)
      }
      self$geom <- geom
      if (!is.null(stack) && stack_fast_ok("bars")) self$position <- stack
      self$ggfast_swapped <- TRUE
      data
    })
}
