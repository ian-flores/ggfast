# Reduce-first layers.
#
# Mechanism: the layer instance returned by ggplot2::layer() is subclassed
# (see compat-ggplot2.R) to override setup_layer(). In ggplot2 4.0.5
# ggplot_build() calls, in order:
#   layer_data -> setup_layer -> layout$setup (facets, PANEL) ->
#   compute_aesthetics -> scales$transform_df -> train_position ->
#   map_position -> compute_statistic -> ...
# setup_layer() gets the raw layer data AND the plot (mapping, facet, scales,
# coord), so it is the earliest point where we can evaluate x / y / grouping /
# facet variables and shrink the data before any O(n) ggplot2 work.
# All internal access goes through compat-ggplot2.R.

eval_mapped <- function(quo, data) {
  rlang::eval_tidy(quo, data = data)
}

is_discrete_vec <- function(v) is.factor(v) || is.character(v) || is.logical(v)

# Integer group ids 1..G for the combination of the given columns (list of
# equal-length vectors). Returns list(id = integer(0), n = 1) for no columns.
combine_ids <- function(cols, n) {
  cols <- Filter(function(v) length(v) == n, cols)
  if (!length(cols)) return(list(id = integer(), n = 1L))
  if (length(cols) == 1L && is.factor(cols[[1]]) && !anyNA(cols[[1]])) {
    id <- as.integer(cols[[1]])
    return(list(id = id, n = nlevels(cols[[1]])))
  }
  df <- vctrs::new_data_frame(unname(cols), n = n)
  names(df) <- paste0("v", seq_along(cols))
  id <- vctrs::vec_group_id(df)
  list(id = as.integer(id), n = attr(id, "n"))
}

# Facet variable values per row (evaluated like ggplot2 does: quosures on the
# layer data; variables missing from this layer's data are skipped, so the
# layer is repeated across those panels, as in ggplot2).
facet_columns <- function(plot, data, fq = compat_facet_quos(plot)) {
  out <- list()
  for (nm in names(fq$all)) {
    v <- tryCatch(rlang::eval_tidy(fq$all[[nm]], data = data), error = function(e) NULL)
    if (!is.null(v) && length(v) == nrow(data)) out[[nm]] <- v
  }
  out
}

scale_trans <- function(plot, aes) {
  tr <- compat_scale_transformation(compat_get_scale(plot, aes))
  if (is.null(tr) || identical(tr$name, "identity")) NULL else tr
}

# Visible window for one position aesthetic in transformed space:
# coord_cartesian(xlim=) wins over scale limits; NA = use data range.
position_window <- function(plot, aes, tr, flip = FALSE) {
  win <- c(NA_real_, NA_real_)
  sl <- compat_scale_limits(compat_get_scale(plot, aes))  # transformed space
  if (!is.null(sl)) win <- sl
  # coord limits are per aesthetic, also under coord_flip (verified in
  # ggplot2 4.0.5: coord_flip(xlim =) limits the x aesthetic)
  cl <- compat_coord_limits(plot, aes)                     # data units
  if (!is.null(cl)) {
    cl <- as.double(if (is.null(tr)) cl else tr$transform(cl))
    win <- ifelse(is.na(cl), win, cl)
  }
  win <- sort(win, na.last = TRUE)
  win[!is.finite(win)] <- NaN
  win
}

position_values <- function(v, tr, what) {
  if (is_discrete_vec(v)) {
    cli::cli_abort("{what} needs a continuous position; got a discrete one.")
  }
  if (!is.null(tr)) v <- tr$transform(v)
  as.double(v)
}

default_px <- function() {
  if (grDevices::dev.cur() > 1L) {
    px <- grDevices::dev.size("px")
    if (all(is.finite(px)) && all(px > 0)) return(as.integer(ceiling(px)))
  }
  c(2000L, 1250L)
}

# ---------------------------------------------------------------------------
# geom_line_fast
# ---------------------------------------------------------------------------

# Reduce one build's layer data. Returns the subset data (attributes kept).
# Also used by geom_step_fast() (fname): the M4 rows of a step are the rows
# that keep every bucket's vertical extent and its entry and exit values.
line_fast_reduce <- function(self, data, plot, fname = "geom_line_fast") {
  if (is_ggfast_source(data)) {
    # read in batches, or all rows (R/sources.R)
    res <- line_source_reduce(self, data, plot, fname)
    if (isTRUE(res$done)) return(res$data)
    data <- res$data
  }
  lay <- attr(data, "layout")
  if (!is.data.frame(data) || nrow(data) == 0L) return(data)
  n <- nrow(data)
  m <- self$computed_mapping
  if (is.null(m$x) || is.null(m$y)) return(data)
  if (!compat_coord_is_linear(plot)) {
    inform_nonlinear(fname)
    return(data)
  }
  orient_y <- identical(self$geom_params$orientation, "y")
  flip <- compat_coord_is_flipped(plot)
  ax <- if (orient_y) "y" else "x"      # axis the line runs along
  vx <- if (orient_y) "x" else "y"
  # the run axis is drawn vertically for orientation "y" xor coord_flip
  px_dim <- if (xor(orient_y, flip)) 2L else 1L
  nb <- self$n_bins %||% as.integer(ceiling(default_px()[px_dim] * self$multiplier))
  if (n <= 4L * nb) return(data)
  tr <- scale_trans(plot, ax)
  a <- position_values(eval_mapped(m[[ax]], data), tr, paste0(fname, "()"))
  v <- eval_mapped(m[[vx]], data)
  if (is_discrete_vec(v)) cli::cli_abort("{.fn {fname}} needs a continuous {vx}.")
  v <- as.double(v)
  # grouping: discrete mapped aesthetics (as ggplot2's add_group), crossed
  # with facet panels
  others <- setdiff(names(m), c("x", "y", "label"))
  gcols <- list()
  for (aa in others) {
    val <- eval_mapped(m[[aa]], data)
    if (aa == "group" || is_discrete_vec(val)) gcols[[aa]] <- val
  }
  fq <- compat_facet_quos(plot)
  aid <- combine_ids(gcols, n)
  pid <- combine_ids(facet_columns(plot, data, fq), n)
  Ga <- as.integer(aid$n); Gp <- as.integer(pid$n)
  gid <- if (!length(aid$id) && !length(pid$id)) integer() else {
    (if (length(aid$id)) aid$id else 1L) + ((if (length(pid$id)) pid$id else 1L) - 1L) * Ga
  }
  G <- Ga * Gp
  win <- position_window(plot, ax, tr, flip)
  gw <- numeric()
  free <- if (ax == "x") fq$free_x else fq$free_y
  if (isTRUE(free) && Gp > 1L) {
    # free scales: bucket each panel over its own range of the run axis
    rp <- matrix(range2d_grouped_raw(a, a, pid$id, Gp), nrow = 8L)
    panel_of <- (seq_len(G) - 1L) %/% Ga + 1L
    gw <- as.double(rbind(rp[1, panel_of], rp[2, panel_of]))
    if (!is.nan(win[1])) gw[c(TRUE, FALSE)] <- win[1]
    if (!is.nan(win[2])) gw[c(FALSE, TRUE)] <- win[2]
  }
  idx <- m4_grouped_raw(a, v, gid, as.integer(G), win[1], win[2], as.integer(nb), gw)
  info <- list(n_bins = nb, n_groups = G, window = win, axis = ax,
               per_panel_windows = length(gw) > 0, mode = "rows")
  self$last_reduction <- c(list(n_in = n, n_out = length(idx)), info)
  # raster mode (layers with a store: the fast layers and, since they get
  # one too, lines and steps switched by ggfast_enable())
  raster <- if (is.null(self$ggfast_store)) FALSE else self$raster %||% NA
  if (!isFALSE(raster)) {
    out <- line_ink_build(self, data, plot, fname, idx, info, orient_y, flip, raster)
    if (!is.null(out)) {
      attr(out, "layout") <- lay
      return(out)
    }
  }
  out <- data[idx, , drop = FALSE]
  attr(out, "layout") <- lay
  out
}

# A noisy line: one whose rows travel up and down inside a pixel column far
# more than its M4 rows do. Excess vertical travel (all rows minus M4 rows,
# summed over groups) in device pixels per device pixel along the run axis.
# The full line strokes all that travel, the M4 line does not, so where it is
# large the M4 line is visibly thinner and lighter (see
# bench/line_dense.R for the measurements behind line_ink_min_excess).
line_excess_travel <- function(run, val, ids, idx, plot, vx, flip, orient_y) {
  tv <- line_travel_raw(run, val, ids$gid, as.integer(ids$G), idx)
  vr <- tv[3:4]
  wv <- position_window(plot, vx, scale_trans(plot, vx), flip)
  vr <- ifelse(is.nan(wv), vr, wv)
  span <- vr[2] - vr[1]
  if (!is.finite(span) || span <= 0) return(0)
  px <- default_px()
  rdim <- if (xor(orient_y, flip)) 2L else 1L
  max(tv[1] - tv[2], 0) / span * px[3L - rdim] / px[rdim]
}

# Excess travel (pixels per pixel column) above which raster = NA draws a
# line or step as an image.
line_ink_min_excess <- 0.05

# Raster mode of geom_line_fast() / geom_step_fast(): the full line drawn as
# an image by the path kernel (rows sorted per group as GeomLine sorts them,
# steps expanded as stairstep() expands them), when raster is TRUE or the
# line is noisy. NULL: draw the M4 rows.
line_ink_build <- function(self, data, plot, fname, idx, info, orient_y, flip, raster) {
  n <- nrow(data)
  m <- self$computed_mapping
  x_raw <- eval_mapped(m$x, data)
  y_raw <- eval_mapped(m$y, data)
  if (is_discrete_vec(x_raw) || is_discrete_vec(y_raw)) return(NULL)
  xt <- position_values(x_raw, scale_trans(plot, "x"), paste0(fname, "()"))
  yt <- position_values(y_raw, scale_trans(plot, "y"), paste0(fname, "()"))
  ids <- family_ids(plot, data, n, exact_group_cols(m, data, c("x", "y")))
  if (is.na(raster)) {
    ex <- line_excess_travel(if (orient_y) yt else xt, if (orient_y) xt else yt, ids, idx,
                             plot, if (orient_y) "x" else "y", flip, orient_y)
    self$last_reduction$excess_travel <- ex
    if (ex <= line_ink_min_excess) return(NULL)
    info$excess_travel <- ex
  }
  kind <- if (identical(fname, "geom_step_fast")) "step" else "line"
  ink_try(self, data, plot, x_raw, y_raw, xt, yt, ids, idx, info, ink_fname(self, fname),
          kind = kind, run_y = orient_y)
}

line_fallback_layer <- function(mapping, data, position, n_bins, multiplier,
                                na.rm, show.legend, inherit.aes, ...) {
  ggplot2::layer(
    geom = ggplot2::GeomLine, stat = StatM4, data = data, mapping = mapping,
    position = position, show.legend = show.legend, inherit.aes = inherit.aes,
    params = list(n_bins = n_bins, multiplier = multiplier, na.rm = na.rm, ...))
}

#' Line layer drawn as an exact image, or from each pixel column's extremes
#'
#' A drop-in for `geom_line()` that draws the same line faster on large
#' data: a noisy line as one image per panel, stroked from every row the
#' way ragg strokes a polyline, which on ragg has the same pixels as
#' `geom_line()` (see "Raster mode"); a smooth line from a few rows per
#' pixel, which differs only in anti-aliased pixels (see "Not
#' pixel-identical to geom_line()"). Those rows are, per group, panel and x
#' bucket (4 per pixel by default), the first, last, lowest and highest row
#' (M4 decimation). A line is noisy when its rows go up and down many times
#' within a pixel column.
#'
#' The reduction runs in Rust before ggplot2 trains scales or maps
#' positions: the layer evaluates the x, y, grouping and facet variables on
#' the raw data and keeps only the selected rows; every other column flows
#' through ggplot2 unchanged.
#'
#' Details and limits:
#' * Groups follow ggplot2's rule: every discrete mapped aesthetic plus
#'   `group`, crossed with the facet variables. Continuous aesthetics (e.g.
#'   `colour = y`) do not split groups; their values come from the retained
#'   rows, so colour along a line is sampled at the kept points.
#' * x need not be sorted (a sort permutation is computed in Rust when any
#'   group is unsorted).
#' * Non-finite x rows are all passed through, so ggplot2 removes NA x with
#'   its usual "Removed n rows" warning and draws Inf x at the panel edge.
#' * Non-finite y: each run of one kind (NA/NaN, +Inf, -Inf) keeps its first
#'   and last row. NA therefore breaks the line and Inf runs are drawn along
#'   the panel edge, as with `geom_line()`; an NA inside an Inf run still
#'   breaks it.
#' * Buckets are equal-width in the position scale's transformed space
#'   (e.g. log10 for a log10 x scale), over the coord limits if set, else
#'   scale limits if set, else the data range. With free facet scales along
#'   the line's axis each panel is bucketed over its own range.
#' * `orientation = "y"` buckets along y and keeps x extremes. With
#'   `coord_flip()` (or orientation "y") the bucket count is based on the
#'   device height instead of its width.
#' * Non-linear coords (`coord_polar()`, `coord_transform()`, ...): the
#'   full data is drawn (correct, but no faster), with a message once per
#'   session.
#' * `n_bins` defaults to the device size in pixels along the line's axis
#'   times `multiplier` (2000 px if no device is open). Data with at most
#'   `4 * n_bins` rows (16 per pixel by default) is drawn as it is.
#' * If ggplot2's internals differ from what ggfast relies on (checked once
#'   per session), the layer falls back to `geom_line(stat = "m4")`, which
#'   draws the same picture more slowly, with one warning per session.
#'
#' @section Raster mode:
#' With `raster = NA` (the default) a line is drawn as an image when the
#' layer reduces it (more than `4 * n_bins` rows) and it is noisy: per
#' group, rows sorted along the line, the sum of the vertical steps between
#' consecutive rows (its vertical travel) exceeds that of its M4 rows by
#' more than 0.05 device pixels per pixel column. A smooth line travels
#' between its bucket extremes only, so its excess is zero and it keeps its
#' M4 rows, which draw nearly the same picture (below); a random walk of
#' 1e6 rows on a 1600 px wide device has an excess of about 400 px. Even
#' noise of 0.003 px per row adds up over the hundreds of rows in a pixel
#' column, and the M4 picture then differs visibly (measured mean
#' difference over ink pixels 17 of 255). `raster = TRUE` always draws the
#' image (when supported), `raster = FALSE` never.
#'
#' The image is drawn when the panel is drawn, at the device's resolution:
#' every row of each group, sorted as `geom_line()` sorts them (by x, or
#' by y with `orientation = "y"`; ties in data order), split at missing
#' values, stroked as ragg strokes a polyline (the same outline, round
#' joins and caps, and coverage arithmetic) and clipped to the panel as ragg
#' clips it. ggplot2 gets a few rows (one per group and two per panel) for
#' the scales and the legend, and gives the same "Removed n rows" warning as
#' for `geom_line()`. It needs what the raster mode of [geom_path_fast()]
#' needs: a solid linetype, round joins, no arrow, the identity position,
#' `colour`, `alpha` and `linewidth` constant within each group, and a coord
#' that clips to the panel; otherwise the M4 rows are drawn, with a message.
#' With ragg the image has the same pixels as `geom_line()` for a line of
#' one opaque colour, except that a pixel covered exactly half by black ink
#' is one level off in red; where groups of different colours, or with
#' `alpha` below 1, overlap, the colours are composited in floating point
#' rather than in 8 bits per group (within 3 levels). Other devices draw
#' lines with their own anti-aliasing, so there the image is close to, not
#' the same as, `geom_line()`; on vector devices (pdf, svg) the line is an
#' image.
#'
#' Measured on 1600 x 1000 ragg PNGs at 72 and 144 dpi and two panel
#' offsets (file `line_dense_*.csv` in the benchmark results): for a random
#' walk of 1e6 and 1e7 rows, at most 0.002 percent of the pixels differed
#' from `geom_line()`, by one level; the M4 rows differed in 0.5 to 1.6
#' percent of the pixels, by up to 249 levels. The image strokes every row,
#' so it is slower than the M4 rows: 0.67 s against 0.19 s at 1e7 rows
#' (`geom_line()`: 12.0 s), 0.16 s against 0.13 s at 1e6 (1.21 s). A smooth
#' line keeps its M4 rows; checking whether it is noisy costs a pass over
#' the rows (0.20 s against 0.16 s at 1e7). Unsorted x costs a sort: 1.9 s
#' at 1e7 shuffled rows.
#'
#' @section Not pixel-identical to geom_line():
#' This section is about the M4 rows (`raster = FALSE`, or a smooth line).
#' What is guaranteed: per group and x bucket, the rows holding the first,
#' last, minimum-y and maximum-y values are kept, so every group's x and y
#' ranges and every bucket's extremes are exact.
#'
#' What is not: the rendered image. M4's pixel-exactness argument assumes
#' aliased 1-pixel lines. ggplot2 draws anti-aliased strokes about 1 px wide
#' (default `linewidth`), and the ink in one pixel column also comes from
#' strokes of points near the neighbouring columns' edges and from the
#' coverage accumulated by hundreds of overlapping segments; M4 drops those
#' points. The decimated line is therefore slightly thinner and lighter in
#' dense, noisy stretches, which is why `raster = NA` draws noisy lines as
#' an image. On a smooth line (a sine wave of 1e6 or 1e7 rows) 0.16 percent
#' of the pixels differed from `geom_line()`, by at most 2 levels.
#'
#' Measured on a 1e6-point random walk drawn to a 1600 x 1000 ragg PNG
#' with the default linewidth (file `visual_m4.csv` in the benchmark
#' results). "Within 1 px" is the share of pixel columns
#' (as a fraction) whose top and bottom ink rows match the full render
#' within 1 px; MAD is
#' the mean absolute grayscale difference (0-255) over ink pixels:
#' \tabular{rrrr}{
#'   multiplier \tab rows drawn \tab within 1 px \tab MAD (ink) \cr
#'   1 \tab 7782 \tab 0.42 \tab 41.9 \cr
#'   2 \tab 15395 \tab 0.53 \tab 29.7 \cr
#'   4 (default) \tab 30306 \tab 0.61 \tab 21.5 \cr
#' }
#' These were measured with `raster = FALSE`. Bucket alignment to pixel
#' columns does not change them; only many more buckets do (multiplier 64:
#' 0.94 within 1 px, 400k rows). Raise `multiplier` (or set `n_bins`) to trade speed
#' for fidelity, or keep the default `raster = NA`, which draws such a line
#' as an image.
#'
#' @inheritParams ggplot2::geom_line
#' @param inherit.aes If `FALSE`, the layer does not combine its mapping
#'   with the plot's default aesthetics (as in ggplot2 layers).
#' @param n_bins Number of x buckets (overrides `multiplier`).
#' @param multiplier Buckets per device pixel when `n_bins` is `NULL`.
#' @param raster `NA` (default) draws a noisy line as an image (see "Raster
#'   mode"), `TRUE` always when supported, `FALSE` never (the M4 rows are
#'   drawn). The default comes from the option `ggfast.raster` (`NA` when
#'   it is not set), so `options(ggfast.raster = FALSE)` gives the M4 rows
#'   for the session; [ggfast_enable()] has the same argument.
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
#' ggplot(walk, aes(x, y)) +
#'   geom_line_fast()
#'
#' # One reduced line per group
#' walks <- data.frame(
#'   x = rep(seq_len(n), 2),
#'   y = c(cumsum(rnorm(n)), cumsum(rnorm(n))),
#'   series = rep(c("a", "b"), each = n)
#' )
#' ggplot(walks, aes(x, y, colour = series)) +
#'   geom_line_fast()
#'
#' # The random walk is noisy within each pixel column, so it was drawn as
#' # an image; a smooth line is drawn from its M4 rows
#' p <- ggplot(walk, aes(x, y)) + geom_line_fast()
#' p
#' p@layers[[1]]$last_reduction$mode
#'
#' # The M4 rows only, with more buckets per pixel: closer to geom_line()
#' ggplot(walk, aes(x, y)) +
#'   geom_line_fast(raster = FALSE, multiplier = 16)
#' \dontshow{ggplot2::theme_set(.old_theme)}
#' @export
geom_line_fast <- function(mapping = NULL, data = NULL, position = "identity",
                           ..., n_bins = NULL, multiplier = 4,
                           raster = getOption("ggfast.raster", raster_default()), na.rm = FALSE,
                           show.legend = NA, inherit.aes = TRUE) {
  data <- source_arg(data)
  check_raster(raster)
  if (!compat_ok()) {
    compat_warn_once(paste("Falling back to geom_line(stat = \"m4\"):",
                           .ggfast_state$why %||% "contract check failed"))
    return(line_fallback_layer(mapping, data, position, n_bins, multiplier,
                               na.rm, show.legend, inherit.aes, ...))
  }
  store <- new.env(parent = emptyenv())
  base <- ggplot2::layer(
    geom = GeomLineFast, stat = ggplot2::StatIdentity, data = data,
    mapping = mapping, position = position, show.legend = show.legend,
    inherit.aes = inherit.aes, params = list(na.rm = na.rm, ggfast_store = store, ...))
  compat_extend_layer(base, "LayerLineFast",
    n_bins = n_bins, multiplier = multiplier, last_reduction = NULL,
    raster = raster, ggfast_store = store, ggfast_streams = TRUE,
    setup_layer = function(self, data, plot) {
      data <- compat_parent_setup_layer(base, self, data, plot)
      self$last_reduction <- NULL
      tryCatch(line_fast_reduce(self, data, plot),
        ggfast_compat_error = function(e) {
          compat_warn_once(paste("geom_line_fast() drew the line unreduced:",
                                 conditionMessage(e)))
          data
        })
    })
}

# ---------------------------------------------------------------------------
# geom_point_fast
# ---------------------------------------------------------------------------

colours_to_native <- function(cols) {
  rgb <- grDevices::col2rgb(cols, alpha = TRUE)
  v <- rgb[1, ] + rgb[2, ] * 256 + rgb[3, ] * 65536 + rgb[4, ] * 16777216
  v <- ifelse(v >= 2^31, v - 2^32, v)
  # black at alpha 128 is -2^31, the bit pattern of NA_integer_; a device
  # reads it as that colour, but as.integer() would warn on it
  low <- v == -2^31
  v[low] <- 0
  out <- as.integer(v)
  out[low] <- NA_integer_
  out
}

# Rough facet layout (rows, cols) so each panel's grid is near its pixel size.
facet_dims <- function(fq, fac, n) {
  if (!length(fac)) return(c(1L, 1L))
  if (fq$wrap) {
    g <- combine_ids(fac, n)$n
    return(as.integer(ggplot2::wrap_dims(g, fq$nrow, fq$ncol)))
  }
  nr <- if (length(fq$rows)) combine_ids(fac[intersect(names(fq$rows), names(fac))], n)$n else 1L
  nc <- if (length(fq$cols)) combine_ids(fac[intersect(names(fq$cols), names(fac))], n)$n else 1L
  as.integer(c(nr, nc))
}

# Legend key: a filled square in the fill colour (count mode) or the colour
# (discrete colour mode).
draw_key_fast <- function(data, params, size) {
  fill <- if (!is.null(data$fill) && !is.na(data$fill)) data$fill else data$colour
  if (is.null(fill) || is.na(fill)) fill <- "grey35"
  a <- data$alpha
  if (is.null(a) || is.na(a)) a <- 1
  grid::rectGrob(gp = grid::gpar(col = NA, fill = grDevices::adjustcolor(fill, alpha.f = a)))
}

with_label <- function(v, label) {
  attr(v, "label") <- label
  v
}

# --- exact panel geometry ("panel" mode) ------------------------------------
# Lays out a tiny proxy of the user's plot (same theme, scales, coord, facets,
# labels and a count legend; other layers sampled) on an off-screen device of
# the same size (see open_proxy_device()), and records each panel's size in device pixels and
# its expanded data range. O(1) in the number of points.

GeomFastProbe <- ggplot2::ggproto("GeomFastProbe", ggplot2::Geom,
  required_aes = c("x", "y"),
  default_aes = ggplot2::aes(fill = NA, colour = NA, alpha = NA),
  draw_key = function(data, params, size) draw_key_fast(data, params, size),
  handle_na = function(self, data, params) data,
  draw_panel = function(data, panel_params, coord, rec = NULL) {
    grid::gTree(rec = rec, panel = data$ggfast_panel[1],
                xr = panel_params$x.range, yr = panel_params$y.range,
                coord = coord, pp = panel_params, cl = "ggfast_probe")
  }
)

#' @export
makeContent.ggfast_probe <- function(x) {
  ll <- grid::deviceLoc(grid::unit(0, "npc"), grid::unit(0, "npc"), valueOnly = TRUE)
  ur <- grid::deviceLoc(grid::unit(1, "npc"), grid::unit(1, "npc"), valueOnly = TRUE)
  x$rec$geo[[as.character(x$panel)]] <- list(
    w_in = ur$x - ll$x, h_in = ur$y - ll$y, xr = x$xr, yr = x$yr,
    ll = c(ll$x, ll$y), ur = c(ur$x, ur$y), coord = x$coord, pp = x$pp)
  x
}

# Edges of a box given by its corners in device inches (ll, ur: x, y) in
# device pixels: left, right, top, bottom, from the top left of the device
# (default: the current device's size and resolution).
panel_device_box <- function(ll, ur, px = grDevices::dev.size("px"),
                             dpi = px / grDevices::dev.size("in")) {
  c(ll[1] * dpi[1], ur[1] * dpi[1], px[2] - ur[2] * dpi[2], px[2] - ll[2] * dpi[2])
}

# The grid whose cells are the device pixels a panel touches: `box` is the
# panel in device pixels (panel_device_box()), xr / yr its range in
# transformed data units. Partly covered edge pixels are included. Returns
# list(box, px0, py0, w, h, window) with window = the data range the w x h
# cells span (xmin, xmax, ymin, ymax), or NULL for an empty panel.
panel_pixel_grid <- function(box, xr, yr) {
  if (length(box) != 4L || !all(is.finite(c(box, xr, yr)))) return(NULL)
  L <- box[1]; R <- box[2]; Tp <- box[3]; B <- box[4]
  if (R <= L || B <= Tp || xr[2] <= xr[1] || yr[2] <= yr[1]) return(NULL)
  # edges within 1e-6 px of a pixel boundary are on it (rounding noise)
  px0 <- floor(L + 1e-6); py0 <- floor(Tp + 1e-6)
  w <- as.integer(ceiling(R - 1e-6) - px0); h <- as.integer(ceiling(B - 1e-6) - py0)
  if (w < 1L || h < 1L) return(NULL)
  fx <- function(u) xr[1] + (u - L) / (R - L) * (xr[2] - xr[1])
  fy <- function(v) yr[1] + (B - v) / (B - Tp) * (yr[2] - yr[1])
  list(box = box, px0 = px0, py0 = py0, w = w, h = h,
       window = c(fx(px0), fx(px0 + w), fy(py0 + h), fy(py0)))
}

# Same cells: same pixels and the same data window to 1e-6 of a pixel.
same_pixel_grid <- function(a, b) {
  if (is.null(a) || is.null(b)) return(FALSE)
  if (a$px0 != b$px0 || a$py0 != b$py0 || a$w != b$w || a$h != b$h) return(FALSE)
  tol <- 1e-6 * c(rep((a$window[2] - a$window[1]) / a$w, 2),
                  rep((a$window[4] - a$window[3]) / a$h, 2))
  all(abs(a$window - b$window) <= tol)
}

# The space geom_point_fast() bins counts in for this plot's coord:
# "data" (a linear coord), "flip" (coord_flip(): data y across, data x up)
# or "npc" (a non-linear coord: positions after the coord's transform()).
point_count_space <- function(plot) {
  if (!compat_coord_is_linear(plot)) return("npc")
  if (compat_coord_is_flipped(plot)) "flip" else "data"
}

# Panel npc positions of transformed data through the coord's transform()
# (the documented Coord method every geom's draw_panel() calls), with the
# panel parameters of that panel. Infinite positions end on the panel edge
# as ggplot2 squishes them.
point_npc <- function(coord, pp, x, y) {
  out <- coord$transform(data.frame(x = x, y = y), pp)
  list(x = as.double(out$x), y = as.double(out$y))
}

# Signature of a coord's transform for a panel: the npc positions of the
# corners and centre of the panel's data range (ref: xmin, xmax, ymin,
# ymax). Equal signatures: the same transform for these purposes.
point_npc_sig <- function(coord, pp, ref) {
  if (is.null(coord) || is.null(pp)) stop("no coord measured")
  xs <- c(ref[1], ref[2], ref[1], ref[2], mean(ref[1:2]))
  ys <- c(ref[3], ref[4], ref[4], ref[3], mean(ref[3:4]))
  ok <- is.finite(xs) & is.finite(ys)
  p <- suppressWarnings(point_npc(coord, pp, xs[ok], ys[ok]))
  c(p$x, p$y)
}

# Rows a layer would evaluate, without touching its data: NA if unknown
# (function-valued data).
layer_nrow <- function(l, plot) {
  d <- l$data
  if (is.function(d)) return(NA_real_)
  if (is.data.frame(d)) return(nrow(d))
  if (is.data.frame(plot@data)) nrow(plot@data) else 0
}

# ggproto() keeps a lazy reference to its parent: build the child in its own
# scope so re-binding the caller's variable cannot make it its own parent.
layer_with_data <- function(layer, data) {
  force(layer)
  ggplot2::ggproto(NULL, layer, data = data)
}

# Opens the off-screen device the proxy is laid out on. Text metrics decide
# legend and axis widths, hence panel size, so the proxy measures text with
# a device of the same kind as the real one, of the same size and
# resolution, writing to no file: a ragg device (name "agg_*") gets an
# in-memory ragg device; cairo devices (png, jpeg, tiff, bmp, svg,
# cairo_pdf, cairo_ps, X11 cairo) a cairo device of the same kind writing
# to nullfile(); Quartz devices an off-screen Quartz PDF device (the same
# text metrics as Quartz bitmaps) writing to nullfile(); everything else, or when that device cannot be opened,
# pdf(NULL), whose Helvetica metrics can differ from the real device's font.
# Font families given to the real device when it was opened cannot be read
# back, so the proxy uses the device default.
open_proxy_device <- function(dev_name, size_px, res, size_in) {
  # TRUE only if expr opened a device without an error or a warning: a
  # cairo device that cannot load its library (capabilities("cairo") can be
  # TRUE where it cannot) only warns and opens nothing.
  try_open <- function(expr) {
    before <- grDevices::dev.list()
    ok <- tryCatch({
      expr
      TRUE
    }, error = function(e) FALSE, warning = function(w) FALSE)
    opened <- length(grDevices::dev.list()) > length(before)
    if (opened && !ok) grDevices::dev.off()
    ok && opened
  }
  if (!is.character(dev_name)) dev_name <- ""
  if (startsWith(dev_name, "agg_") && requireNamespace("ragg", quietly = TRUE) &&
      try_open(ragg::agg_capture(width = size_px[1], height = size_px[2], units = "px",
                                 res = res))) {
    return(invisible("agg_capture"))
  }
  # cairo and Quartz vector devices truncate their size to whole points:
  # nudge up so a size of exactly n points stays n points
  size_pt <- size_in * (1 + 1e-9)
  windows <- .Platform$OS.type == "windows"
  if (!windows && isTRUE(capabilities("cairo"))) {
    if (dev_name %in% c("png", "jpeg", "tiff", "bmp", "X11cairo") &&
        try_open(grDevices::png(nullfile(), width = size_px[1], height = size_px[2],
                                res = round(res), type = "cairo"))) {
      return(invisible("png"))
    }
    if (dev_name == "svg" &&
        try_open(grDevices::svg(nullfile(), width = size_pt[1], height = size_pt[2]))) {
      return(invisible("svg"))
    }
    if (dev_name %in% c("cairo_pdf", "cairo_ps") &&
        try_open(grDevices::cairo_pdf(nullfile(), width = size_pt[1], height = size_pt[2]))) {
      return(invisible("cairo_pdf"))
    }
  }
  if (dev_name %in% c("quartz", "quartz_off_screen") && isTRUE(capabilities("aqua")) &&
      try_open(grDevices::quartz(type = "pdf", file = nullfile(), width = size_pt[1],
                                 height = size_pt[2]))) {
    return(invisible("quartz_off_screen"))
  }
  grDevices::pdf(NULL, width = size_in[1], height = size_in[2])
  invisible("pdf")
}

# A grob tree reduced to the probes it contains (a null grob if none).
keep_probes <- function(g) {
  if (inherits(g, "ggfast_probe")) return(g)
  if (!inherits(g, "gTree") || !length(g$children)) return(grid::nullGrob())
  kids <- lapply(g$children, keep_probes)
  kids <- kids[!vapply(kids, inherits, TRUE, "null")]
  if (!length(kids)) return(grid::nullGrob())
  grid::setChildren(g, do.call(grid::gList, kids))
}

proxy_other_max_rows <- 1e5
proxy_sample_rows <- 1e4

# panel_rows: when the layer's data is the plot data, one row of it per
# facet panel; a big plot data frame is then replaced by those rows in the
# proxy (it only decides the facet panels there: layers inheriting it get
# their sample below), so the facet variables are not evaluated on every row
# at each layout.
measure_panels <- function(plot, tiny, show.legend, colour_mode = FALSE, self = NULL,
                           panel_rows = NULL) {
  if (grDevices::dev.cur() <= 1L) return(NULL)
  if (isTRUE(.ggfast_state$measuring)) return(NULL)  # nested fast layer
  size_in <- grDevices::dev.size("in")
  px <- grDevices::dev.size("px")
  dpi <- px / size_in
  rec <- new.env(); rec$geo <- list()
  # other layers can change panel size (legends, axis label widths). Small
  # ones are included as they are; big ones with an evenly spaced row sample
  # (legend levels and axis ranges are then approximate); layers with
  # function-valued data are skipped.
  others <- list()
  for (l in plot@layers) {
    if (identical(l, self)) next
    # a ggfast_source(): its first rows (R/sources.R)
    if (is_ggfast_source(l$data)) {
      l <- layer_with_data(l, source_proxy_rows(l$data))
    } else if (inherits(l$data, "waiver") && is_ggfast_source(plot@data)) {
      l <- layer_with_data(l, source_proxy_rows(plot@data))
    }
    nr <- layer_nrow(l, plot)
    src <- NULL
    if (is.na(nr)) {
      # function-valued data: resolve it against the plot data as
      # ggplot_build() would; if that fails, skip the layer (never fail the
      # plot)
      src <- tryCatch(compat_layer_data(l, plot@data), error = function(e) NULL)
      if (!is.data.frame(src)) next
      l <- layer_with_data(l, src)
      nr <- nrow(src)
    }
    if (nr > proxy_other_max_rows) {
      if (is.null(src)) src <- if (is.data.frame(l$data)) l$data else plot@data
      # sample plus the rows holding each numeric column's extremes, so the
      # layer's scale ranges (axis labels) come out right for monotone
      # mappings (one C-level min/max scan per numeric column)
      ext <- unlist(lapply(src, function(v) {
        if (is.numeric(v) && length(v)) c(which.min(v), which.max(v)) else integer()
      }), use.names = FALSE)
      idx <- unique(c(seq_len(min(nr, proxy_sample_rows / 2)),
                      round(seq(1, nr, length.out = proxy_sample_rows / 2)), ext))
      l <- layer_with_data(l, src[idx, , drop = FALSE])
    }
    others[[length(others) + 1L]] <- l
  }
  probe <- ggplot2::layer(
    geom = GeomFastProbe, stat = ggplot2::StatIdentity, data = tiny,
    mapping = if (colour_mode) {
      ggplot2::aes(x = .ggfast_x, y = .ggfast_y, colour = .ggfast_colour,
                   alpha = .ggfast_total, ggfast_panel = .ggfast_panel)
    } else {
      ggplot2::aes(x = .ggfast_x, y = .ggfast_y, fill = .ggfast_count,
                   ggfast_panel = .ggfast_panel)
    },
    position = "identity", inherit.aes = FALSE, show.legend = show.legend,
    check.aes = FALSE, params = list(rec = rec))
  proxy <- plot
  proxy@layers <- c(others, list(probe))
  if (is_ggfast_source(plot@data)) proxy@data <- source_proxy_rows(plot@data)
  if (!is.null(panel_rows) && is.data.frame(plot@data) &&
      nrow(plot@data) > proxy_other_max_rows) {
    proxy@data <- plot@data[panel_rows, , drop = FALSE]
  }
  prev <- grDevices::dev.cur()
  .ggfast_state$measuring <- TRUE
  open_proxy_device(names(prev), grDevices::dev.size("px"), dpi[1], size_in)
  on.exit({
    .ggfast_state$measuring <- FALSE
    grDevices::dev.off(); grDevices::dev.set(prev)
  }, add = TRUE)
  grid::grid.newpage()
  # only the probes are drawn: a gtable keeps its widths and heights as
  # units of its own, so the other grobs are not needed to place the panels
  gt <- ggplot2::ggplotGrob(proxy)
  gt$grobs <- lapply(gt$grobs, keep_probes)
  grid::grid.draw(gt)
  lapply(rec$geo, function(g) {
    g$w_px <- g$w_in * dpi[1]; g$h_px <- g$h_in * dpi[2]
    g$box <- panel_device_box(g$ll, g$ur, px, dpi)
    g
  })
}

# Smallest and largest positive count of a count vector (none: NULL).
range2d_positive <- function(cg) {
  if (!length(cg)) return(NULL)
  m <- max(cg)
  if (m <= 0L) return(NULL)
  c(min(cg[cg > 0L]), m)
}

# Tiny layer data: per panel one row per distinct count (fill scale trains on
# counts) plus the rows holding the x / y extremes (position scales train on
# the data range). Carries the original columns of a representative row so
# facet expressions evaluate; label attributes keep the user's titles.
tiny_frame <- function(data, r, win, pc, G, x_raw, y_raw, m, extra = NULL) {
  rows <- vector("list", G)
  for (g in seq_len(G)) {
    if (r[5, g] == 0 || any(!is.finite(win[, g])) || is.null(pc[[g]])) next
    cg <- pc[[g]]
    u <- sort(unique(cg[cg > 0L]))
    # no point in the visible window (a zoom or scale limits): the extreme
    # rows still train the position scales, with a missing count
    if (!length(u)) u <- NA_integer_
    # counts the legend has to cover besides those present (one panel)
    u <- sort(unique(c(u, extra))); extra <- NULL
    k <- max(2L, length(u))
    sm <- data[rep.int(as.integer(r[5, g]), k), , drop = FALSE]
    ix <- c(r[5, g], r[6, g], rep.int(r[5, g], k - 2L))
    iy <- c(r[7, g], r[8, g], rep.int(r[7, g], k - 2L))
    sm$.ggfast_x <- x_raw[ix]
    sm$.ggfast_y <- y_raw[iy]
    sm$.ggfast_count <- c(u, rep.int(u[1], k - length(u)))
    sm$.ggfast_panel <- g
    rows[[g]] <- sm
  }
  rows <- Filter(Negate(is.null), rows)
  out <- if (length(rows)) vctrs::vec_rbind(!!!rows) else data[0, , drop = FALSE]
  if (nrow(out)) {
    # documented ggplot2 4.0 feature: a column's "label" attribute is the
    # default axis / legend title, so the user's x / y names survive
    out$.ggfast_x <- with_label(out$.ggfast_x, rlang::as_label(m$x))
    out$.ggfast_y <- with_label(out$.ggfast_y, rlang::as_label(m$y))
    out$.ggfast_count <- with_label(out$.ggfast_count, "count")
  }
  out
}

# Colour mode: per panel one row per colour level present (the colour scale
# trains on the original values), plus the x / y extreme rows.
tiny_frame_colour <- function(data, r, win, lc, G, L, level_values,
                              x_raw, y_raw, m, totals = NULL, extra = NULL) {
  rows <- vector("list", G)
  for (g in seq_len(G)) {
    if (r[5, g] == 0 || any(!is.finite(win[, g])) || is.null(lc[[g]])) next
    present <- which(vapply(lc[[g]], function(cv) any(cv > 0L), logical(1)))
    # no point in the visible window: the extreme rows, with every level
    # (the colour scale trains on all rows, as with geom_point())
    if (!length(present)) present <- seq_len(L)
    u <- if (is.null(totals)) integer() else sort(unique(totals[[g]][totals[[g]] > 0L]))
    if (length(u)) {
      u <- sort(unique(c(u, extra))); extra <- NULL
    }
    k <- max(2L, length(present), length(u))
    lv <- c(present, rep.int(present[1], k - length(present)))
    sm <- data[rep.int(as.integer(r[5, g]), k), , drop = FALSE]
    ix <- c(r[5, g], r[6, g], rep.int(r[5, g], k - 2L))
    iy <- c(r[7, g], r[8, g], rep.int(r[7, g], k - 2L))
    sm$.ggfast_x <- x_raw[ix]
    sm$.ggfast_y <- y_raw[iy]
    sm$.ggfast_colour <- level_values[lv]
    sm$.ggfast_level <- lv
    sm$.ggfast_total <- if (length(u)) c(u, rep.int(u[1], k - length(u))) else NA_integer_
    sm$.ggfast_panel <- g
    rows[[g]] <- sm
  }
  rows <- Filter(Negate(is.null), rows)
  out <- if (length(rows)) vctrs::vec_rbind(!!!rows) else data[0, , drop = FALSE]
  if (nrow(out)) {
    out$.ggfast_x <- with_label(out$.ggfast_x, rlang::as_label(m$x))
    out$.ggfast_y <- with_label(out$.ggfast_y, rlang::as_label(m$y))
    out$.ggfast_colour <- with_label(out$.ggfast_colour, rlang::as_label(m$colour))
    if (!is.null(out$.ggfast_total)) out$.ggfast_total <- with_label(out$.ggfast_total, "count")
  }
  out
}

# Level coding for colour mode without n-length R temporaries where possible.
# Returns list(code, cmin, lut, na_level, L, level_values).
# (Only discrete inputs reach this: ggplot2 treats integer colour as
# continuous, so it is ignored with a warning before getting here.)
# * factor: its integer codes are used directly; NA becomes an extra level
# * logical: distinct codes found in Rust (one integer copy of the input);
#   NA becomes an extra level
# * character: first-appearance ids from Rust (chr_colour_levels()), the
#   same ids and level_values as the vctrs path below
# * anything else: vctrs::vec_group_id (one integer vector of length n plus
#   hashing) - the slower path
colour_levels <- function(cv, n) {
  if (is.factor(cv)) {
    nl <- nlevels(cv); has_na <- anyNA(cv)
    lv <- levels(cv)
    return(list(code = cv, cmin = 1L, lut = seq_len(nl), na_level = if (has_na) nl + 1L else 0L,
                L = nl + has_na,
                level_values = factor(c(lv, if (has_na) NA), levels = lv)))
  }
  if (is.logical(cv)) {
    code <- as.integer(cv)
    tab <- code_levels_raw(code)
    if (!is.null(tab)) {
      cmin <- as.integer(tab[1]); has_na <- tab[3] == 1L
      present <- as.integer(tab[-(1:3)])
      lut <- integer(if (length(present)) tab[2] - cmin + 1L else 0L)
      lut[present - cmin + 1L] <- seq_along(present)
      vals <- as.logical(c(present, if (has_na) NA_integer_))
      return(list(code = code, cmin = cmin, lut = lut,
                  na_level = if (has_na) length(present) + 1L else 0L,
                  L = length(present) + has_na, level_values = vals))
    }
  }
  if (is.character(cv)) {
    lev <- chr_colour_levels(cv)
    if (!is.null(lev)) return(lev)
  }
  lid <- combine_ids(list(cv), n)
  list(code = lid$id, cmin = 1L, lut = seq_len(lid$n), na_level = 0L,
       L = as.integer(lid$n), level_values = vctrs::vec_unique(cv))
}

# Character colour ids in Rust, hashing CHARSXP addresses in one pass.
# Gives the same result as vctrs::vec_group_id() / vec_unique() (first
# appearance order, NA_character_ as its own group; ggplot2's discrete scale
# sorts the level values later, exactly as before). vctrs compares strings
# after translating to UTF-8, so equal text in different encodings (latin1,
# native non-ASCII, bytes) is one group there but two CHARSXPs here. So
# return NULL (caller uses vctrs) when a unique value is neither ASCII nor
# marked UTF-8, and also when Rust stopped early past max_levels groups (the
# unscanned rest could hold such a value; > 64 levels drops colour anyway).
chr_colour_levels <- function(cv, max_levels = 64L) {
  res <- chr_group_ids_raw(cv, as.integer(max_levels))
  if (is.null(res$code)) return(NULL)
  vals <- cv[res$first]
  if (!all_utf8_or_ascii(vals)) return(NULL)
  list(code = res$code, cmin = 1L, lut = seq_len(res$n), na_level = 0L,
       L = as.integer(res$n), level_values = vals)
}

# TRUE when every non-NA string is ASCII or marked UTF-8, i.e. byte equality
# of CHARSXPs coincides with vctrs' string equality.
all_utf8_or_ascii <- function(x) {
  x <- x[!is.na(x)]
  enc <- Encoding(x)
  all(enc == "UTF-8" | (enc == "unknown" & !grepl("[^\001-\177]", x, useBytes = TRUE)))
}

# Reduce one build's data; returns the tiny layer data and fills `store`.
# Sets self$ggfast_mode to the mode used ("count", "colour", "value", "ink"
# or "stock"); "stock" returns the data unchanged for geom_point() to draw,
# with a message unless quiet.
point_fast_reduce <- function(self, data, plot, store, quiet = FALSE) {
  # a ggfast_source(): the rows holding each panel's extremes, with the
  # per-row work done batch by batch (strm), or all rows read (R/sources.R)
  strm <- NULL
  if (is_ggfast_source(data)) {
    data <- point_source_prepare(self, data, plot)
    strm <- attr(data, "ggfast_stream", exact = TRUE)
    attr(data, "ggfast_stream") <- NULL
  }
  lay <- attr(data, "layout")
  m <- self$computed_mapping
  n <- if (is.data.frame(data)) nrow(data) else 0L
  self$ggfast_mode <- "count"
  mode <- if (n > 0L) point_mode(self, m, data, n) else list(mode = "count")
  stock <- function(why) {
    self$ggfast_mode <- "stock"
    if (!quiet) {
      cli::cli_inform(c(
        "{.fn geom_point_fast} drew this layer with {.fn geom_point}.",
        "i" = "{why}", "i" = "See {.code ?geom_point_fast} for what it draws itself."))
    }
    data
  }
  if (mode$mode == "stock") return(stock(mode$why))
  ignored <- setdiff(names(m), c("x", "y", "group", "colour", point_ink_aes, "fill",
                                 names(self$aes_params)))
  if (length(ignored)) {
    cli::cli_warn(c(
      "{.fn geom_point_fast} ignores mapped aesthetic{?s} {.field {ignored}}.",
      "i" = "Supported: x, y, {.field group} and {.field colour}."))
  }
  if (mode$mode == "ink" && identical(mode$ckind, "continuous") && !quiet &&
      isTRUE(self$colour_fun_set) && !identical(self$colour_fun, "last")) {
    cli::cli_inform(c(
      "{.fn geom_point_fast} does not use {.arg colour_fun} = {.val {self$colour_fun}} here.",
      "i" = paste("With size, alpha, shape or stroke set or mapped it draws every point",
                  "in data order, as {.fn geom_point} does.")))
  }
  if (mode$mode %in% c("value", "ink")) {
    out <- point_draw_reduce(self, data, plot, store, mode)
    if (is.list(out) && !is.data.frame(out)) return(stock(out$stock))
    self$ggfast_mode <- mode$mode
    return(out)
  }
  # discrete colour -> per-level counts blended into one raster
  colour_mode <- mode$mode == "colour"
  if (colour_mode) {
    cv <- mode$cv
    self$ggfast_mode <- "colour"
  }
  if (n == 0L) {
    self$computed_mapping <- ggplot2::aes(x = !!m$x, y = !!m$y)
    return(data)
  }
  if (colour_mode) {
    lev <- if (is.null(strm)) colour_levels(cv, n) else strm$lev
    L <- as.integer(lev$L)
    if (L > 64L) {
      cli::cli_warn("{.fn geom_point_fast}: more than 64 colour levels; colour ignored.")
      colour_mode <- FALSE
      self$ggfast_mode <- "count"
    } else {
      level_values <- lev$level_values
    }
  }
  x_raw <- eval_mapped(m$x, data)
  y_raw <- eval_mapped(m$y, data)
  trx <- scale_trans(plot, "x"); try_ <- scale_trans(plot, "y")
  xt <- position_values(x_raw, trx, "geom_point_fast()")
  yt <- position_values(y_raw, try_, "geom_point_fast()")
  fq <- compat_facet_quos(plot)
  fac <- if (is.null(strm)) facet_columns(plot, data, fq) else strm$fac
  pid <- if (is.null(strm)) combine_ids(fac, n) else list(id = NULL, n = strm$G)
  G <- as.integer(pid$n)
  r <- if (is.null(strm)) matrix(range2d_grouped_raw(xt, yt, pid$id, G), nrow = 8L) else strm$r
  wx <- position_window(plot, "x", trx)
  wy <- position_window(plot, "y", try_)
  win <- r[1:4, , drop = FALSE]
  if (!is.nan(wx[1])) win[1, ] <- wx[1]
  if (!is.nan(wx[2])) win[2, ] <- wx[2]
  if (!is.nan(wy[1])) win[3, ] <- wy[1]
  if (!is.nan(wy[2])) win[4, ] <- wy[2]
  # The space the counts are binned in, with x / y of the image's columns /
  # rows: "data" (transformed data), "flip" (coord_flip(): data y across,
  # data x up) or "npc" (a non-linear coord: the panel's npc positions from
  # the coord's transform(), known once the panel is measured; until then
  # the counts are binned in data space).
  space <- point_count_space(plot)
  bx <- xt; by <- yt
  if (space == "flip") {
    bx <- yt; by <- xt
    win <- win[c(3, 4, 1, 2), , drop = FALSE]
  }
  bin_space <- if (space == "npc") "data" else space
  if (space == "npc") {
    # the cells must be device pixels, binned after the coord's transform:
    # only the measured panel grid gives them, and drawing needs C12 to bin
    # again when the measurement was not possible
    if (!identical(self$bins %||% "panel", "panel")) {
      return(stock("On a non-linear coord it counts points per device pixel only (bins = \"panel\")."))
    }
    if (!compat_draw_ok()) {
      return(stock(paste("ggplot2 does not behave as expected:",
                         .ggfast_state$draw_why %||% "draw check failed")))
    }
  }
  # binning groups: panel, or (panel, colour level) blocks, level-major;
  # every panel has its own grid size (ws[g] x hs[g])
  nrep <- if (colour_mode) L else 1L
  # returns list(per panel count vector [totals], per panel list of level vectors)
  bin <- function(win, ws, hs) {
    wsb <- rep(as.integer(ws), nrep); hsb <- rep(as.integer(hs), nrep)
    flat <- if (!is.null(strm)) {
      strm$flat(as.double(win), as.integer(ws), as.integer(hs), colour_mode)
    } else if (colour_mode) {
      # (panel, level) block ids computed per row in Rust from the raw codes
      bin2d_levels_var_raw(bx, by, pid$id, G, lev$code, lev$cmin, lev$lut,
                           lev$na_level, L, as.double(win), as.integer(ws),
                           as.integer(hs), isTRUE(self$parallel))
    } else {
      bin2d_grouped_var_raw(bx, by, pid$id, G, as.double(win),
                            as.integer(ws), as.integer(hs), isTRUE(self$parallel))
    }
    off <- c(0, cumsum(as.double(wsb) * hsb))
    blk <- function(b) flat[off[b] + seq_len(wsb[b] * hsb[b])]
    if (!colour_mode) return(list(pc = lapply(seq_len(G), blk), lc = NULL))
    lc <- lapply(seq_len(G), function(g) lapply(seq_len(L), function(l) blk((l - 1L) * G + g)))
    pc <- lapply(lc, function(v) as.integer(Reduce(`+`, v)))
    list(pc = pc, lc = lc)
  }
  if (colour_mode && is.null(compat_get_scale(plot, "alpha"))) {
    # count legend in colour mode: total count -> alpha; default log10 scale
    # with the same 0.3-1 range the layer used before it had a legend
    compat_add_scale(plot, ggplot2::scale_alpha_continuous(
      name = "count", transform = "log10", range = c(0.3, 1)))
  }
  tiny <- function(cnt, extra = NULL) {
    if (colour_mode) tiny_frame_colour(data, r, win, cnt$lc, G, L, level_values, x_raw, y_raw, m,
                                       totals = cnt$pc, extra = extra)
    else tiny_frame(data, r, win, cnt$pc, G, x_raw, y_raw, m, extra = extra)
  }
  bins <- self$bins
  if (is.null(bins)) bins <- "panel"
  panel_mode <- identical(bins, "panel")
  if (panel_mode || identical(bins, "estimate")) {
    # data span is ~90% of the device in each direction with default
    # theme and expansion; divide by the facet layout
    nf <- if (is.null(strm)) n else strm$n_fac
    bins <- pmax(1L, as.integer(round(default_px() * 0.9 / rev(facet_dims(fq, fac, nf)))))
  }
  ws <- rep(as.integer(bins[1]), G); hs <- rep(as.integer(bins[2]), G)
  # panel mode: the grid is the device pixels each panel touches
  # (panel_pixel_grid()), measured on the proxy here and again when the
  # panel is drawn (makeContent.ggfast_fast_raster()), which re-bins if the
  # two differ
  exact <- panel_mode
  grids <- vector("list", G)
  extra <- NULL
  # npc positions (space "npc"): per measured panel, the signature of the
  # coord's transform they were computed with (point_npc_sig())
  npc_sigs <- list()
  npc_failed <- NULL
  set_npc <- function(geo) {
    changed <- FALSE
    for (key in names(geo)) {
      gi <- as.integer(key)
      ge <- geo[[key]]
      sig <- tryCatch(point_npc_sig(ge$coord, ge$pp, r[1:4, gi]), error = function(e) {
        npc_failed <<- conditionMessage(e)
        NULL
      })
      if (is.null(sig)) return(FALSE)
      if (identical(sig, npc_sigs[[key]])) next
      if (bin_space != "npc") {
        bx <<- rep(NaN, n); by <<- rep(NaN, n)
        bin_space <<- "npc"
      }
      idx <- if (length(pid$id)) which(pid$id == gi) else seq_len(n)
      pos <- tryCatch(point_npc(ge$coord, ge$pp, xt[idx], yt[idx]), error = function(e) {
        npc_failed <<- conditionMessage(e)
        NULL
      })
      if (is.null(pos)) return(FALSE)
      bx[idx] <<- pos$x; by[idx] <<- pos$y
      npc_sigs[[key]] <<- sig
      changed <- TRUE
    }
    changed
  }
  # first grids: those of this layer's last build on a device of the same
  # kind and size if there was one (then one proxy layout usually confirms
  # them), else the estimate (not for npc positions, which need the
  # measured coord first)
  dev_key <- if (exact && space != "npc" && grDevices::dev.cur() > 1L) {
    list(names(grDevices::dev.cur()), grDevices::dev.size("px"), grDevices::dev.size("in"))
  }
  cache <- store$grid_cache
  if (!is.null(dev_key) && identical(cache$key, dev_key) && length(cache$grids) == G) {
    grids <- cache$grids
    for (gi in seq_len(G)) if (!is.null(grids[[gi]])) {
      win[, gi] <- grids[[gi]]$window; ws[gi] <- grids[[gi]]$w; hs[gi] <- grids[[gi]]$h
    }
  }
  cnt <- bin(win, ws, hs)
  if (panel_mode) {
    apply_geo <- function(geo) {
      changed <- space == "npc" && set_npc(geo)
      for (key in names(geo)) {
        gi <- as.integer(key)
        gr <- if (exact) {
          if (space == "npc") panel_pixel_grid(geo[[key]]$box, c(0, 1), c(0, 1))
          else panel_pixel_grid(geo[[key]]$box, geo[[key]]$xr, geo[[key]]$yr)
        }
        if (!is.null(gr) && space == "npc") gr$sig <- npc_sigs[[key]]
        if (!is.null(gr)) {
          changed <- changed || !same_pixel_grid(gr, grids[[gi]])
          grids[[gi]] <<- gr
          win[, gi] <<- gr$window; ws[gi] <<- gr$w; hs[gi] <<- gr$h
        } else {
          # bin over the panel's full expanded range at its pixel size
          win[, gi] <<- if (space == "npc") c(0, 1, 0, 1) else c(geo[[key]]$xr, geo[[key]]$yr)
          ws[gi] <<- max(1L, as.integer(round(geo[[key]]$w_px)))
          hs[gi] <<- max(1L, as.integer(round(geo[[key]]$h_px)))
          changed <- TRUE
        }
      }
      changed
    }
    count_range <- function(cnt) {
      v <- unlist(lapply(cnt$pc, function(cg) range2d_positive(cg)))
      if (length(v)) range(v) else c(NA, NA)
    }
    tf <- tiny(cnt)
    # one plot data row per facet panel, when the layer's data is the plot data
    # (the row of each panel's smallest x; a panel without finite x: its
    # first row)
    panel_rows <- if (inherits(self$data, "waiver") && is.data.frame(plot@data) &&
                      nrow(plot@data) == n) {
      pr <- as.integer(r[5, ])
      miss <- which(pr == 0L)
      if (length(miss)) pr[miss] <- if (length(pid$id)) match(miss, pid$id) else 1L
      pr[!is.na(pr)]
    }
    measure <- function(tf) {
      measure_panels(plot, tf, self$show.legend, colour_mode, self, panel_rows)
    }
    geo <- if (nrow(tf)) measure(tf) else NULL
    extra <- NULL
    if (length(geo)) {
      used <- count_range(cnt)
      if (apply_geo(geo)) cnt <- bin(win, ws, hs)
      if (!is.null(npc_failed)) {
        return(stock(paste("The coord's transform() failed:", npc_failed)))
      }
      if (exact) {
        # The proxy's count legend was trained on the counts of the previous
        # grid. The legend depends on their range, the panel size on the
        # legend's labels. Measure again while the range changes (at most
        # twice more), keeping each step: legend range -> grids -> counts.
        steps <- list(list(range = used, grids = grids, cnt = cnt))
        sc <- compat_get_scale(plot, if (colour_mode) "alpha" else "fill") %||%
          ggplot2::scale_fill_continuous()
        for (i in 1:2) {
          rc <- count_range(cnt)
          if (identical(rc, used)) break
          # same breaks and labels: the same legend, so the same panels
          txt <- compat_scale_guide_text(sc, rc)
          if (!is.null(txt) && identical(txt, compat_scale_guide_text(sc, used))) {
            steps[[length(steps) + 1L]] <- list(range = rc, grids = grids, cnt = cnt)
            break
          }
          used <- rc
          geo <- measure(tiny(cnt))
          if (!length(geo)) break
          if (apply_geo(geo)) cnt <- bin(win, ws, hs)
          if (!is.null(npc_failed)) {
            return(stock(paste("The coord's transform() failed:", npc_failed)))
          }
          steps[[length(steps) + 1L]] <- list(range = used, grids = grids, cnt = cnt)
        }
        # Use the last step whose counts lie within the range its legend
        # was trained on, with the legend trained on that whole range: then
        # the legend is the one measured and the panel has those grids. (The
        # size can alternate between two values, e.g. legend labels 2.5 to
        # 10.0 for counts 1 to 10 and 2 to 8 for counts 1 to 9.) If there is
        # none, the last grids are kept and the draw re-bins.
        for (st_i in rev(steps)) {
          rc <- count_range(st_i$cnt)
          if (all(is.finite(c(rc, st_i$range))) && rc[1] >= st_i$range[1] &&
              rc[2] <= st_i$range[2]) {
            grids <- st_i$grids; cnt <- st_i$cnt
            for (gi in seq_len(G)) if (!is.null(grids[[gi]])) {
              win[, gi] <- grids[[gi]]$window; ws[gi] <- grids[[gi]]$w; hs[gi] <- grids[[gi]]$h
            }
            if (!identical(rc, st_i$range)) extra <- as.integer(st_i$range)
            break
          }
        }
      }
    }
  }
  out <- tiny(cnt, extra)
  panels <- lapply(seq_len(G), function(g) {
    if (r[5, g] == 0 || any(!is.finite(win[, g]))) return(NULL)
    list(counts = if (colour_mode) unlist(cnt$lc[[g]]) else cnt$pc[[g]],
         window = win[, g], w = ws[g], h = hs[g], levels = if (colour_mode) L,
         grid = grids[[g]], space = bin_space, ref = r[1:4, g])
  })
  tot_max <- max(1L, vapply(cnt$pc, function(v) if (length(v)) max(v) else 0L, 0L))
  store$last_draw <- NULL
  # build token: lets several built-but-not-drawn plots share one layer
  store$counter <- (store$counter %||% 0L) + 1L
  token <- store$counter
  rec <- list(panels = panels, max_total = tot_max, blend = self$blend %||% "linear",
              space = space)
  if (exact && compat_draw_ok()) {
    # what re-binning at draw time needs: the positions, panel ids and
    # colour codes of the rows, the counts the legend was trained on and
    # the build's scale list (C12)
    tots <- c(unlist(lapply(cnt$pc, range2d_positive)), extra)
    # (npc positions are computed again from the transformed data)
    rec$rebin <- list(x = if (space == "npc") xt else bx, y = if (space == "npc") yt else by,
                      pid = pid$id, G = G, stream = strm$flat,
                      lev = if (colour_mode) lev[c("code", "cmin", "lut", "na_level", "L")],
                      count_range = if (length(tots)) range(tots) else c(1, 1),
                      scales = compat_scales_list(plot), parallel = isTRUE(self$parallel))
  }
  if (!is.null(dev_key)) store$grid_cache <- list(key = dev_key, grids = grids)
  store$builds[[as.character(token)]] <- rec
  if (length(store$builds) > 8L) store$builds <- utils::tail(store$builds, 8L)
  # keep the per-row vectors of the two newest builds only
  heavy <- names(store$builds)[vapply(store$builds, function(b) !is.null(b$rebin), TRUE)]
  for (k in utils::head(heavy, -2L)) store$builds[[k]]$rebin <- NULL
  if (nrow(out)) out$.ggfast_token <- token
  self$computed_mapping <- if (colour_mode) {
    ggplot2::aes(x = .ggfast_x, y = .ggfast_y, colour = .ggfast_colour,
                 alpha = .ggfast_total, ggfast_total = .ggfast_total,
                 ggfast_level = .ggfast_level, ggfast_panel = .ggfast_panel,
                 ggfast_token = .ggfast_token)
  } else {
    ggplot2::aes(x = .ggfast_x, y = .ggfast_y, fill = .ggfast_count,
                 ggfast_count = .ggfast_count, ggfast_panel = .ggfast_panel,
                 ggfast_token = .ggfast_token)
  }
  attr(out, "layout") <- lay
  out
}

#' @rdname geom_point_fast
#' @format NULL
#' @usage NULL
#' @export
GeomPointFast <- ggplot2::ggproto("GeomPointFast", ggplot2::Geom,
  required_aes = c("x", "y"),
  default_aes = ggplot2::aes(fill = NA, colour = NA, alpha = NA),
  # accepted as set constants (drawn in ink mode, see point_draw.R)
  optional_aes = c("size", "shape", "stroke"),
  draw_key = function(data, params, size) draw_key_fast(data, params, size),
  handle_na = function(self, data, params) data,
  draw_panel = function(data, panel_params, coord, ggfast_store = NULL) {
    st <- ggfast_store$builds[[as.character(data$ggfast_token[1])]]
    if (is.null(st)) return(grid::nullGrob())
    if (!is.null(st$mode)) {
      return(point_draw_panel(st, data, panel_params, coord, ggfast_store))
    }
    pan <- st$panels[[data$ggfast_panel[1]]]
    if (is.null(pan)) return(grid::nullGrob())
    if (!is.null(pan$levels)) {
      # colour mode: level -> colour table from the mapped rows
      L <- pan$levels
      rgbm <- matrix(0, 3L, L)
      keep <- !duplicated(data$ggfast_level)
      rgbm[, data$ggfast_level[keep]] <- grDevices::col2rgb(data$colour[keep])
      # total count -> alpha table from the trained alpha scale
      ak <- integer(); av <- numeric()
      if (!is.null(data$ggfast_total) && !is.null(data$alpha)) {
        kt <- !duplicated(data$ggfast_total)
        ak <- as.integer(data$ggfast_total[kt]); av <- as.double(data$alpha[kt])
        av[is.na(av)] <- 0  # censored by the scale: hidden, like dropped points
        o <- order(ak); ak <- ak[o]; av <- av[o]
      }
      paint <- list(L = L, rgbm = rgbm, ak = ak, av = av, has_alpha = !is.null(data$alpha))
    } else {
      keep <- !duplicated(data$ggfast_count)
      keys <- data$ggfast_count[keep]; cols <- data$fill[keep]
      o <- order(keys)
      paint <- list(keys = as.integer(keys[o]), cols = colours_to_native(cols[o]))
    }
    px <- fast_raster_paint(st, paint, pan$counts, pan$w, pan$h)
    nr <- structure(px, dim = c(pan$h, pan$w), class = "nativeRaster", channels = 4L)
    win <- pan$window
    corners <- switch(pan$space %||% "data",
      npc = list(x = win[1:2], y = win[3:4]),
      # coord_flip(): the window's x is data y
      flip = coord$transform(data.frame(x = win[3:4], y = win[1:2]), panel_params),
      coord$transform(data.frame(x = win[1:2], y = win[3:4]), panel_params))
    rg <- grid::rasterGrob(nr, x = corners$x[1], y = corners$y[1],
                           width = corners$x[2] - corners$x[1],
                           height = corners$y[2] - corners$y[1],
                           just = c("left", "bottom"), interpolate = FALSE,
                           name = "ggfast_point_fast")
    # draw-time probe: records how many device pixels the raster covers, so
    # the bins-vs-pixels mismatch can be measured (see last_draw_geometry());
    # in panel mode on a linear coord it also re-bins to the drawn pixels
    exact <- !is.null(st$rebin) || !is.null(pan$grid)
    grid::gTree(children = grid::gList(rg), store = ggfast_store,
                panel = data$ggfast_panel[1],
                npc = c(corners$x, corners$y), cells = c(pan$w, pan$h),
                exact = if (exact) list(st = st, pan = pan, paint = paint,
                                        xr = panel_params$x.range, yr = panel_params$y.range,
                                        coord = coord, pp = panel_params),
                cl = "ggfast_fast_raster", name = "ggfast_point_fast")
  }
)

# Packed nativeRaster ints for a count grid (count mode) or per-level count
# grids (colour mode), with the colour tables taken from the layer's mapped
# rows (`paint`). Counts missing from the tables (re-binned at draw time)
# are mapped through the build's fill or alpha scale after being limited to
# the range the legend was trained on.
fast_raster_paint <- function(st, paint, counts, w, h, rebinned = FALSE) {
  if (!is.null(paint$L)) {
    ak <- paint$ak; av <- paint$av
    if (rebinned && paint$has_alpha) {
      tot <- Reduce(`+`, lapply(seq_len(paint$L), function(l) counts[(l - 1) * w * h + seq_len(w * h)]))
      u <- sort(unique(tot[tot > 0L]))
      nu <- u[!u %in% ak]
      if (length(nu)) {
        a <- count_scale_map(st, "alpha", nu)
        a[is.na(a)] <- 0
        ak <- c(ak, nu); av <- c(av, as.double(a))
        o <- order(ak); ak <- ak[o]; av <- av[o]
      }
    }
    return(blend_native_raw(counts, paint$L, w, h, as.double(paint$rgbm),
                            identical(st$blend, "linear"), ak, av,
                            as.double(st$max_total), 0.3))
  }
  keys <- paint$keys; cols <- paint$cols
  if (rebinned) {
    u <- sort(unique(counts[counts > 0L]))
    nu <- u[!u %in% keys]
    if (length(nu)) {
      keys <- c(keys, nu); cols <- c(cols, colours_native(count_scale_map(st, "fill", nu)))
      o <- order(keys); keys <- keys[o]; cols <- cols[o]
    }
  }
  counts_to_native_raw(counts, w, h, keys, cols)
}

# Counts through the build's trained scale for `aes`, limited to the count
# range that scale was trained on (C12).
count_scale_map <- function(st, aes, u) {
  rb <- st$rebin
  sc <- compat_list_scale(rb$scales, aes)
  u <- pmin(pmax(as.double(u), rb$count_range[1]), rb$count_range[2])
  tr <- compat_scale_transformation(sc)
  v <- if (is.null(tr)) u else tr$transform(u)
  lim <- compat_scale_get_limits(sc)
  if (is.numeric(lim) && length(lim) == 2L) v <- as.double(compat_scale_oob(sc, v, range = lim))
  compat_scale_map(sc, v)
}

#' Scatter layer for big data, drawn as one image per panel
#'
#' A drop-in for `geom_point()` on large data that draws each panel as one
#' image with a cell per device pixel: the points themselves as ragg draws
#' them when you set or map their size, alpha, shape, stroke or fill, and
#' otherwise a different, stated picture (counts or a summary per pixel).
#' What a cell shows depends on the call:
#'
#' * Nothing set and no colour mapped: the number of points in each pixel,
#'   through the `fill` scale, with a "count" legend.
#' * A discrete `colour`: per-colour counts blended in each pixel, with a
#'   colour legend and a "count" legend.
#' * A continuous `colour`: per pixel, a summary of the colour variable over
#'   the points in that pixel (see `colour_fun`), through the plot's colour
#'   scale, with the same colourbar as [ggplot2::geom_point()].
#' * `size`, `alpha`, `shape` or `stroke` set as constants, or `size`,
#'   `alpha`, `shape`, `stroke` or `fill` mapped (with any colour:
#'   constant, discrete or numeric): the points themselves, each in its own
#'   shape, colour, fill, size and alpha, drawn as ragg draws them, with the
#'   same legends as `geom_point()`.
#'
#' Whatever cannot be drawn this way is drawn by `geom_point()` itself, with
#' a message (see "When geom_point() draws it instead").
#'
#' The layer evaluates x, y, colour and facet variables on the raw data in
#' Rust and hands ggplot2 a tiny layer (the rows holding the x and y
#' extremes, plus the values the legends need), so ggplot2's per-row work is
#' skipped.
#'
#' Details and limits (count images):
#' * Use `scale_fill_*()` to colour counts (e.g.
#'   `scale_fill_continuous(transform = "log10")`); the legend title is "count".
#' * A discrete `colour` mapping gives per-colour counts blended into one
#'   raster: each cell is the count-weighted mean of the level colours from
#'   the user's discrete colour scale (see `blend`), with a normal discrete
#'   colour legend. The cell's total count is mapped to `alpha` through a
#'   normal continuous alpha scale, which gives a "count" legend. Unless the
#'   user adds an alpha scale (with `transform` and `range` arguments to
#'   `scale_alpha_continuous()`), the layer adds one named "count" with a
#'   log10 transform and range 0.3 to 1. At most 64 levels (more: the colour
#'   is ignored with a warning). A constant `colour` alone does not change
#'   the count image.
#' * Bins: see `bins`. When measuring panels, other layers of the plot are
#'   included as they are if their data has at most 1e5 rows; otherwise
#'   with an evenly spaced 1e4-row sample plus the rows holding each numeric
#'   column's minimum and maximum (axis ranges are then right for monotone
#'   mappings; legend levels missing from the sample are not seen). Layers
#'   with function-valued `data` have the function applied to the plot data
#'   first (as ggplot2 does, so it runs once more per render); if it errors,
#'   that layer is left out of the measurement. If a skipped or sampled
#'   layer changes the panel size, the panel is binned again when drawn.
#' * Panel mode keeps the positions of the layer's two most recent builds
#'   for binning again at draw time; an older build that needs it is drawn
#'   at its measured grid, scaled to the panel.
#' * Sometimes no panel size is consistent with its own legend: counts at
#'   one size give legend labels that make the panel the other size, and
#'   back. The layer then uses the size whose counts lie within the range
#'   of the legend it was measured with and trains the legend on that whole
#'   range, so the legend can reach one or two counts above the largest
#'   count drawn.
#' * Windows: `coord_cartesian()` limits, else scale limits, else the panel's
#'   own data range (correct for fixed and free facet scales). Transformed
#'   position scales are binned in transformed space.
#' * Facet variables are evaluated from the original rows (one representative
#'   row per panel is carried), so expressions in facets work.
#'
#' * If ggplot2's internals differ from what ggfast relies on (checked once
#'   per session), the layer falls back to [geom_point_raster()], which bins
#'   at draw time more slowly and without the count legend, with one warning
#'   per session.
#'
#' @section Continuous colour:
#' With `aes(colour = z)` and `z` numeric, each device pixel shows a summary
#' of `z` over the points whose position falls in that pixel, mapped through
#' the plot's colour scale when the panel is drawn. The scale is the one
#' `geom_point()` would use (the default, or the one you add), trained on the
#' range of `z`, so the colourbar, breaks, labels, limits, `oob`,
#' transformations (e.g. `scale_colour_continuous(transform = "log10")`),
#' binned scales and `na.value` are the same as with `geom_point()`.
#'
#' `colour_fun` chooses the summary:
#' * `"mean"` (default): the mean of `z` in the pixel.
#' * `"min"`, `"max"`: the smallest or largest value.
#' * `"last"`: the value of the last row (in data order) in the pixel, which
#'   is what overplotting shows: `geom_point()` draws rows in order and the
#'   last one ends on top.
#'
#' The mean is a different picture from `geom_point()`'s. With many points
#' per pixel, `geom_point()` shows whichever point was drawn last, which
#' depends on the row order of the data and hides every other value in
#' that pixel; the mean shows all of them and does not change when the rows
#' are shuffled. That is usually the more honest picture of a dense
#' scatter. Use `"last"` to reproduce `geom_point()`'s choice.
#'
#' Summaries are taken in the colour scale's transformed space, where
#' ggplot2 itself works (stats see transformed values too): with a log10
#' colour scale the mean is the mean of `log10(z)`, i.e. the colour of the
#' geometric mean. Values outside the scale limits go through the scale's
#' `oob` first, as in `geom_point()`: censored ones become missing.
#'
#' Missing values: rows whose transformed `z` is `NA`, `NaN` or infinite do
#' not enter the mean, min or max. A pixel whose points are all missing gets
#' the scale's `na.value` (as `geom_point()` draws them); a pixel with some
#' missing and some finite values shows the summary of the finite ones. For
#' `"last"`, the last row decides, missing or not, except that when
#' `na.value` is `NA` (missing points not drawn) the last finite row does.
#'
#' Pixels: one per device pixel, measured when the panel is drawn (`bins`
#' does not apply). Each point counts in exactly one pixel, the one holding
#' its position; the image is opaque wherever a pixel has points. A
#' `geom_point()` point covers several pixels (about 5 px across at the
#' default size and 72 dpi), so the fast image looks thinner: it is the
#' image of `geom_point(shape = ".")` at 72 dpi, which it reproduces pixel
#' for pixel with `colour_fun = "last"`.
#'
#' @section Size, alpha and shape:
#' With `size`, `alpha`, `shape` or `stroke` set as constants, or `size`,
#' `alpha`, `shape`, `stroke` or `fill` mapped, every point
#' is drawn as ragg draws it, into one image per panel with a cell per
#' device pixel: shape 19 (the default) is ragg's polygon for a circle of
#' radius `0.375 * fontsize` (with `fontsize = size * .pt + stroke * .stroke
#' / 2` as in `geom_point()`, converted at the device resolution) with as
#' many vertices as ragg uses, filled and then stroked with width
#' `stroke * .stroke / 2` (each pass composited, as ragg does); shape 16 is
#' the same circle without the stroke; shape 20 uses radius
#' `0.25 * fontsize`; shape `"."` is ragg's pixel-snapped square of
#' 0.01 inches (at least one pixel). Anti-aliased coverage is computed
#' exactly per pixel, with the point centre placed in 1/32 pixel steps
#' (1/16 above 24 px radius).
#'
#' Mapped size and alpha, numeric colour: each row's value is mapped
#' through the plot's trained scale for that aesthetic (its `map()`, so
#' limits, `oob`, transformations, binned scales and `na.value` act as in
#' `geom_point()`; a discrete mapping uses the scale's value for each
#' level), and the point is drawn with its own size, alpha and colour.
#' Rows whose size or colour maps to `NA` are not drawn (`geom_point()`
#' removes them with a warning); an `NA` alpha keeps the colour's alpha.
#' With at most 16 distinct sizes in a panel, each size gets its own
#' coverage table as above; with more, every point is rasterised at its
#' exact centre and radius (exact area coverage, no centre steps). A
#' numeric colour is then drawn point by point in data order, like
#' `geom_point()`; `colour_fun` is not used (a value other than `"last"`
#' gives a message). Measured against `geom_point()` (largest channel
#' difference inside the panel): isolated points of sizes 0.5 to 8 at 72,
#' 150 and 300 dpi differ by at most 3 when rasterised one by one and 13
#' with tables; 1e6 random points with a mapped size, a mapped alpha, or a
#' numeric colour with alpha or size set by at most 10 (mean 0.1 to 0.9).
#'
#' Colour and alpha: as in `geom_point()`, `alpha` replaces the colour's
#' alpha. Points are composited in data order with source-over, per pixel,
#' in floating point. For one colour this is exactly the closed form
#' `1 - prod(1 - alpha * coverage)` (`1 - (1 - alpha)^n` for `n` points
#' covering a pixel). With a discrete colour the order of the rows is kept
#' too, so several colours in one pixel mix as they do with `geom_point()`.
#' The difference from ragg is rounding: ragg rounds every pixel to 8 bits
#' after each point, so in dense pixels its result stops short of the exact
#' value, while this layer rounds once. Measured ink on one pixel (0-255):
#' 50 points with `alpha = 0.1` give 251 in ragg, 254 here (exact 253.8);
#' 200 points with `alpha = 0.01` give 213 in ragg, 231 here (exact 231.1).
#'
#' Measured against `geom_point()` rendered by ragg at 72, 150 and 300 dpi
#' (largest difference of any colour channel, 0-255, over the panel's
#' pixels): isolated points of sizes 0.5 to 8, shapes 16, 19 and 20, with
#' and without alpha differ by at most 14 (at most 10 below 24 px radius),
#' and their total ink by at most 0.11 percent; 1e6 normally distributed points
#' with `alpha = 0.1` by at most 5 (mean 0.5), with three colours and
#' `alpha = 0.2` by at most 7 (mean 0.5). Shape `"."` matches exactly.
#' Pixels on the panel's edge can differ more: ragg clips each point there
#' separately, the image is clipped once.
#'
#' Other shapes (0 to 15, 17, 18, 21 to 25, by number or name), and every
#' point when `shape`, `stroke` or `fill` is mapped, are drawn as R's
#' graphics engine draws a symbol on ragg: the shape is split into the
#' rectangles, circles (ragg's polygons), polygons and lines R uses for it,
#' and each is filled and then stroked (round joins and caps, width
#' `stroke * .stroke / 2`), each pass composited on its own. Shapes 21 to
#' 25 are filled with `fill`, the others with `colour`. The coverage of
#' every pass is computed as ragg computes it, with a port of the Anti-Grain
#' Geometry stroker and rasteriser ragg uses (the same algorithm and integer
#' arithmetic, including the clipping to the panel and ragg's snapping of
#' an unstroked square to whole pixels); only the compositing differs
#' (ragg rounds to 8 bits after every pass, the image once). Measured
#' against `geom_point()` on ragg at 72, 150 and 300 dpi, inside the panel:
#' isolated points of every shape, with and without alpha, fill and
#' stroke, at two panel offsets, differ by at most 2 levels; mapped shape,
#' fill and stroke on 3000 points by at most 3, with identical legends; 1e6
#' points of shape 21 with `alpha = 0.2` by at most 5 (mean 0.4). Points
#' cut by the panel's edge differ more there: ragg lets them show up to
#' about two pixels outside the panel, the image stops at the panel's
#' partly covered edge pixels. Measured with points of size 3 centred on
#' the edges at 72 and 150 dpi: up to 59 levels in the partly covered edge
#' row or column and up to 131 in the two pixels outside it; nothing
#' differs further out. A shape scale
#' maps levels to its values as usual (6 at most for the default palette);
#' a missing shape, size or colour removes the point, as in `geom_point()`
#' (also when it has a fill), a missing stroke draws no border. A mapped
#' stroke has no scale and is used as it is, as in `geom_point()`.
#'
#' On a non-linear coord (`coord_transform()`, `coord_polar()`,
#' `coord_radial()`) the rows' positions go through the coord's
#' `transform()` when the panel is drawn, and the points (or the summary
#' per pixel of a numeric colour) are drawn at those device positions, as
#' `geom_point()` draws them.
#'
#' Positions outside the position scales' limits go through the scale's
#' `oob` (censored rows are dropped, as `geom_point()` drops them), infinite
#' positions are drawn on the panel edge, missing positions are dropped
#' (without ggplot2's "Removed rows" warning).
#'
#' @section When geom_point() draws it instead:
#' These cases are drawn by `geom_point()` itself (the full data, the same
#' picture and speed), with a message saying why:
#' * a set shape that R draws as text (a character other than `"."` and the
#'   shape names), or a negative or missing size or stroke;
#' * a mapped `size`, `alpha` or `fill` that is neither numeric nor
#'   discrete (e.g. dates), a mapped `stroke` that is not numeric (a
#'   numeric `shape` stops in ggplot2, as without ggfast);
#' * a colour mapping that is neither numeric nor discrete (e.g. dates);
#' * more than 64 colour levels with size or alpha set, more than 64 levels
#'   of a mapped shape or fill;
#' * counts on a non-linear coord with `bins` other than `"panel"`;
#' * a panel whose shape from the theme or a shape scale is drawn as text
#'   (decided when the panel is drawn).
#'
#' The layer keeps the rows of its two most recent builds for drawing; an
#' older built plot is drawn without the layer (with a message).
#'
#' @inheritParams ggplot2::geom_point
#' @param inherit.aes If `FALSE`, the layer does not combine its mapping
#'   with the plot's default aesthetics (as in ggplot2 layers).
#' @param bins Grid size per panel. `"panel"` (default): the cells are the
#'   device pixels each panel touches (partly covered edge pixels included),
#'   so the image is drawn without scaling. The layer finds them at build
#'   time by laying out a tiny proxy of the plot off-screen on a device of
#'   the same kind and size (ragg: in-memory ragg; png, svg, cairo_pdf on
#'   cairo: the same cairo device writing to no file; Quartz: an off-screen
#'   Quartz device; otherwise `pdf(NULL)`), with the same theme, scales,
#'   coord, facets and legend (other layers included, big ones
#'   row-sampled). The count legend's labels depend on the counts, so it
#'   measures again when they change (at most three proxy layouts, ~50 ms
#'   each plus ~35 ms per extra facet panel). When the panel is drawn, its
#'   pixels are read again; if they differ from the measured ones (the plot
#'   drawn at another size, or text laid out differently than on the proxy)
#'   the panel's rows are binned again for the drawn pixels. The legend
#'   stays the one trained at build time: cells with more points than its
#'   maximum get the maximum's colour. With `coord_flip()` the cells are
#'   the panel's device pixels as well, with the data's y across. On a
#'   non-linear coord (`coord_transform()`, `coord_polar()`,
#'   `coord_radial()`) each point's position goes through the coord's
#'   `transform()` (with the panel's parameters from the measurement,
#'   checked again when the panel is drawn) and counts in the device pixel
#'   it lands in, so a cell is a device pixel there too; there only
#'   `"panel"` is available (otherwise `geom_point()` draws the layer, with
#'   a message). `"estimate"` uses about 90 percent of the device size divided
#'   by the facet layout (no fixed cost; measured 1-10 percent more bins
#'   than pixels with legends or facets, so some bin columns are dropped
#'   when the raster is resampled). Or an explicit `c(w, h)` (columns and
#'   rows of the image: with `coord_flip()`, w bins the data's y). Without an
#'   open device `"panel"` bins like `"estimate"` at build time and bins
#'   again for the device pixels when drawn.
#' @param blend Colour mode only: how level colours are averaged per cell.
#'   `"linear"` (default) decodes sRGB to linear light, takes the
#'   count-weighted mean and re-encodes; `"srgb"` averages the sRGB values
#'   directly (darker, muddier mixtures).
#' @param colour_fun With a continuous `colour` mapping (and no size,
#'   alpha, shape or stroke set or mapped): the summary of the colour
#'   variable per pixel, `"mean"` (default), `"min"`, `"max"` or `"last"`
#'   (the last row in data order, what overplotting shows). See the section
#'   "Continuous colour". With points drawn one by one it is not used.
#' @param parallel Use the rayon kernels (binning and drawing).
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
#' # Each pixel is coloured by the number of points in it
#' ggplot(pts, aes(x, y)) +
#'   geom_point_fast()
#'
#' # Counts are a normal fill scale
#' ggplot(pts, aes(x, y)) +
#'   geom_point_fast() +
#'   scale_fill_continuous(transform = "log10")
#'
#' # A discrete colour blends the groups' colours in each pixel
#' ggplot(pts, aes(x, y, colour = cluster)) +
#'   geom_point_fast()
#'
#' # Facets get one count image per panel
#' ggplot(pts, aes(x, y)) +
#'   geom_point_fast() +
#'   facet_wrap(~cluster)
#'
#' # A fixed, coarse grid instead of one bin per pixel
#' ggplot(pts, aes(x, y)) +
#'   geom_point_fast(bins = c(40, 30))
#'
#' # A continuous colour: the mean of z over the points in each pixel
#' pts$z <- pts$x * pts$y
#' ggplot(pts, aes(x, y, colour = z)) +
#'   geom_point_fast()
#'
#' # The last row in each pixel, as overplotting shows it, on a log scale
#' pts$w <- exp(pts$y)
#' ggplot(pts, aes(x, y, colour = w)) +
#'   geom_point_fast(colour_fun = "last") +
#'   scale_colour_continuous(transform = "log10")
#'
#' # Size and alpha set: the points themselves, drawn as ragg draws them
#' ggplot(pts, aes(x, y)) +
#'   geom_point_fast(size = 0.8, alpha = 0.05)
#'
#' # With a discrete colour, mixed in data order like geom_point()
#' ggplot(pts, aes(x, y, colour = cluster)) +
#'   geom_point_fast(size = 2, alpha = 0.1)
#'
#' # Mapped size with a numeric colour: each point in its own size and colour
#' ggplot(pts[1:2e4, ], aes(x, y, size = abs(z), colour = z)) +
#'   geom_point_fast(alpha = 0.3)
#' \dontshow{ggplot2::theme_set(.old_theme)}
#' @export
geom_point_fast <- function(mapping = NULL, data = NULL, ..., bins = "panel",
                            blend = c("linear", "srgb"),
                            colour_fun = c("mean", "min", "max", "last"),
                            parallel = TRUE, show.legend = NA,
                            inherit.aes = TRUE) {
  data <- source_arg(data)
  if (!compat_ok()) {
    compat_warn_once(paste("Falling back to geom_point_raster():",
                           .ggfast_state$why %||% "contract check failed"))
    return(geom_point_raster(mapping = mapping, data = data, parallel = parallel,
                             show.legend = show.legend, inherit.aes = inherit.aes, ...))
  }
  blend <- match.arg(blend)
  colour_fun_set <- !missing(colour_fun)
  colour_fun <- match.arg(colour_fun)
  store <- new.env(parent = emptyenv())
  base <- ggplot2::layer(
    geom = GeomPointFast, stat = ggplot2::StatIdentity, data = data,
    mapping = mapping, position = "identity", show.legend = show.legend,
    inherit.aes = inherit.aes, params = list(ggfast_store = store, ...))
  compat_extend_layer(base, "LayerPointFast",
    bins = bins, parallel = parallel, blend = blend, colour_fun = colour_fun,
    colour_fun_set = colour_fun_set, ggfast_mode = NULL,
    ggfast_streams = TRUE,
    setup_layer = function(self, data, plot) {
      data <- compat_parent_setup_layer(base, self, data, plot)
      # the geom follows the mode of each build (GeomPointRaster after a
      # contract failure stays)
      if (!identical(self$geom, GeomPointRaster)) self$geom <- GeomPointFast
      tryCatch({
        out <- point_fast_reduce(self, data, plot, store)
        # ink, value and stock modes use GeomPoint's defaults and legend
        # keys; GeomPointAutoStock draws stock rows as geom_point() does
        if (self$ggfast_mode %in% c("value", "ink", "stock")) self$geom <- GeomPointAutoStock
        out
      },
        ggfast_compat_error = function(e) {
          compat_warn_once(paste("geom_point_fast() fell back to binning at draw time:",
                                 conditionMessage(e)))
          # idempotent: same swap every time, original mapping, unreduced data
          self$geom <- GeomPointRaster
          self$computed_geom_params <- NULL
          self$geom_params <- list(parallel = parallel, palette = NULL, na.rm = FALSE)
          data
        })
    })
}

#' @importFrom grid makeContent
#' @export
makeContent.ggfast_fast_raster <- function(x) {
  if (grDevices::dev.cur() <= 1L) return(x)
  if (!is.null(x$exact)) return(fast_raster_exact(x))
  ll <- grid::deviceLoc(grid::unit(x$npc[1], "npc"), grid::unit(x$npc[3], "npc"), valueOnly = TRUE)
  ur <- grid::deviceLoc(grid::unit(x$npc[2], "npc"), grid::unit(x$npc[4], "npc"), valueOnly = TRUE)
  dpi <- grDevices::dev.size("px") / grDevices::dev.size("in")
  if (is.null(x$store$last_draw)) x$store$last_draw <- list()
  x$store$last_draw[[as.character(x$panel)]] <- data.frame(
    panel = x$panel,
    raster_px_w = (ur$x - ll$x) * dpi[1], raster_px_h = (ur$y - ll$y) * dpi[2],
    cells_w = x$cells[1], cells_h = x$cells[2], rebinned = FALSE)
  x
}

# Panel mode on a linear coord: the image's cells are the device pixels the
# panel touches. If they are the ones measured at build time, the build's
# counts are drawn; otherwise (another device size, a legend of another
# width, other font metrics) the panel's rows are binned again for these
# pixels. If the rows are no longer kept, the build's image is stretched.
fast_raster_exact <- function(x) {
  e <- x$exact
  pan <- e$pan; st <- e$st
  ll <- grid::deviceLoc(grid::unit(0, "npc"), grid::unit(0, "npc"), valueOnly = TRUE)
  ur <- grid::deviceLoc(grid::unit(1, "npc"), grid::unit(1, "npc"), valueOnly = TRUE)
  # npc positions (a non-linear coord): the cells span the panel's npc
  npc <- identical(st$space, "npc")
  box <- panel_device_box(c(ll$x, ll$y), c(ur$x, ur$y))
  gr <- if (npc) panel_pixel_grid(box, c(0, 1), c(0, 1)) else panel_pixel_grid(box, e$xr, e$yr)
  if (is.null(gr)) return(grid::setChildren(x, grid::gList()))
  rebinned <- !same_pixel_grid(gr, pan$grid)
  if (!rebinned && npc) {
    # the same pixels; the same coord transform as when it was measured?
    sig <- tryCatch(point_npc_sig(e$coord, e$pp, pan$ref), error = function(e) NULL)
    rebinned <- is.null(sig) || is.null(pan$grid$sig) || length(sig) != length(pan$grid$sig) ||
      !isTRUE(all(abs(sig - pan$grid$sig) <= 1e-9))
  }
  sc_aes <- if (is.null(e$paint$L)) "fill" else if (isTRUE(e$paint$has_alpha)) "alpha"
  if (rebinned && (is.null(st$rebin) ||
                   (!is.null(sc_aes) && is.null(compat_list_scale(st$rebin$scales, sc_aes))))) {
    x$exact <- NULL
    return(makeContent.ggfast_fast_raster(x))
  }
  counts <- if (rebinned) {
    rebin_panel(st$rebin, x$panel, gr, if (npc) list(coord = e$coord, pp = e$pp))
  } else {
    pan$counts
  }
  px <- fast_raster_paint(st, e$paint, counts, gr$w, gr$h, rebinned)
  nr <- structure(px, dim = c(gr$h, gr$w), class = "nativeRaster", channels = 4L)
  dev_px <- grDevices::dev.size("px")
  dpi <- dev_px / grDevices::dev.size("in")
  rg <- grid::rasterGrob(nr,
    x = grid::unit(gr$px0 / dpi[1] - ll$x, "inches"),
    y = grid::unit((dev_px[2] - gr$py0 - gr$h) / dpi[2] - ll$y, "inches"),
    width = grid::unit(gr$w / dpi[1], "inches"), height = grid::unit(gr$h / dpi[2], "inches"),
    just = c("left", "bottom"), interpolate = FALSE, name = "ggfast_point_fast")
  store <- x$store
  if (is.environment(store)) {
    key <- as.character(x$panel)
    if (is.null(store$last_draw)) store$last_draw <- list()
    store$last_draw[[key]] <- data.frame(
      panel = x$panel, raster_px_w = gr$w, raster_px_h = gr$h,
      cells_w = gr$w, cells_h = gr$h, rebinned = rebinned)
    store$last_raster[[key]] <- nr
    # device pixels the image covers (1-based rows and columns, top left first)
    store$last_raster_box[[key]] <- c(rows = gr$py0 + c(1, gr$h), cols = gr$px0 + c(1, gr$w))
  }
  grid::setChildren(x, grid::gList(rg))
}

# Counts of one panel's rows on the grid `gr` (bin2d layout; colour mode:
# the level blocks one after another). npc: list(coord, pp) when the grid
# is in npc space; the rows' positions go through the coord's transform.
rebin_panel <- function(rb, g, gr, npc = NULL) {
  if (!is.null(npc)) {
    idx <- if (length(rb$pid)) which(rb$pid == g) else seq_along(rb$x)
    pos <- point_npc(npc$coord, npc$pp, rb$x[idx], rb$y[idx])
    w1 <- as.double(gr$window)
    if (is.null(rb$lev)) {
      return(bin2d_grouped_var_raw(pos$x, pos$y, integer(), 1L, w1, gr$w, gr$h, rb$parallel))
    }
    lev <- rb$lev
    return(bin2d_levels_var_raw(pos$x, pos$y, integer(), 1L, lev$code[idx], lev$cmin,
                                lev$lut, lev$na_level, as.integer(lev$L), w1, gr$w, gr$h,
                                rb$parallel))
  }
  G <- rb$G
  win <- matrix(NaN, 4L, G); win[, g] <- gr$window
  ws <- rep(1L, G); hs <- rep(1L, G); ws[g] <- gr$w; hs[g] <- gr$h
  cells <- gr$w * gr$h
  if (!is.null(rb$stream)) {
    # a ggfast_source(): binned batch by batch (R/sources.R)
    flat <- rb$stream(as.double(win), ws, hs, !is.null(rb$lev))
    if (is.null(rb$lev)) return(flat[(g - 1L) + seq_len(cells)])
  } else if (is.null(rb$lev)) {
    flat <- bin2d_grouped_var_raw(rb$x, rb$y, rb$pid, G, as.double(win), ws, hs, rb$parallel)
    return(flat[(g - 1L) + seq_len(cells)])
  }
  lev <- rb$lev
  L <- as.integer(lev$L)
  if (is.null(rb$stream)) {
    flat <- bin2d_levels_var_raw(rb$x, rb$y, rb$pid, G, lev$code, lev$cmin, lev$lut,
                                 lev$na_level, L, as.double(win), ws, hs, rb$parallel)
  }
  # blocks are level-major: (panel 1..G) for level 1, then level 2, ...
  unlist(lapply(seq_len(L), function(l) {
    off <- (l - 1L) * (G - 1L + cells) + (g - 1L)
    flat[off + seq_len(cells)]
  }))
}

#' Pixel geometry of the last images a geom_point_fast() layer drew
#'
#' For diagnostics: per panel, the device pixels the image covered and the
#' number of cells it holds. A ratio of 1 means one cell per pixel.
#' @param layer A layer returned by [geom_point_fast()] (e.g. `p@layers[[1]]`).
#' @return A data frame with one row per drawn panel (columns panel,
#'   raster_px_w, raster_px_h, cells_w, cells_h, rebinned, ratio_w,
#'   ratio_h), or NULL. `rebinned` is `TRUE` when a count image was binned
#'   again at draw time because the panel's pixels differed from those
#'   measured when the plot was built.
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
#' pts <- data.frame(x = rnorm(1e4), y = rnorm(1e4))
#' p <- ggplot(pts, aes(x, y)) +
#'   geom_point_fast()
#' print(p)
#'
#' # A ratio of 1 means one bin per device pixel
#' last_draw_geometry(p@layers[[1]])
#' \dontshow{ggplot2::theme_set(.old_theme)}
#' @export
last_draw_geometry <- function(layer) {
  st <- layer$geom_params$ggfast_store
  ld <- if (is.environment(st)) st$last_draw else NULL
  if (!length(ld)) return(NULL)
  ld <- lapply(ld, function(d) {
    if (is.null(d$rebinned)) d$rebinned <- NA
    d
  })
  out <- do.call(rbind, ld)
  out$ratio_w <- out$raster_px_w / out$cells_w
  out$ratio_h <- out$raster_px_h / out$cells_h
  rownames(out) <- NULL
  out[order(out$panel), ]
}
