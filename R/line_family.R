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
  x_raw <- eval_mapped(m$x, data)
  y_raw <- eval_mapped(m$y, data)
  xt <- position_values(x_raw, trx, paste0(fname, "()"))
  yt <- position_values(y_raw, try_, paste0(fname, "()"))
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
  info <- list(n_bins = cells, n_groups = ids$G, windows = w, mode = "rows")
  # layers switched by ggfast_enable() (stock geom, no store) draw rows
  raster <- if (is.null(self$ggfast_store)) FALSE else self$raster %||% NA
  want <- if (is.na(raster)) length(idx) > path_ink_min_rows(n) else isTRUE(raster)
  if (want) {
    out <- ink_try(self, data, plot, x_raw, y_raw, xt, yt, ids, idx, info,
                   ink_fname(self, "geom_path_fast"))
    if (!is.null(out)) return(out)
  }
  finish_reduce(self, data, idx, lay, info)
}

# The name a layer's messages use: the fast layer's, or the stock one's for
# a layer switched by ggfast_enable().
ink_fname <- function(self, fname) {
  if (is.null(self$ggfast_auto)) fname else sub("_fast$", "", fname)
}

# The raster-mode build when it is supported (the tiny layer data, with
# last_reduction set), else NULL after one message. `kind`: "path", "line"
# or "step"; `run_y`: a line or step runs along y.
ink_try <- function(self, data, plot, x_raw, y_raw, xt, yt, ids, idx, info, fname,
                    kind = "path", run_y = FALSE) {
  lay <- attr(data, "layout")
  n <- nrow(data)
  why <- path_ink_unsupported(self, data, n, ids$gid)
  if (is.null(why) && !compat_path_ink_ok()) {
    why <- paste("ggplot2 does not behave as expected:",
                 .ggfast_state$path_ink_why %||% "check failed")
  }
  if (is.null(why) && kind != "path" && !compat_line_ink_ok()) {
    why <- paste("ggplot2 does not behave as expected:",
                 .ggfast_state$line_ink_why %||% "check failed")
  }
  if (is.null(why)) {
    out <- path_ink_reduce(self, data, plot, x_raw, y_raw, xt, yt, ids, idx,
                           kind = kind, run_y = run_y, fname = fname)
    attr(out, "layout") <- lay
    self$last_reduction <- c(list(n_in = n, n_out = nrow(out)),
                             utils::modifyList(info, list(mode = "raster",
                                                          n_kernel = length(idx))))
    return(out)
  }
  what <- switch(kind, path = "path", line = "line", step = "step")
  inform_once(paste0(kind, "_ink_unsupported"), paste0(
    "{.fn ", fname, "} drew a dense ", what, " from its reduced rows, not as an image: ",
    "the image does not support ", why, "."))
  NULL
}

# Raster mode of geom_path_fast() ("ink"): a dense path is drawn at device
# resolution when the panel is drawn (path_ink_raw(), see the Rust docs),
# from the transformed positions kept in the layer's store. ggplot2 gets a
# tiny layer: one row per group (its aesthetics, for the scales and the
# legend) plus the rows holding each panel's x / y extremes. Supported when
# every aesthetic that changes the stroke (colour, alpha, linewidth) is
# constant within each group, the linetype is solid, the join is round, the
# position is identity and there is no arrow; otherwise the kernel rows are
# drawn as before.

# Raster mode is used (raster = NA) when the row-reduction kernel keeps more
# than one row per 16 device pixels and more than one row in 16 (drawing a
# kept row costs ggplot2 and ragg about 20 times as much as the image costs
# per input row).
path_ink_min_rows <- function(n) max(prod(as.double(default_px())) / 16, n / 16)

# Why the ink mode cannot draw this layer (NULL if it can).
path_ink_unsupported <- function(self, data, n, gid) {
  gp <- self$geom_params
  if (!is.null(gp$arrow)) return("arrows")
  if (!identical(gp$linejoin %||% "round", "round")) return("a linejoin other than \"round\"")
  if (!inherits(self$position, "PositionIdentity")) return("a position other than identity")
  m <- self$computed_mapping
  m <- m[setdiff(names(m), names(self$aes_params))]
  lt <- self$aes_params$linetype
  if (!is.null(m$linetype)) return("a mapped linetype")
  if (!is.null(lt) && !linetype_is_solid(lt)) return("a linetype other than solid")
  for (a in c("colour", "alpha", "linewidth")) {
    if (is.null(m[[a]])) next
    v <- eval_mapped(m[[a]], data)
    if (!const_in_groups(v, gid, n)) return(paste0(a, " that varies within a group"))
  }
  NULL
}

linetype_is_solid <- function(lt) {
  length(lt) == 1L && !is.na(lt) && (identical(lt, "solid") || identical(as.character(lt), "1"))
}

# Is v constant within every group (gid: integer ids, empty = one group)?
const_in_groups <- function(v, gid, n) {
  if (length(v) <= 1L) return(TRUE)
  if (length(v) != n) return(FALSE)
  if (!length(gid)) return(all(vctrs::vec_equal(v, v[1L], na_equal = TRUE)))
  first <- match(seq_len(max(gid)), gid)
  all(vctrs::vec_equal(v, v[first[gid]], na_equal = TRUE))
}

# Build side of the ink mode: keeps positions and kernel rows in the store,
# returns the tiny layer data: per panel two rows carrying the x / y extremes
# (the position scales train on them), and one row per group with its own
# position (for its aesthetics and the legend). x and y are mapped to
# columns of their own so a row can carry the x of one data row and the y of
# another, and every tiny row is complete (GeomPath$handle_na() would drop
# and count it otherwise).
path_ink_reduce <- function(self, data, plot, x_raw, y_raw, xt, yt, ids, idx,
                            kind = "path", run_y = FALSE, fname = "geom_path_fast") {
  n <- nrow(data)
  store <- self$ggfast_store
  m <- self$computed_mapping
  # scale limits censor as in ggplot2 (the path breaks there)
  xo <- position_oob(plot, "x", xt)
  yo <- position_oob(plot, "y", yt)
  gid <- ids$gid
  pid <- ids$pid$id
  Gp <- ids$Gp
  rx <- matrix(range2d_grouped_raw(xo, xo, pid, Gp), nrow = 8L)[5:6, , drop = FALSE]
  ry <- matrix(range2d_grouped_raw(yo, yo, pid, Gp), nrow = 8L)[7:8, , drop = FALSE]
  G <- if (length(gid)) ids$G else 1L
  # rows GeomPath$handle_na() would drop: outside the first and last complete
  # row of their group (in data order; for a line, in the order
  # GeomLine$setup_data() sorts the rows into); reported at draw time with
  # ggplot2's warning. A step drops them before stairstep() sorts the rest,
  # so the kernel leaves them out.
  cc <- ink_complete_raw(xo, yo, gid, G, kind == "step")
  fc <- cc$first
  fc[fc == 0L] <- NA_integer_
  skip <- cc$drop
  removed <- if (kind != "line") cc$removed else if (run_y) {
    line_na_removed_raw(yo, xo, gid, G)
  } else {
    line_na_removed_raw(xo, yo, gid, G)
  }
  panel_of_g <- if (length(pid)) (seq_len(G) - 1L) %/% ids$Ga + 1L else rep.int(1L, G)
  base <- integer(); ix <- integer(); iy <- integer()
  for (p in seq_len(Gp)) {
    px <- rx[, p]; py <- ry[, p]
    if (px[1] == 0 || py[1] == 0) next
    base <- c(base, px); ix <- c(ix, px); iy <- c(iy, py)
  }
  # one row per group: its first complete row; a group without one borrows
  # the position of its panel's extreme rows (it draws nothing)
  first <- cc$any
  first[first == 0L] <- NA_integer_
  gs <- which(!is.na(fc))
  gn <- which(!is.na(first) & is.na(fc))
  pn <- panel_of_g[gn]
  keep <- rx[1, pn] > 0 & ry[1, pn] > 0
  base <- c(base, fc[gs], first[gn][keep])
  ix <- c(ix, fc[gs], rx[1, pn][keep])
  iy <- c(iy, fc[gs], ry[1, pn][keep])
  out <- data[base, , drop = FALSE]
  out$.ggfast_x <- with_label(x_raw[ix], rlang::as_label(m$x))
  out$.ggfast_y <- with_label(y_raw[iy], rlang::as_label(m$y))
  out$.ggfast_gid <- if (length(gid)) gid[base] else rep.int(1L, length(base))
  store$counter <- (store$counter %||% 0L) + 1L
  token <- store$counter
  gp <- self$geom_params
  direction <- gp$direction %||% "hv"
  # the direction stairstep() sees (swapped for orientation "y")
  sdir <- if (run_y) switch(direction, hv = "vh", vh = "hv", direction) else direction
  store$builds[[as.character(token)]] <- list(
    x = xo, y = yo, gid = gid, idx = idx, removed = removed,
    kind = kind, run_y = run_y, fname = fname, skip = skip, direction = direction,
    # the name ggplot2's missing-values warning uses (the geom's class)
    na_name = if (kind == "path" && is.null(self$ggfast_auto)) "geom_path_fast" else paste0("geom_", kind),
    step = if (kind == "step") match(sdir, c("hv", "vh", "mid")) else 0L,
    cap = match(self$geom_params$lineend %||% "butt", c("butt", "round", "square")) - 1L,
    lineend = self$geom_params$lineend %||% "butt",
    linemitre = self$geom_params$linemitre %||% 10)
  if (length(store$builds) > 2L) store$builds <- utils::tail(store$builds, 2L)
  out$.ggfast_token <- rep.int(token, nrow(out))
  m$x <- rlang::quo(.ggfast_x)
  m$y <- rlang::quo(.ggfast_y)
  m$ggfast_gid <- rlang::quo(.ggfast_gid)
  m$ggfast_token <- rlang::quo(.ggfast_token)
  self$computed_mapping <- m
  out
}

# Draw side: one gTree per panel, rasterised in makeContent().
path_ink_panel <- function(st, data, panel_params, coord, store) {
  kind <- st$kind %||% "path"
  lead <- paste0("{.fn ", st$fname %||% "geom_path_fast", "} drew a dense ", kind,
                 " from its reduced rows instead of as an image: ")
  if (!identical(compat_coord_clip(coord), "on")) {
    inform_once(paste0(kind, "_ink_clip"), paste0(lead, "the coord does not clip to the panel."))
    return(path_ink_vector(st, data, panel_params, coord))
  }
  lt <- data$linetype
  if (!is.null(lt) && !all(vapply(lt, linetype_is_solid, TRUE))) {
    inform_once(paste0(kind, "_ink_linetype"), paste0(lead, "the linetype is not solid."))
    return(path_ink_vector(st, data, panel_params, coord))
  }
  # one entry per group of this panel, in ggplot2's drawing order
  d1 <- data[!duplicated(data$ggfast_gid), , drop = FALSE]
  d1 <- d1[order(d1$group), , drop = FALSE]
  cols <- ggplot2::alpha(d1$colour, d1$alpha)
  rgba <- grDevices::col2rgb(cols, alpha = TRUE) / 255
  rgba[, is.na(cols)] <- 0
  x <- list(st = st, order = as.integer(d1$ggfast_gid), rgba = as.double(rgba),
            lwd = as.double(d1$linewidth) * ggplot2::.pt,
            aff = npc_affine(data, panel_params, coord), store = store,
            panel = as.integer(data$PANEL[1]))
  grid::gTree(x = x, name = paste0("ggfast_", kind, "_fast"), cl = "ggfast_path_ink")
}

# The kernel rows of one panel drawn by GeomPath (draw-time fallback).
path_ink_vector <- function(st, data, panel_params, coord) {
  gids <- unique(data$ggfast_gid)
  idx <- st$idx
  if (length(st$gid)) idx <- idx[st$gid[idx] %in% gids]
  g <- if (length(st$gid)) st$gid[idx] else rep(1L, length(idx))
  d1 <- data[!duplicated(data$ggfast_gid), , drop = FALSE]
  k <- match(g, d1$ggfast_gid)
  df <- d1[k, setdiff(names(d1), c("x", "y")), drop = FALSE]
  df$x <- st$x[idx]; df$y <- st$y[idx]
  kind <- st$kind %||% "path"
  if (kind == "step") {
    return(ggplot2::GeomStep$draw_panel(df, panel_params, coord, lineend = st$lineend,
                                        linejoin = "round", linemitre = st$linemitre,
                                        direction = st$direction, flipped_aes = st$run_y))
  }
  # GeomLine$setup_data() order: group, then the run coordinate
  if (kind == "line") df <- df[order(df$group, if (st$run_y) df$y else df$x), , drop = FALSE]
  ggplot2::GeomPath$draw_panel(df, panel_params, coord, lineend = st$lineend,
                               linejoin = "round", linemitre = st$linemitre)
}

#' @export
makeContent.ggfast_path_ink <- function(x) {
  a <- x$x
  st <- a$st
  px <- grDevices::dev.size("px")
  dpi <- px / grDevices::dev.size("in")
  ll <- grid::deviceLoc(grid::unit(0, "npc"), grid::unit(0, "npc"), valueOnly = TRUE)
  ur <- grid::deviceLoc(grid::unit(1, "npc"), grid::unit(1, "npc"), valueOnly = TRUE)
  L <- ll$x * dpi[1]; R <- ur$x * dpi[1]
  B <- px[2] - ll$y * dpi[2]; Tp <- px[2] - ur$y * dpi[2]
  px0 <- floor(L); py0 <- floor(Tp)
  w <- as.integer(ceiling(R) - px0); h <- as.integer(ceiling(B) - py0)
  if (w < 1L || h < 1L) return(grid::setChildren(x, grid::gList()))
  f <- a$aff
  sx <- R - L; sy <- B - Tp
  map <- c(L - px0 + f[1] * sx, f[2] * sx, f[3] * sx,
           B - py0 - f[4] * sy, -f[5] * sy, -f[6] * sy,
           L - px0, R - px0, Tp - py0, B - py0)
  # line width in device pixels (lwd 1 = 1/96 inch)
  hw <- a$lwd * dpi[1] / 96 / 2
  hw[!is.finite(hw)] <- 0
  nr <- if (identical(st$kind %||% "path", "path")) {
    path_ink_raw(st$x, st$y, st$gid, a$order, a$rgba, hw, st$cap, map, w, h,
                 as.double(c(px0, py0)), TRUE)
  } else {
    line_ink_raw(st$x, st$y, st$gid, a$order, a$rgba, hw, st$cap, map, w, h,
                 as.double(c(px0, py0)), TRUE, isTRUE(st$run_y), as.integer(st$step),
                 as.integer(st$skip))
  }
  nr <- structure(nr, dim = c(h, w), class = "nativeRaster", channels = 4L)
  rg <- grid::rasterGrob(nr,
    x = grid::unit(px0 / dpi[1] - ll$x, "inches"),
    y = grid::unit((px[2] - py0 - h) / dpi[2] - ll$y, "inches"),
    width = grid::unit(w / dpi[1], "inches"), height = grid::unit(h / dpi[2], "inches"),
    just = c("left", "bottom"), interpolate = FALSE, name = "ggfast_path_fast",
    # the kernel clips to the panel as ragg does; clipping the image again
    # would dim the pixels the panel edges cut
    vp = grid::viewport(clip = "off"))
  store <- a$store
  if (is.environment(store)) {
    store$last_raster[[as.character(a$panel)]] <- nr
    store$last_raster_box[[as.character(a$panel)]] <- c(rows = py0 + c(1, h), cols = px0 + c(1, w))
  }
  grid::setChildren(x, grid::gList(rg))
}


# handle_na() of the raster-mode geoms: the tiny rows are complete; warn as
# GeomPath would have for the rows of the full data.
ink_handle_na <- function(parent) {
  force(parent)
  function(self, data, params) {
    tok <- data$ggfast_token
    if (is.null(tok)) return(ggplot2::ggproto_parent(parent, self)$handle_na(data, params))
    st <- params$ggfast_store$builds[[as.character(tok[1])]]
    k <- st$removed %||% 0L
    if (k > 0L && !isTRUE(params$na.rm)) {
      cli::cli_warn(paste0("Removed {k} row{?s} containing missing values or values ",
                           "outside the scale range ({.fn ", st$na_name, "})."))
    }
    data
  }
}

# draw_panel() of the raster-mode geoms for a build with a token.
ink_draw <- function(data, panel_params, coord, ggfast_store) {
  st <- ggfast_store$builds[[as.character(data$ggfast_token[1])]]
  if (is.null(st)) {
    inform_once("path_ink_dropped", paste(
      "A raster-mode layer keeps the data of its two most recent builds only;",
      "build the plot again to draw it."))
    return(grid::nullGrob())
  }
  path_ink_panel(st, data, panel_params, coord, ggfast_store)
}

# A child of GeomPath, GeomLine or GeomStep that also draws the raster-mode
# builds (data with a token); `class` NULL keeps the parent's class (layers
# switched by ggfast_enable()). draw_panel() lists the parent's parameters
# explicitly: ggplot2 passes a geom the parameters its draw_panel() names.
ink_geom <- function(parent, class = NULL) {
  draw <- if (identical(parent, ggplot2::GeomStep)) ink_draw_step() else ink_draw_path(parent)
  ggplot2::ggproto(class, parent, handle_na = ink_handle_na(parent), draw_panel = draw)
}

ink_draw_step <- function() {
  function(self, data, panel_params, coord, lineend = "butt", linejoin = "round",
           linemitre = 10, arrow = NULL, arrow.fill = NULL, direction = "hv",
           flipped_aes = FALSE, ggfast_store = NULL) {
    if (!is.null(data$ggfast_token)) return(ink_draw(data, panel_params, coord, ggfast_store))
    ggplot2::ggproto_parent(ggplot2::GeomStep, self)$draw_panel(
      data, panel_params, coord, lineend = lineend, linejoin = linejoin,
      linemitre = linemitre, arrow = arrow, arrow.fill = arrow.fill,
      direction = direction, flipped_aes = flipped_aes)
  }
}

ink_draw_path <- function(parent) {
  force(parent)
  function(self, data, panel_params, coord, arrow = NULL, arrow.fill = NULL,
           lineend = "butt", linejoin = "round", linemitre = 10,
           na.rm = FALSE, ggfast_store = NULL) {
    if (!is.null(data$ggfast_token)) return(ink_draw(data, panel_params, coord, ggfast_store))
    ggplot2::ggproto_parent(parent, self)$draw_panel(
      data, panel_params, coord, arrow = arrow, arrow.fill = arrow.fill,
      lineend = lineend, linejoin = linejoin, linemitre = linemitre, na.rm = na.rm)
  }
}

#' @rdname geom_path_fast
#' @format NULL
#' @usage NULL
#' @export
GeomPathFast <- ink_geom(ggplot2::GeomPath, "GeomPathFast")

# The geoms of geom_line_fast() and geom_step_fast() and of lines, steps and
# paths switched by ggfast_enable(): the stock class, so the layer looks
# like the stock one (and ggplot2's messages name geom_line() and
# geom_step(), as before the raster mode).
GeomLineFast <- ink_geom(ggplot2::GeomLine)
GeomStepFast <- ink_geom(ggplot2::GeomStep)
GeomPathAuto <- ink_geom(ggplot2::GeomPath)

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

#' Fast step layer for large data
#'
#' A drop-in for [ggplot2::geom_step()] that works as [geom_line_fast()]
#' does. A noisy step is drawn as one image per panel, with the same pixels
#' as `geom_step()` on ragg. A smooth one is drawn from the first, last,
#' lowest and highest row of each x bucket, which keeps every jump's height
#' and where it lands, for every `direction`.
#'
#' Fallbacks are those of [geom_line_fast()].
#'
#' @inheritParams ggplot2::geom_step
#' @inheritParams geom_line_fast
#' @param n_bins Number of buckets along the step's axis. Overrides
#'   `multiplier`.
#' @param raster `NA` (the default) draws a noisy step as an image, `TRUE`
#'   always when it can, `FALSE` never. The default comes from the option
#'   `ggfast.raster`.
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
                           raster = getOption("ggfast.raster", raster_default()),
                           na.rm = FALSE, show.legend = NA, inherit.aes = TRUE) {
  data <- source_arg(data)
  check_multiplier(multiplier, n_bins)
  check_raster(raster)
  if (!compat_ok()) {
    fallback_stock("geom_step_fast", "geom_step")
    return(ggplot2::geom_step(
      mapping = mapping, data = data, position = position, ...,
      orientation = orientation, lineend = lineend, linejoin = linejoin,
      linemitre = linemitre, arrow = arrow, arrow.fill = arrow.fill,
      direction = direction, na.rm = na.rm, show.legend = show.legend,
      inherit.aes = inherit.aes))
  }
  direction <- rlang::arg_match0(direction, c("hv", "vh", "mid"))
  store <- new.env(parent = emptyenv())
  base <- ggplot2::layer(
    geom = GeomStepFast, stat = "identity", data = data, mapping = mapping,
    position = position, show.legend = show.legend, inherit.aes = inherit.aes,
    params = list(na.rm = na.rm, orientation = orientation, lineend = lineend,
                  linejoin = linejoin, linemitre = linemitre, arrow = arrow,
                  arrow.fill = arrow.fill, direction = direction,
                  ggfast_store = store, ...))
  out <- fast_family_layer(base, "LayerStepFast",
    function(self, data, plot) line_fast_reduce(self, data, plot, "geom_step_fast"),
    "geom_step_fast", n_bins, multiplier)
  out$raster <- raster
  out$ggfast_store <- store
  # reads a ggfast_source() in batches (R/sources.R)
  out$ggfast_streams <- TRUE
  out
}

# The default of `raster` when the option ggfast.raster is not set (used by
# geom_line_fast(), geom_step_fast(), geom_path_fast() and ggfast_enable()).
raster_default <- function() NA

check_raster <- function(raster, arg = "raster") {
  if (!is.logical(raster) || length(raster) != 1L) {
    opt <- getOption("ggfast.raster")
    if (!is.null(opt) && identical(raster, opt)) {
      cli::cli_abort(c("{.arg {arg}} must be NA, TRUE or FALSE.",
                       "i" = "It comes from the option {.code ggfast.raster}, which is {.val {format(opt)}}."))
    }
    cli::cli_abort("{.arg {arg}} must be NA, TRUE or FALSE.")
  }
}

#' Fast ribbon layer for large data
#'
#' A drop-in for [ggplot2::geom_ribbon()]. For each x bucket (four per pixel
#' by default) it keeps the first and last row and the rows with the lowest
#' and highest `ymin` and `ymax`, so the band covers the same range in every
#' pixel column. Edge pixels can differ slightly from `geom_ribbon()`.
#' Ribbons are never drawn as an image.
#'
#' Groups, facets, missing values, `orientation` and `coord_flip()` work as
#' in `geom_ribbon()`. On a non-linear coord every row is drawn, with a
#' message.
#'
#' @inheritParams ggplot2::geom_ribbon
#' @inheritParams geom_line_fast
#' @param n_bins Number of buckets along the ribbon's axis. Overrides
#'   `multiplier`.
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
  data <- source_arg(data)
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

#' Fast area layer for large data
#'
#' A drop-in for [ggplot2::geom_area()]. A single area is reduced like
#' [geom_ribbon_fast()] with `ymin = 0`. Edge pixels can differ slightly from
#' `geom_area()`.
#'
#' A stack is reduced only when every group in the panel has the same x
#' values, each once, with finite y values of one sign, as in a long table
#' of several series over one time axis. Otherwise the layer draws every
#' row, as `geom_area()` does, with a message that says why. That covers
#' groups with different x values, missing values, mixed signs and
#' `position_fill()`.
#'
#' @inheritParams ggplot2::geom_area
#' @inheritParams geom_line_fast
#' @param position Position adjustment: `"stack"` (the default) or
#'   `"identity"`. Other positions draw every row.
#' @param n_bins Number of buckets along the area's axis. Overrides
#'   `multiplier`.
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
  data <- source_arg(data)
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

#' Fast path layer for large data
#'
#' A drop-in for [ggplot2::geom_path()]. A path is drawn from a row each
#' time it has moved a quarter of a pixel, which keeps it within 0.35 pixels
#' of the full path, so a finely sampled track shrinks a lot. A dense path
#' such as a random walk, whose rows are a pixel or more apart, gains
#' nothing from that and is drawn as one image per panel instead, with the
#' same pixels as `geom_path()` on ragg.
#'
#' Groups, facets, missing values and `coord_flip()` work as in
#' `geom_path()`. These cases are drawn another way, with a message:
#' * On a non-linear coord every row is drawn.
#' * A dashed path, an arrow, a join other than round, or a colour, alpha or
#'   width that changes along a group can't be drawn as an image, so the
#'   reduced rows are drawn.
#'
#' @inheritParams ggplot2::geom_path
#' @inheritParams geom_line_fast
#' @param n_bins Number of tolerance steps across the x and y range (one
#'   number for both, or two). Overrides `multiplier`.
#' @param multiplier Tolerance steps per device pixel when `n_bins` is
#'   `NULL`.
#' @param raster `NA` (the default) draws a dense path as an image, `TRUE`
#'   always when it can, `FALSE` never. The default comes from the option
#'   `ggfast.raster`.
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
#'
#' # A random walk keeps nearly every row, so it is drawn as an image
#' walk <- data.frame(x = cumsum(rnorm(n)), y = cumsum(rnorm(n)))
#' p <- ggplot(walk, aes(x, y)) + geom_path_fast()
#' p
#' p@layers[[1]]$last_reduction$mode
#' \dontshow{ggplot2::theme_set(.old_theme)}
#' @export
geom_path_fast <- function(mapping = NULL, data = NULL, position = "identity", ...,
                           lineend = "butt", linejoin = "round", linemitre = 10,
                           arrow = NULL, arrow.fill = NULL, n_bins = NULL,
                           multiplier = 4,
                           raster = getOption("ggfast.raster", raster_default()), na.rm = FALSE,
                           show.legend = NA, inherit.aes = TRUE) {
  data <- source_arg(data)
  check_multiplier(multiplier, n_bins, len = 2L)
  check_raster(raster)
  if (!compat_ok()) {
    fallback_stock("geom_path_fast", "geom_path")
    return(ggplot2::geom_path(
      mapping = mapping, data = data, position = position, ...,
      lineend = lineend, linejoin = linejoin, linemitre = linemitre,
      arrow = arrow, arrow.fill = arrow.fill, na.rm = na.rm,
      show.legend = show.legend, inherit.aes = inherit.aes))
  }
  store <- new.env(parent = emptyenv())
  base <- ggplot2::layer(
    geom = GeomPathFast, stat = "identity", data = data, mapping = mapping,
    position = position, show.legend = show.legend, inherit.aes = inherit.aes,
    params = list(lineend = lineend, linejoin = linejoin, linemitre = linemitre,
                  arrow = arrow, arrow.fill = arrow.fill, na.rm = na.rm,
                  ggfast_store = store, ...))
  out <- fast_family_layer(base, "LayerPathFast", path_fast_reduce, "geom_path_fast",
                           n_bins, multiplier)
  out$raster <- raster
  out$ggfast_store <- store
  out
}
