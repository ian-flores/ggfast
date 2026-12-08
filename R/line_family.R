# Line-family layers that reduce before ggplot2 sees the data:
# geom_step_fast(), geom_area_fast(), geom_ribbon_fast(), geom_path_fast().
# Same mechanism as geom_line_fast() (see fast_layers.R): the stock ggplot2
# layer is subclassed and its setup_layer() shrinks the raw layer data.

inform_nonlinear <- function(fname) {
  topic <- if (identical(fname, "geom_line_fast")) "nonlinear_coord" else paste0("nonlinear_", fname)
  inform_once(topic, paste0(
    "{.fn ", fname, "} draws the layer unreduced under a non-linear coord ",
    "(e.g. {.fn coord_transform}, {.fn coord_polar}): its buckets would not ",
    "be uniform on screen."))
}

# Grouping columns as ggplot2's add_group() sees them: the group aesthetic
# alone if it is mapped, else every discrete mapped aesthetic except label.
# `skip`: aesthetics already known to be continuous (not evaluated again).
exact_group_cols <- function(m, data, skip = character()) {
  if (!is.null(m$group)) return(list(group = eval_mapped(m$group, data)))
  out <- list()
  for (aa in setdiff(names(m), c(skip, "label", "group"))) {
    val <- eval_mapped(m[[aa]], data)
    if (is_discrete_vec(val)) out[[aa]] <- val
  }
  out
}

# Group and panel ids: gid = group + (panel - 1) * Ga (integer() when there
# is one group and one panel).
family_ids <- function(plot, data, n, gcols) {
  fq <- compat_facet_quos(plot)
  gcols <- Filter(function(v) length(v) == n, gcols)
  aid <- combine_ids(gcols, n)
  pid <- combine_ids(facet_columns(plot, data, fq), n)
  Ga <- as.integer(aid$n); Gp <- as.integer(pid$n)
  gid <- if (!length(aid$id) && !length(pid$id)) integer() else {
    (if (length(aid$id)) aid$id else 1L) + ((if (length(pid$id)) pid$id else 1L) - 1L) * Ga
  }
  list(fq = fq, gcols = gcols, aid = aid, pid = pid, Ga = Ga, Gp = Gp,
       gid = gid, G = Ga * Gp)
}

# Run-axis windows per group (per = "group") or per panel (per = "panel")
# when the facet scale along that axis is free; numeric() otherwise.
free_windows <- function(ids, a, ax, win, per = c("group", "panel")) {
  per <- match.arg(per)
  free <- if (ax == "x") ids$fq$free_x else ids$fq$free_y
  if (!isTRUE(free) || ids$Gp <= 1L) return(numeric())
  rp <- matrix(range2d_grouped_raw(a, a, ids$pid$id, ids$Gp), nrow = 8L)
  panel_of <- if (per == "group") (seq_len(ids$G) - 1L) %/% ids$Ga + 1L else seq_len(ids$Gp)
  gw <- as.double(rbind(rp[1, panel_of], rp[2, panel_of]))
  if (!is.nan(win[1])) gw[c(TRUE, FALSE)] <- win[1]
  if (!is.nan(win[2])) gw[c(FALSE, TRUE)] <- win[2]
  gw
}

# Buckets along the run axis: n_bins or device pixels * multiplier.
family_n_bins <- function(self, run_vertical) {
  self$n_bins %||% as.integer(ceiling(default_px()[if (run_vertical) 2L else 1L] * self$multiplier))
}

# A mapped or set (constant) continuous aesthetic as doubles, or NULL.
aes_values <- function(self, aes, data, n, fname) {
  m <- self$computed_mapping
  v <- if (!is.null(m[[aes]])) eval_mapped(m[[aes]], data) else self$aes_params[[aes]]
  if (is.null(v)) return(NULL)
  if (is_discrete_vec(v)) cli::cli_abort("{.fn {fname}} needs a continuous {aes}.")
  v <- as.double(v)
  if (length(v) == 1L) return(v)
  if (length(v) != n) return(NULL)
  v
}

# ggplot2's group order (add_group() / id()): lexicographic over the
# grouping columns in mapping order, each sorted as sort() sorts it (factor
# levels, locale collation, NA last). Returns the rank of each combine_ids()
# group (1..Ga).
ggplot2_group_rank <- function(ids) {
  aid <- ids$aid
  if (!length(aid$id)) return(1L)
  first <- match(seq_len(aid$n), aid$id)
  reps <- lapply(unname(ids$gcols), function(v) v[first])
  o <- do.call(order, c(reps, list(na.last = TRUE)))
  rank <- integer(aid$n)
  rank[o] <- seq_along(o)
  rank
}

finish_reduce <- function(self, data, idx, lay, info) {
  self$last_reduction <- c(list(n_in = nrow(data), n_out = length(idx)), info)
  out <- data[idx, , drop = FALSE]
  attr(out, "layout") <- lay
  out
}

# ---------------------------------------------------------------------------
# geom_ribbon_fast
# ---------------------------------------------------------------------------

# Orientation as GeomRibbon$setup_params() decides it
# (has_flipped_aes(range_is_orthogonal = TRUE)).
ribbon_flipped <- function(self) {
  o <- self$geom_params$orientation
  if (!is.null(o) && !is.na(o)) return(identical(o, "y"))
  have <- c(names(self$computed_mapping), names(self$aes_params))
  if (any(c("ymin", "ymax") %in% have)) return(FALSE)
  any(c("xmin", "xmax") %in% have)
}

ribbon_fast_reduce <- function(self, data, plot) {
  fname <- "geom_ribbon_fast"
  lay <- attr(data, "layout")
  if (!is.data.frame(data) || nrow(data) == 0L) return(data)
  n <- nrow(data)
  m <- self$computed_mapping
  flipped <- ribbon_flipped(self)
  ax <- if (flipped) "y" else "x"
  rng <- if (flipped) c("xmin", "xmax") else c("ymin", "ymax")
  if (is.null(m[[ax]])) return(data)
  if (!compat_coord_is_linear(plot)) {
    inform_nonlinear(fname)
    return(data)
  }
  flip <- compat_coord_is_flipped(plot)
  nb <- family_n_bins(self, xor(flipped, flip))
  if (n <= 4L * nb) return(data)
  lo <- aes_values(self, rng[1], data, n, fname)
  hi <- aes_values(self, rng[2], data, n, fname)
  if (is.null(lo) || is.null(hi)) return(data)
  tr <- scale_trans(plot, ax)
  a <- position_values(eval_mapped(m[[ax]], data), tr, paste0(fname, "()"))
  ids <- family_ids(plot, data, n, exact_group_cols(m, data, c("x", "y", rng)))
  win <- position_window(plot, ax, tr, flip)
  gw <- free_windows(ids, a, ax, win)
  # a constant bound (set, e.g. ymin = 0) has no extremes to keep
  series <- Filter(function(v) length(v) == n, list(lo, hi))
  if (!length(series)) series <- list(lo)
  v2 <- if (length(series) == 2L) series[[2]] else numeric()
  if (length(series[[1]]) != n) series[[1]] <- rep_len(series[[1]], n)
  idx <- extrema_grouped_raw(a, series[[1]], v2, ids$gid, ids$G, win[1], win[2],
                             as.integer(nb), gw)
  finish_reduce(self, data, idx, lay, list(n_bins = nb, n_groups = ids$G, window = win,
                                           axis = ax, per_panel_windows = length(gw) > 0))
}

# ---------------------------------------------------------------------------
# geom_area_fast
# ---------------------------------------------------------------------------

area_unreduced_reason <- function(code) {
  switch(as.character(code),
    "1" = "two rows of a group have the same x, which {.fn position_stack} adds up",
    "2" = paste("the groups in a panel do not all have the same x values, so",
                "{.fn stat_align} would interpolate them before stacking"),
    "3" = "a panel with several groups has missing or infinite x or y values",
    "4" = "a panel with several groups has both negative and non-negative y values",
    "fill" = "{.fn position_fill} rescales the stack at every x",
    "position" = "only {.fn position_stack} and {.fn position_identity} are supported",
    "unknown")
}

# Returns the reduced data, or NULL when the area cannot be reduced
# correctly (the caller then draws it unreduced). `quiet`: no message.
area_fast_reduce <- function(self, data, plot, quiet = FALSE) {
  fname <- "geom_area_fast"
  # the stock position unless this build reduces a stack (idempotent)
  if (!is.null(self$ggfast_position)) self$position <- self$ggfast_position
  lay <- attr(data, "layout")
  if (!is.data.frame(data) || nrow(data) == 0L) return(data)
  n <- nrow(data)
  m <- self$computed_mapping
  if (is.null(m$x) || is.null(m$y)) return(data)
  if (!compat_coord_is_linear(plot)) {
    if (!quiet) inform_nonlinear(fname)
    return(NULL)
  }
  flipped <- identical(self$geom_params$orientation, "y") ||
    identical(self$stat_params$orientation, "y")
  ax <- if (flipped) "y" else "x"
  vx <- if (flipped) "x" else "y"
  flip <- compat_coord_is_flipped(plot)
  nb <- family_n_bins(self, xor(flipped, flip))
  if (n <= 4L * nb) return(data)
  pos <- self$position
  unreduced <- function(code) {
    if (!quiet) {
      inform_once(paste0("area_", code), paste0(
        "{.fn geom_area_fast} drew the area unreduced: ",
        area_unreduced_reason(code), "."))
    }
    NULL
  }
  stack <- inherits(pos, "PositionStack")
  if (stack && isTRUE(pos$fill)) return(unreduced("fill"))
  if (!stack && !inherits(pos, "PositionIdentity")) return(unreduced("position"))
  tra <- scale_trans(plot, ax)
  a <- position_values(eval_mapped(m[[ax]], data), tra, paste0(fname, "()"))
  v <- eval_mapped(m[[vx]], data)
  if (is_discrete_vec(v)) cli::cli_abort("{.fn {fname}} needs a continuous {vx}.")
  ids <- family_ids(plot, data, n, exact_group_cols(m, data, c("x", "y")))
  win <- position_window(plot, ax, tra, flip)
  if (!stack) {
    gw <- free_windows(ids, a, ax, win)
    idx <- extrema_grouped_raw(a, as.double(v), numeric(), ids$gid, ids$G, win[1], win[2],
                               as.integer(nb), gw)
  } else {
    # stacking adds transformed values
    trv <- scale_trans(plot, vx)
    vt <- position_values(v, trv, paste0(fname, "()"))
    rank <- ggplot2_group_rank(ids)
    sg <- if (length(ids$aid$id)) rank[ids$aid$id] else integer()
    pw <- free_windows(ids, a, ax, win, per = "panel")
    res <- stack_extrema_raw(a, vt, ids$pid$id, ids$Gp, sg, ids$Ga, win[1], win[2],
                             as.integer(nb), pw, isTRUE(pos$reverse))
    if (res$status != 0L) return(unreduced(res$status))
    idx <- res$idx
    # every group now has a row at every x position: stack them with the
    # vectorised equivalent of position_stack() (see stack_fast.R)
    if (!is.null(self$ggfast_position) && stack_fast_ok()) {
      self$position <- position_stack_fast(self$ggfast_position)
    }
  }
  finish_reduce(self, data, idx, lay, list(n_bins = nb, n_groups = ids$G, window = win,
                                           axis = ax, stacked = stack))
}

# ---------------------------------------------------------------------------
# geom_path_fast
# ---------------------------------------------------------------------------

path_fast_reduce <- function(self, data, plot) {
  fname <- "geom_path_fast"
  lay <- attr(data, "layout")
  if (!is.data.frame(data) || nrow(data) == 0L) return(data)
  n <- nrow(data)
  m <- self$computed_mapping
  if (is.null(m$x) || is.null(m$y)) return(data)
  if (!compat_coord_is_linear(plot)) {
    inform_nonlinear(fname)
    return(data)
  }
  flip <- compat_coord_is_flipped(plot)
  # tolerance units across each axis' window: x is drawn vertically under
  # coord_flip
  cells <- if (!is.null(self$n_bins)) {
    rep_len(as.integer(self$n_bins), 2L)
  } else {
    px <- default_px()
    if (flip) px <- rev(px)
    as.integer(ceiling(px * self$multiplier))
  }
  if (n <= 4L * max(cells)) return(data)
  trx <- scale_trans(plot, "x"); try_ <- scale_trans(plot, "y")
  xt <- position_values(eval_mapped(m$x, data), trx, paste0(fname, "()"))
  yt <- position_values(eval_mapped(m$y, data), try_, paste0(fname, "()"))
  ids <- family_ids(plot, data, n, exact_group_cols(m, data, c("x", "y")))
  # windows per panel: data range (whole layer unless the facet scale is
  # free), replaced by coord / scale limits where set
  r <- matrix(range2d_grouped_raw(xt, yt, ids$pid$id, ids$Gp), nrow = 8L)
  glob <- c(suppressWarnings(min(r[1, ], na.rm = TRUE)), suppressWarnings(max(r[2, ], na.rm = TRUE)),
            suppressWarnings(min(r[3, ], na.rm = TRUE)), suppressWarnings(max(r[4, ], na.rm = TRUE)))
  w <- r[1:4, , drop = FALSE]
  if (!isTRUE(ids$fq$free_x)) { w[1, ] <- glob[1]; w[2, ] <- glob[2] }
  if (!isTRUE(ids$fq$free_y)) { w[3, ] <- glob[3]; w[4, ] <- glob[4] }
  wx <- position_window(plot, "x", trx, flip)
  wy <- position_window(plot, "y", try_, flip)
  if (!is.nan(wx[1])) w[1, ] <- wx[1]
  if (!is.nan(wx[2])) w[2, ] <- wx[2]
  if (!is.nan(wy[1])) w[3, ] <- wy[1]
  if (!is.nan(wy[2])) w[4, ] <- wy[2]
  w[!is.finite(w)] <- NaN
  panel_of <- (seq_len(ids$G) - 1L) %/% ids$Ga + 1L
  idx <- path_reduce_raw(xt, yt, ids$gid, ids$G, as.double(w[, panel_of]),
                         cells[1], cells[2])
  finish_reduce(self, data, idx, lay, list(n_bins = cells, n_groups = ids$G,
                                           windows = w))
}

# ---------------------------------------------------------------------------
# Layer constructors
# ---------------------------------------------------------------------------

# Subclass a stock layer so its setup_layer() reduces the data. `reduce`
# returns the reduced data, or NULL to draw the stock layer unreduced.
fast_family_layer <- function(base, class, reduce, fname, n_bins, multiplier) {
  force(base); force(reduce)
  compat_extend_layer(base, class,
    n_bins = n_bins, multiplier = multiplier, last_reduction = NULL,
    ggfast_position = base$position,
    setup_layer = function(self, data, plot) {
      data <- compat_parent_setup_layer(base, self, data, plot)
      self$last_reduction <- NULL
      out <- tryCatch(reduce(self, data, plot),
        ggfast_compat_error = function(e) {
          compat_warn_once(paste0(fname, "() drew the layer unreduced: ",
                                  conditionMessage(e)))
          NULL
        })
      out %||% data
    })
}

check_multiplier <- function(multiplier, n_bins, len = 1L) {
  if (!is.numeric(multiplier) || length(multiplier) != 1L || is.na(multiplier) || multiplier <= 0) {
    cli::cli_abort("{.arg multiplier} must be a positive number.")
  }
  if (!is.null(n_bins) && (!is.numeric(n_bins) || !length(n_bins) %in% seq_len(len) ||
                           anyNA(n_bins) || any(n_bins < 1))) {
    cli::cli_abort("{.arg n_bins} must be NULL or {if (len > 1) 'one or two positive numbers' else 'a positive number'}.")
  }
}

fallback_stock <- function(fname, stock) {
  compat_warn_once(paste0("Falling back to ", stock, "() unreduced: ",
                          .ggfast_state$why %||% "contract check failed"))
}

#' Step layer that reduces the data before ggplot2 sees it
#'
#' A drop-in for `geom_step()`. The layer keeps the same rows as
#' [geom_line_fast()] (per group and x bucket: the first and last row and the
#' rows with the lowest and highest y) and draws them with `geom_step()`.
#'
#' Why the M4 rows are the right rows for a step: in a pixel column, a step
#' covers one unbroken vertical span, from the lowest to the highest of the
#' values it takes there, including the value it holds when it enters the
#' column and the one it carries out of it. With the default `direction =
#' "hv"` the value entering a bucket is the last row of the bucket before,
#' and the value leaving it is the bucket's last row; with `"vh"` these are
#' the bucket's first row and the first row of the next bucket; with `"mid"`
#' the jumps sit halfway between neighbouring rows, and the rows on either
#' side of each bucket edge are kept, so those midpoints do not move. All of
#' those rows are kept, and so is every bucket's lowest and highest row. So
#' per bucket the reduced step spans exactly the same values and joins its
#' neighbours at the same x and height. Only inside a bucket (a quarter of a
#' pixel wide by default) does it hold its values over different stretches.
#'
#' Groups, facets (including free scales), NA breaks, transformed scales,
#' coord and scale limits, `coord_flip()`, `orientation = "y"`, non-linear
#' coords (drawn unreduced with a message), `n_bins`, `multiplier` and small
#' data (drawn as it is, at most `4 * n_bins` rows) work as in
#' [geom_line_fast()].
#'
#' @section Not pixel-identical to geom_step():
#' The same as for [geom_line_fast()], and for the same reason:
#' anti-aliased strokes. Measured on a 1e6-row random walk drawn to a
#' 1600 x 1000 ragg PNG with the default `multiplier = 4`: the share of
#' pixel columns whose top and bottom ink rows match `geom_step()` within
#' 1 px was 0.63 (`"hv"`), 0.62 (`"vh"`) and 0.62 (`"mid"`), against 0.61
#' for [geom_line_fast()] on the same data; the mean grayscale difference
#' over ink pixels was 22 (0-255). In dense, noisy stretches the full step
#' draws hundreds of overlapping strokes per pixel column and the reduced
#' one a few, so the reduced step is slightly lighter there. Raise
#' `multiplier` for more rows and a closer picture.
#'
#' @inheritParams ggplot2::geom_step
#' @inheritParams geom_line_fast
#' @param n_bins Number of buckets along the step's axis (overrides
#'   `multiplier`).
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
#' n <- 1e5
#' counts <- data.frame(t = seq_len(n), level = cumsum(sample(c(-1, 1), n, TRUE)))
#' ggplot(counts, aes(t, level)) +
#'   geom_step_fast()
#'
#' # Vertical first, then horizontal
#' ggplot(counts, aes(t, level)) +
#'   geom_step_fast(direction = "vh")
#' \dontshow{ggplot2::theme_set(.old_theme)}
#' @export
geom_step_fast <- function(mapping = NULL, data = NULL, position = "identity", ...,
                           orientation = NA, lineend = "butt", linejoin = "round",
                           linemitre = 10, arrow = NULL, arrow.fill = NULL,
                           direction = "hv", n_bins = NULL, multiplier = 4,
                           na.rm = FALSE, show.legend = NA, inherit.aes = TRUE) {
  check_multiplier(multiplier, n_bins)
  base <- ggplot2::geom_step(
    mapping = mapping, data = data, position = position, ...,
    orientation = orientation, lineend = lineend, linejoin = linejoin,
    linemitre = linemitre, arrow = arrow, arrow.fill = arrow.fill,
    direction = direction, na.rm = na.rm, show.legend = show.legend,
    inherit.aes = inherit.aes)
  if (!compat_ok()) {
    fallback_stock("geom_step_fast", "geom_step")
    return(base)
  }
  fast_family_layer(base, "LayerStepFast",
    function(self, data, plot) line_fast_reduce(self, data, plot, "geom_step_fast"),
    "geom_step_fast", n_bins, multiplier)
}

#' Ribbon layer that reduces the data before ggplot2 sees it
#'
#' A drop-in for `geom_ribbon()`. Per group and x bucket it keeps the first
#' and last row and the rows holding the lowest and highest `ymin` and the
#' lowest and highest `ymax` (up to six rows per bucket), and draws them with
#' `geom_ribbon()`.
#'
#' Why these rows: the filled region of a ribbon in a pixel column is one
#' unbroken span, from the lowest `ymin` to the highest `ymax` it reaches in
#' that column, and the first and last rows join each bucket to the next with
#' the same segment as the full data. Keeping the extremes of both bounds
#' gives every bucket exactly the same fill span and both outlines (see
#' `outline.type`) the same guarantee as [geom_line_fast()] gives a line.
#' A bound that is set to a constant (e.g. `ymin = 0`) needs no extremes.
#'
#' Groups follow ggplot2: the `group` aesthetic if mapped, otherwise every
#' discrete mapped aesthetic, within each facet panel. Rows with a missing
#' `ymin` or `ymax` break the ribbon as in `geom_ribbon()`: each run of them
#' keeps its first and last row, so ggplot2's "Removed n rows" warning counts
#' only those. Infinite bounds are kept like any other value (drawn at the
#' panel edge). `orientation = "y"` (or mapping `xmin` / `xmax` instead of
#' `ymin` / `ymax`) buckets along y. Facets with free scales, transformed
#' scales, coord and scale limits, `coord_flip()`, non-linear coords (drawn
#' unreduced with a message), `n_bins`, `multiplier` and small data work as in
#' [geom_line_fast()].
#'
#' @section Not pixel-identical to geom_ribbon():
#' Measured on a 1e6-row band around a random walk drawn to a 1600 x 1000
#' ragg PNG with the default `multiplier = 4`: no pixel of the fill differed
#' from `geom_ribbon()` by more than 64 of 255 grey levels (with
#' [geom_line_fast()], 0.5 percent of pixels do), and the mean difference
#' over dark pixels was 1.2. The differences are in anti-aliased edge
#' pixels, whose shade depends on the shape of a bound inside the pixel
#' column, which the reduction keeps only at its extremes; on a thin spike
#' that can move the row where the edge turns dark by up to 5 px (0.74 of
#' pixel columns had their top and bottom dark rows within 1 px). Drawn as
#' outlines only, the bounds behave like [geom_line_fast()] (0.57 of
#' columns within 1 px).
#'
#' @inheritParams ggplot2::geom_ribbon
#' @inheritParams geom_line_fast
#' @param n_bins Number of buckets along the ribbon's axis (overrides
#'   `multiplier`).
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
#' n <- 1e5
#' band <- data.frame(t = seq_len(n), mid = cumsum(rnorm(n)))
#' band$spread <- 5 + abs(cumsum(rnorm(n, sd = 0.05)))
#' ggplot(band, aes(t, ymin = mid - spread, ymax = mid + spread)) +
#'   geom_ribbon_fast(alpha = 0.6) +
#'   geom_line_fast(aes(y = mid))
#' \dontshow{ggplot2::theme_set(.old_theme)}
#' @export
geom_ribbon_fast <- function(mapping = NULL, data = NULL, position = "identity", ...,
                             orientation = NA, lineend = "butt", linejoin = "round",
                             linemitre = 10, outline.type = "both", n_bins = NULL,
                             multiplier = 4, na.rm = FALSE, show.legend = NA,
                             inherit.aes = TRUE) {
  check_multiplier(multiplier, n_bins)
  base <- ggplot2::geom_ribbon(
    mapping = mapping, data = data, position = position, ...,
    orientation = orientation, lineend = lineend, linejoin = linejoin,
    linemitre = linemitre, outline.type = outline.type, na.rm = na.rm,
    show.legend = show.legend, inherit.aes = inherit.aes)
  if (!compat_ok()) {
    fallback_stock("geom_ribbon_fast", "geom_ribbon")
    return(base)
  }
  fast_family_layer(base, "LayerRibbonFast", ribbon_fast_reduce, "geom_ribbon_fast",
                    n_bins, multiplier)
}

#' Area layer that reduces the data before ggplot2 sees it
#'
#' A drop-in for `geom_area()`, with its defaults: `stat_align()` and
#' `position_stack()`.
#'
#' A single area per panel (one group) is reduced like [geom_ribbon_fast()]
#' with `ymin = 0`: per x bucket the first, last, lowest and highest row, which
#' keeps every bucket's fill span and the outline exact.
#'
#' Stacked areas (several groups in a panel) are reduced only where that
#' gives the same stack. Stacking adds the groups' values at each x, so the
#' boundaries between the bands are running sums over the groups, from the
#' bottom group up. When every group in the panel has the same x values,
#' each once, all y values are finite and they are either all non-negative
#' or all negative, the layer keeps the same x positions for every group:
#' per bucket the first and last x and the x positions where any of those
#' running sums (in the stacking order of `position_stack()`, including
#' `reverse = TRUE`) is lowest or highest. Every band boundary then has the
#' guarantee of [geom_line_fast()], `stat_align()` has nothing to
#' interpolate, and the rows are stacked by a vectorised equivalent of
#' `position_stack()` (ggplot2's own stacks one x position at a time, which
#' takes seconds for tens of thousands of positions; the equivalent is
#' checked against it once per session and not used if they disagree).
#'
#' Otherwise the layer is drawn unreduced, exactly as `geom_area()` draws
#' it, with a message that says why: groups with different x values (which
#' `stat_align()` would interpolate before stacking), a repeated x in a
#' group, missing values or both signs in a stacked panel, `position_fill()`
#' or another position. Reducing groups separately and stacking afterwards
#' would draw a different picture, so it is never done.
#'
#' `position = "identity"` reduces every group on its own (no stacking).
#' Groups, facets (including free scales), NA breaks (single areas),
#' transformed scales, coord and scale limits, `coord_flip()`,
#' `orientation = "y"`, non-linear coords (unreduced, with a message),
#' `n_bins`, `multiplier` and small data work as in [geom_line_fast()].
#'
#' @section Not pixel-identical to geom_area():
#' Measured on 1600 x 1000 ragg PNGs with the default `multiplier = 4`. One
#' area from a 1e6-row random walk: 0.93 of pixel columns had their top and
#' bottom dark rows within 1 px of `geom_area()`, and no pixel differed by
#' more than 64 of 255 grey levels. Four stacked groups of 50,000 rows each
#' (opaque fills, no outline): per pixel column and band, 0.94 had the
#' band's top and bottom rows within 1 px, again with no pixel off by more
#' than 64 levels. The differences are anti-aliased edge pixels, as for
#' [geom_ribbon_fast()].
#'
#' @inheritParams ggplot2::geom_area
#' @inheritParams geom_line_fast
#' @param position Position adjustment: `"stack"` (default) or
#'   `"identity"`; others draw unreduced.
#' @param n_bins Number of buckets along the area's axis (overrides
#'   `multiplier`).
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
#'     palette.fill.continuous = c("#eadbbd", "#d4a03c", "#bf5a36", "#5a2a1c")))}
#' library(ggplot2)
#' set.seed(1)
#' n <- 5e4
#' load <- data.frame(
#'   t = rep(seq_len(n), 3),
#'   source = rep(c("solar", "wind", "hydro"), each = n),
#'   mw = abs(c(cumsum(rnorm(n)), cumsum(rnorm(n)), cumsum(rnorm(n))))
#' )
#'
#' # One area
#' ggplot(load[load$source == "wind", ], aes(t, mw)) +
#'   geom_area_fast()
#'
#' # Stacked: every source has the same t values, so the stack is reduced
#' ggplot(load, aes(t, mw, fill = source)) +
#'   geom_area_fast()
#' \dontshow{ggplot2::theme_set(.old_theme)}
#' @export
geom_area_fast <- function(mapping = NULL, data = NULL, position = "stack", ...,
                           orientation = NA, outline.type = "upper",
                           lineend = "butt", linejoin = "round", linemitre = 10,
                           n_bins = NULL, multiplier = 4, na.rm = FALSE,
                           show.legend = NA, inherit.aes = TRUE) {
  check_multiplier(multiplier, n_bins)
  base <- ggplot2::geom_area(
    mapping = mapping, data = data, position = position, ...,
    orientation = orientation, outline.type = outline.type, lineend = lineend,
    linejoin = linejoin, linemitre = linemitre, na.rm = na.rm,
    show.legend = show.legend, inherit.aes = inherit.aes)
  if (!compat_ok()) {
    fallback_stock("geom_area_fast", "geom_area")
    return(base)
  }
  fast_family_layer(base, "LayerAreaFast", area_fast_reduce, "geom_area_fast",
                    n_bins, multiplier)
}

#' Path layer that reduces the data before ggplot2 sees it
#'
#' A drop-in for `geom_path()`: rows are drawn in data order and x need not
#' be monotone, so the reduction works in the plane, not on x buckets.
#'
#' The tolerance is a unit of `1 / multiplier` device pixels (a quarter of a
#' pixel by default), measured in the scales' transformed space. Within each
#' group the path is walked in data order. The layer keeps the first row,
#' then every row that is more than one unit away (in x or in y) from the
#' last row it kept, and the last row before every break and at the end.
#' This is radial-distance simplification with a square neighbourhood.
#'
#' Guarantee: every point of the reduced path is within `sqrt(2)` units of
#' the full path and vice versa, i.e. at most `sqrt(2) / multiplier` device
#' pixels (0.35 px by default). Each dropped stretch stays within one unit of
#' the kept row it started from, and the reduced segment that replaces it
#' starts at that row and ends where the full path leaves the square. The
#' unit is based on the device size, so the panel's own margins, facets and
#' axis expansion only make it smaller.
#'
#' How much the data shrinks depends on the path: about `multiplier` rows
#' per pixel of path length are kept, so a densely sampled track (many rows
#' per pixel of length) shrinks a lot, while a path whose consecutive rows
#' are a pixel or more apart (e.g. a long random walk) keeps nearly every
#' row and gains little.
#'
#' Groups follow ggplot2 (the `group` aesthetic if mapped, otherwise every
#' discrete mapped aesthetic, within each facet panel); rows of a group need
#' not be contiguous. A run of rows with a missing x or y breaks the path as
#' in `geom_path()` and keeps its first and last row; rows with an infinite
#' coordinate are all kept. Facets with free scales use each panel's own
#' range. Transformed scales, coord and scale limits, `coord_flip()`,
#' non-linear coords (drawn unreduced with a message) and small data (at most
#' `4 * n_bins` rows, drawn as it is) work as in [geom_line_fast()].
#' Arrows are drawn at the same ends.
#'
#' @section Not pixel-identical to geom_path():
#' Measured on a 1e6-row spiral drawn to a 1600 x 1000 ragg PNG with the
#' default `multiplier = 4`. The layer kept 3.9 percent of the rows. With a
#' smooth spiral the two images were nearly identical (mean grayscale
#' difference over ink pixels 0.1 of 255, no pixel off by more than 64
#' levels). With small random jitter on every row (about 0.04 px) the full
#' path zigzags hundreds of times per pixel and its strokes pile up into a
#' solid band, while the reduced path is a single anti-aliased line, so it
#' is lighter (mean difference over ink pixels 104); in both cases every ink
#' pixel of either image was within 1 px of ink in the other.
#'
#' @inheritParams ggplot2::geom_path
#' @inheritParams geom_line_fast
#' @param n_bins Number of tolerance units across the x and y windows (one
#'   number for both, or two); overrides `multiplier`.
#' @param multiplier Tolerance units per device pixel when `n_bins` is
#'   `NULL`.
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
#' n <- 1e5
#' s <- seq(0, 6 * pi, length.out = n)
#' track <- data.frame(
#'   lon = sin(s) * (1 + s / 20),
#'   lat = cos(1.5 * s) * (1 + s / 30)
#' )
#' ggplot(track, aes(lon, lat)) +
#'   geom_path_fast()
#'
#' # How many rows were drawn
#' p <- ggplot(track, aes(lon, lat)) + geom_path_fast()
#' invisible(ggplot_build(p))
#' p@layers[[1]]$last_reduction$n_out
#' \dontshow{ggplot2::theme_set(.old_theme)}
#' @export
geom_path_fast <- function(mapping = NULL, data = NULL, position = "identity", ...,
                           lineend = "butt", linejoin = "round", linemitre = 10,
                           arrow = NULL, arrow.fill = NULL, n_bins = NULL,
                           multiplier = 4, na.rm = FALSE, show.legend = NA,
                           inherit.aes = TRUE) {
  check_multiplier(multiplier, n_bins, len = 2L)
  base <- ggplot2::geom_path(
    mapping = mapping, data = data, position = position, ...,
    lineend = lineend, linejoin = linejoin, linemitre = linemitre,
    arrow = arrow, arrow.fill = arrow.fill, na.rm = na.rm,
    show.legend = show.legend, inherit.aes = inherit.aes)
  if (!compat_ok()) {
    fallback_stock("geom_path_fast", "geom_path")
    return(base)
  }
  fast_family_layer(base, "LayerPathFast", path_fast_reduce, "geom_path_fast",
                    n_bins, multiplier)
}
