# geom_point_fast() modes drawn at device resolution when the panel is drawn:
#
# * "value": a continuous colour. Per device pixel, a summary (mean, min,
#   max or last) of the colour variable over the points whose position falls
#   in the pixel, mapped through the plot's colour scale at draw time.
# * "ink": size, alpha, shape or stroke set as constants (colour constant or
#   a discrete mapping). Every point is drawn as ragg draws it (polygon with
#   ragg's vertex count, fill and stroke passes) and composited source-over
#   in data order, in floating point.
#
# Both keep the transformed positions (and colour codes / values) of the
# build in the layer's store and rasterise in makeContent(), where the
# panel's exact device-pixel position is known, so the raster cells are the
# device pixels. ggplot2 gets a tiny layer: per panel the rows holding the
# x / y extremes plus the colour values its colour scale has to train on.
# The scale list of the build is kept (C12) to map colours at draw time.

point_ink_aes <- c("size", "alpha", "shape", "stroke")

# Shapes drawn in ink mode: 16 (filled circle, no border), 19 (filled
# circle with border), 20 (small filled circle with border), "." (46).
point_shape_code <- function(shape) {
  if (length(shape) != 1L || is.na(shape)) return(NA_character_)
  if (is.character(shape)) {
    if (identical(shape, ".")) return("dot")
    shape <- tryCatch(ggplot2::translate_shape_string(shape), error = function(e) NA)
    if (is.character(shape) || is.na(shape)) return(NA_character_)
  }
  if (!is.numeric(shape)) return(NA_character_)
  switch(as.character(shape), "16" = "c16", "19" = "c19", "20" = "c20", "46" = "dot",
         NA_character_)
}

# Is a set constant usable in ink mode? (one finite value; alpha may be NA)
point_param_ok <- function(name, v) {
  if (length(v) != 1L) return(FALSE)
  switch(name,
    shape = !is.na(point_shape_code(v)),
    alpha = (is.logical(v) && is.na(v)) || (is.numeric(v) && (is.na(v) || (v >= 0 && v <= 1))),
    size = , stroke = is.numeric(v) && is.finite(v) && v >= 0,
    TRUE)
}

# Which mode a build of geom_point_fast() uses. Returns list(mode, why, cv).
# mode: "count", "colour" (existing count rasters), "value", "ink", or
# "stock" (draw with geom_point(); why says what is not supported).
point_mode <- function(self, m, data, n) {
  set <- names(self$aes_params)
  m <- m[setdiff(names(m), set)]  # set constants win over mappings, as in ggplot2
  mapped <- intersect(names(m), c(point_ink_aes, "fill"))
  if (length(mapped)) {
    return(list(mode = "stock", why = paste0("It does not draw a mapped ",
                                             paste(mapped, collapse = ", "), ".")))
  }
  ink <- intersect(set, point_ink_aes)
  kind <- "none"
  cv <- NULL
  if (!is.null(m$colour) && n > 0L) {
    cv <- eval_mapped(m$colour, data)
    if (length(cv) == 1L) cv <- rep(cv, n)  # ggplot2 recycles a constant mapping
    kind <- if (length(cv) != n) "none" else if (is_discrete_vec(cv)) "discrete" else
      if ((is.double(cv) || is.integer(cv)) && !is.object(cv)) "continuous" else "other"
  }
  if (kind == "other") {
    return(list(mode = "stock", why = paste0("It does not draw a colour of class ",
                                             class(cv)[1], ".")))
  }
  if (length(ink)) {
    bad <- ink[!vapply(ink, function(a) point_param_ok(a, self$aes_params[[a]]), TRUE)]
    if (length(bad)) {
      return(list(mode = "stock", why = paste0("It does not draw this ",
                                               paste(bad, collapse = ", "),
                                               " (shapes 16, 19, 20 and \".\" only).")))
    }
    if (kind == "continuous") {
      return(list(mode = "stock", why = paste0("It does not draw a continuous colour with ",
                                               paste(ink, collapse = ", "), " set.")))
    }
    return(list(mode = "ink", cv = if (kind == "discrete") cv))
  }
  if (kind == "continuous") return(list(mode = "value", cv = cv))
  list(mode = if (kind == "discrete") "colour" else "count", cv = cv)
}

point_fun_codes <- c(mean = 0L, min = 1L, max = 2L, last = 3L)

# Applies a position scale's out-of-bounds function when it has limits, as
# ggplot2 does before drawing (default: censor to NA, so the point is
# dropped).
position_oob <- function(plot, aes, v) {
  sc <- compat_get_scale(plot, aes)
  lim <- compat_scale_limits(sc)
  if (is.null(lim)) return(v)
  as.double(compat_scale_oob(sc, v, range = lim))
}

# Rows present per level (the colour scale trains on these values only).
levels_present <- function(lev) {
  L <- as.integer(lev$L)
  if (is.factor(lev$code)) {
    pres <- tabulate(lev$code, nbins = nlevels(lev$code)) > 0L
    if (lev$na_level > 0L) pres <- c(pres, TRUE)
    return(which(pres))
  }
  seq_len(L)
}

# Build side of "value" and "ink": evaluates positions (and colours), keeps
# them in the store, returns the tiny layer data.
point_draw_reduce <- function(self, data, plot, store, mode) {
  lay <- attr(data, "layout")
  m <- self$computed_mapping
  m <- m[setdiff(names(m), names(self$aes_params))]
  n <- nrow(data)
  if (!compat_draw_ok()) {
    return(list(stock = paste("ggplot2 does not behave as expected:",
                              .ggfast_state$draw_why %||% "draw check failed")))
  }
  if (!compat_coord_is_linear(plot)) {
    return(list(stock = "It does not draw on a non-linear coord."))
  }
  x_raw <- eval_mapped(m$x, data)
  y_raw <- eval_mapped(m$y, data)
  trx <- scale_trans(plot, "x"); try_ <- scale_trans(plot, "y")
  xt <- position_oob(plot, "x", position_values(x_raw, trx, "geom_point_fast()"))
  yt <- position_oob(plot, "y", position_values(y_raw, try_, "geom_point_fast()"))
  fq <- compat_facet_quos(plot)
  pid <- combine_ids(facet_columns(plot, data, fq), n)
  G <- as.integer(pid$n)
  # x and y ranges separately: ggplot2 trains each position scale on every
  # finite value, also in rows whose other position is missing or infinite
  rx <- matrix(range2d_grouped_raw(xt, xt, pid$id, G), nrow = 8L)
  ry <- matrix(range2d_grouped_raw(yt, yt, pid$id, G), nrow = 8L)
  r <- rbind(rx[1:2, , drop = FALSE], ry[3:4, , drop = FALSE],
             rx[5:6, , drop = FALSE], ry[7:8, , drop = FALSE])
  rec <- list(mode = mode$mode, x = xt, y = yt, pid = pid$id, G = G,
              parallel = isTRUE(self$parallel))
  colour <- NULL
  level <- NULL
  if (mode$mode == "value") {
    cv <- mode$cv
    trc <- scale_trans(plot, "colour")
    zt <- as.double(if (is.null(trc)) cv else trc$transform(cv))
    zr <- range2d_grouped_raw(zt, zt, integer(), 1L)
    ext <- as.integer(zr[5:6])
    zvals <- if (ext[1] > 0L) cv[ext] else cv[c(NA_integer_, NA_integer_)]
    colour <- rep(list(zvals), G)
    rec$z <- zt
    rec$zrange <- zr[1:2]
    rec$fun <- self$colour_fun %||% "mean"
    rec$scales <- compat_scales_list(plot)
  } else if (!is.null(mode$cv)) {
    lev <- colour_levels(mode$cv, n)
    if (as.integer(lev$L) > 64L) {
      return(list(stock = "It draws at most 64 colour levels with size or alpha set."))
    }
    present <- levels_present(lev)
    colour <- rep(list(lev$level_values[present]), G)
    level <- rep(list(present), G)
    rec$lev <- lev[c("code", "cmin", "lut", "na_level", "L")]
  }
  out <- tiny_frame_draw(data, r, G, x_raw, y_raw, m, colour, level)
  # build token: lets several built-but-not-drawn plots share one layer
  store$last_draw <- NULL
  store$counter <- (store$counter %||% 0L) + 1L
  token <- store$counter
  store$builds[[as.character(token)]] <- rec
  if (length(store$builds) > 8L) store$builds <- utils::tail(store$builds, 8L)
  # keep the per-row vectors of the two newest builds only
  heavy <- names(store$builds)[vapply(store$builds, function(b) !is.null(b$x), TRUE)]
  for (k in utils::head(heavy, -2L)) {
    store$builds[[k]][c("x", "y", "pid", "z", "lev", "scales")] <- list(NULL)
    store$builds[[k]]$dropped <- TRUE
  }
  if (nrow(out)) out$.ggfast_token <- token
  self$computed_mapping <- if (!is.null(colour)) {
    ggplot2::aes(x = .ggfast_x, y = .ggfast_y, colour = .ggfast_colour,
                 ggfast_level = .ggfast_level, ggfast_panel = .ggfast_panel,
                 ggfast_token = .ggfast_token)
  } else {
    ggplot2::aes(x = .ggfast_x, y = .ggfast_y, ggfast_panel = .ggfast_panel,
                 ggfast_token = .ggfast_token)
  }
  attr(out, "layout") <- lay
  out
}

# Tiny layer data for the draw modes: per panel the rows holding the x / y
# extremes (position scales train on the data range) and one row per colour
# value the colour scale has to see (colour[[g]], with its level ids in
# level[[g]]). Carries the original columns of a representative row so facet
# expressions evaluate.
tiny_frame_draw <- function(data, r, G, x_raw, y_raw, m, colour = NULL, level = NULL) {
  rows <- vector("list", G)
  for (g in seq_len(G)) {
    if (r[5, g] == 0 && r[7, g] == 0) next
    # a panel with finite values in one position only: that row stands in
    # for the other (its non-finite value trains nothing)
    if (r[5, g] == 0) r[5:6, g] <- r[7, g]
    if (r[7, g] == 0) r[7:8, g] <- r[5, g]
    cg <- colour[[g]]
    k <- max(2L, length(cg))
    sm <- data[rep.int(as.integer(r[5, g]), k), , drop = FALSE]
    ix <- c(r[5, g], r[6, g], rep.int(r[5, g], k - 2L))
    iy <- c(r[7, g], r[8, g], rep.int(r[7, g], k - 2L))
    sm$.ggfast_x <- x_raw[ix]
    sm$.ggfast_y <- y_raw[iy]
    if (!is.null(cg)) {
      pick <- c(seq_along(cg), rep.int(1L, k - length(cg)))
      sm$.ggfast_colour <- cg[pick]
      sm$.ggfast_level <- if (is.null(level)) NA_integer_ else level[[g]][pick]
    }
    sm$.ggfast_panel <- g
    rows[[g]] <- sm
  }
  rows <- Filter(Negate(is.null), rows)
  out <- if (length(rows)) vctrs::vec_rbind(!!!rows) else data[0, , drop = FALSE]
  if (nrow(out)) {
    out$.ggfast_x <- with_label(out$.ggfast_x, rlang::as_label(m$x))
    out$.ggfast_y <- with_label(out$.ggfast_y, rlang::as_label(m$y))
    if (!is.null(out$.ggfast_colour)) {
      out$.ggfast_colour <- with_label(out$.ggfast_colour, rlang::as_label(m$colour))
    }
  }
  out
}

# Affine map from transformed data to panel npc, from the coord's own
# transform at three points of the panel's data (handles coord_flip()).
npc_affine <- function(data, panel_params, coord) {
  x0 <- min(data$x, na.rm = TRUE); x1 <- max(data$x, na.rm = TRUE)
  y0 <- min(data$y, na.rm = TRUE); y1 <- max(data$y, na.rm = TRUE)
  if (!is.finite(x0)) { x0 <- 0; x1 <- 1 }
  if (!is.finite(y0)) { y0 <- 0; y1 <- 1 }
  if (x1 <= x0) x1 <- x0 + max(1, abs(x0))
  if (y1 <= y0) y1 <- y0 + max(1, abs(y0))
  p <- coord$transform(data.frame(x = c(x0, x1, x0), y = c(y0, y0, y1)), panel_params)
  ax <- (p$x[2] - p$x[1]) / (x1 - x0); ay <- (p$x[3] - p$x[1]) / (y1 - y0)
  bx <- (p$y[2] - p$y[1]) / (x1 - x0); by <- (p$y[3] - p$y[1]) / (y1 - y0)
  c(p$x[1] - ax * x0 - ay * y0, ax, ay, p$y[1] - bx * x0 - by * y0, bx, by)
}

# Draw side: one gTree per panel, rasterised in makeContent().
point_draw_panel <- function(st, data, panel_params, coord, store) {
  g <- data$ggfast_panel[1]
  aff <- npc_affine(data, panel_params, coord)
  x <- list(st = st, panel = g, aff = aff, store = store)
  if (st$mode == "ink") {
    d1 <- data[1, , drop = FALSE]
    shape <- point_shape_code(d1$shape)
    size <- d1$size; stroke <- d1$stroke
    ok <- !is.na(shape) && is.numeric(size) && is.finite(size) && size >= 0 &&
      is.numeric(stroke) && is.finite(stroke) && stroke >= 0
    if (!ok) {
      inform_once("point_ink_theme", paste(
        "geom_point_fast() drew a panel with geom_point(): the point shape, size or",
        "stroke from the theme is not one it draws (shapes 16, 19, 20 and \".\")."))
      return(point_stock_grob(st, data, panel_params, coord))
    }
    # colour per level (data rows carry one level each; single colour: row 1)
    lv <- data$ggfast_level
    nl <- if (is.null(lv) || all(is.na(lv))) 1L else as.integer(st$lev$L)
    rgba <- matrix(0, 4L, nl)
    keep <- if (nl == 1L) 1L else which(!duplicated(lv) & !is.na(lv))
    cols <- ggplot2::alpha(data$colour[keep], data$alpha[keep])
    m8 <- grDevices::col2rgb(cols, alpha = TRUE) / 255
    rgba[, if (nl == 1L) 1L else lv[keep]] <- m8
    x$rgba <- as.double(rgba)
    x$shape <- shape
    x$fontsize <- size * ggplot2::.pt + stroke * ggplot2::.stroke / 2
    x$lwd <- stroke * ggplot2::.stroke / 2
  }
  grid::gTree(x = x, name = "ggfast_point_fast", cl = "ggfast_point_draw")
}

# Stock geom_point() drawing of one panel from the kept rows (used when the
# theme's shape / size / stroke cannot be drawn in ink mode).
point_stock_grob <- function(st, data, panel_params, coord) {
  if (is.null(st$x)) return(grid::nullGrob())
  g <- data$ggfast_panel[1]
  idx <- if (length(st$pid)) which(st$pid == g) else seq_along(st$x)
  d1 <- data[rep(1L, length(idx)), setdiff(names(data), c("x", "y")), drop = FALSE]
  d1$x <- st$x[idx]; d1$y <- st$y[idx]
  if (!is.null(st$lev)) {
    lvl <- row_levels(st$lev, idx)
    tab <- rep(NA_character_, st$lev$L)
    ok <- !is.na(data$ggfast_level)
    tab[data$ggfast_level[ok]] <- data$colour[ok]
    d1$colour <- tab[lvl]
  }
  ggplot2::GeomPoint$draw_panel(d1, panel_params, coord)
}

# Level index (1..L, NA = not drawn) of the given rows.
row_levels <- function(lev, idx) {
  code <- unclass(lev$code)[idx]
  out <- lev$lut[code - lev$cmin + 1L]
  out[is.na(code)] <- if (lev$na_level > 0L) lev$na_level else NA_integer_
  out[!is.na(out) & out == 0L] <- NA_integer_
  out
}

# Packed nativeRaster ints for colour strings (hex in Rust, names via R).
colours_native <- function(cols) {
  out <- hex_colours_native_raw(as.character(cols))
  bad <- is.na(out)
  if (any(bad)) out[bad] <- colours_to_native(cols[bad])
  out
}

#' @export
makeContent.ggfast_point_draw <- function(x) {
  a <- x$x
  st <- a$st
  if (is.null(st$x)) {
    inform_once("point_draw_dropped", paste(
      "geom_point_fast() keeps the data of its two most recent builds only;",
      "build the plot again to draw it."))
    return(grid::setChildren(x, grid::gList()))
  }
  px <- grDevices::dev.size("px")
  dpi <- px / grDevices::dev.size("in")
  ll <- grid::deviceLoc(grid::unit(0, "npc"), grid::unit(0, "npc"), valueOnly = TRUE)
  ur <- grid::deviceLoc(grid::unit(1, "npc"), grid::unit(1, "npc"), valueOnly = TRUE)
  # panel edges in device pixels (v down from the top of the device)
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
  g <- as.integer(a$panel)
  nr <- if (st$mode == "value") {
    point_value_native(st, g, map, w, h)
  } else {
    point_ink_native(st, a, g, map, w, h, c(px0, py0), dpi[1])
  }
  if (is.null(nr)) return(grid::setChildren(x, grid::gList()))
  nr <- structure(nr, dim = c(h, w), class = "nativeRaster", channels = 4L)
  rg <- grid::rasterGrob(nr,
    x = grid::unit(px0 / dpi[1] - ll$x, "inches"),
    y = grid::unit((px[2] - py0 - h) / dpi[2] - ll$y, "inches"),
    width = grid::unit(w / dpi[1], "inches"), height = grid::unit(h / dpi[2], "inches"),
    just = c("left", "bottom"), interpolate = FALSE, name = "ggfast_point_fast")
  store <- a$store
  if (is.environment(store)) {
    if (is.null(store$last_draw)) store$last_draw <- list()
    store$last_draw[[as.character(g)]] <- data.frame(
      panel = g, raster_px_w = w, raster_px_h = h, cells_w = w, cells_h = h)
    store$last_raster[[as.character(g)]] <- nr
    # device pixels the image covers (1-based rows and columns, top left
    # first), for tests: the layer draws nothing outside them
    store$last_raster_box[[as.character(g)]] <- c(rows = py0 + c(1, h), cols = px0 + c(1, w))
  }
  grid::setChildren(x, grid::gList(rg))
}

point_value_native <- function(st, g, map, w, h) {
  sc <- compat_list_scale(st$scales, "colour")
  if (is.null(sc)) return(NULL)
  z <- st$z
  lim <- compat_scale_get_limits(sc)
  zr <- st$zrange
  # ggplot2 applies the scale's oob to every value before the palette:
  # needed here when a value lies outside the limits or is infinite
  if (is.numeric(lim) && length(lim) == 2L &&
      (any(is.finite(zr) & (zr < min(lim) | zr > max(lim))) || any(is.infinite(z)))) {
    z <- as.double(compat_scale_oob(sc, z, range = lim))
  }
  na_val <- compat_scale_na_value(sc)
  skip <- length(na_val) == 1L && is.na(na_val)
  res <- bin_value_raw(st$x, st$y, st$pid, g, z, map, w, h,
                       point_fun_codes[[st$fun]], skip, isTRUE(st$parallel))
  nz <- res$count > 0L
  out <- integer(w * h)
  if (any(nz)) out[nz] <- colours_native(compat_scale_map(sc, res$value[nz]))
  out
}

point_ink_native <- function(st, a, g, map, w, h, origin, dpi) {
  lev <- st$lev
  code <- if (is.null(lev)) integer() else lev$code
  rgba <- a$rgba
  if (is.null(lev)) rgba <- rgba[1:4]
  shape <- a$shape
  r <- switch(shape, c16 = , c19 = 0.375, c20 = 0.25, 0) * a$fontsize / 72 * dpi
  lw <- if (shape %in% c("c19", "c20")) a$lwd * dpi / 96 else 0
  dot <- max(0.5, 0.005 * dpi)
  stamp_points_raw(st$x, st$y, st$pid, g, code,
                   if (is.null(lev)) 0L else as.integer(lev$cmin),
                   if (is.null(lev)) integer() else as.integer(lev$lut),
                   if (is.null(lev)) 0L else as.integer(lev$na_level),
                   rgba, map, w, h, as.double(origin),
                   if (shape == "dot") 1L else 0L, r, lw, dot, isTRUE(st$parallel))
}
