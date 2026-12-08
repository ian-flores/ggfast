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

# Aesthetics that can be mapped in ink mode, and the kinds of values each
# accepts ("d" discrete, "n" plain numbers).
point_per_aes <- list(size = c("d", "n"), alpha = c("d", "n"), shape = "d",
                      stroke = "n", fill = c("d", "n"))

# The pch R draws for a shape value (0 to 25, or 46 for "."), NA_integer_
# for anything else (other characters, which R draws as text, and NA).
# Vectorised; names as in ggplot2::translate_shape_string().
point_pch <- function(shape) {
  if (!length(shape)) return(integer())
  if (is.factor(shape)) shape <- as.character(shape)
  if (is.character(shape)) {
    out <- rep(NA_integer_, length(shape))
    dot <- !is.na(shape) & shape == "."
    out[dot] <- 46L
    one <- !is.na(shape) & nchar(shape) == 1L & !dot
    named <- !is.na(shape) & !dot & !one
    if (any(named)) {
      u <- unique(shape[named])
      tr <- vapply(u, function(s) {
        v <- tryCatch(ggplot2::translate_shape_string(s), error = function(e) NA)
        if (is.numeric(v) && length(v) == 1L) as.integer(v) else NA_integer_
      }, 0L)
      out[named] <- tr[match(shape[named], u)]
    }
    return(out)
  }
  if (!is.numeric(shape)) return(rep(NA_integer_, length(shape)))
  ok <- !is.na(shape) & shape == round(shape) & ((shape >= 0 & shape <= 25) | shape == 46)
  out <- rep(NA_integer_, length(shape))
  out[ok] <- as.integer(shape[ok])
  out
}

# Shapes drawn by the disc kernel (footprint tables): 16 (filled circle,
# no border), 19 (filled circle with border), 20 (small filled circle with
# border), "." (46). Every other pch is drawn by the shape kernel.
point_shape_code <- function(shape) {
  if (length(shape) != 1L) return(NA_character_)
  switch(as.character(point_pch(shape)), "16" = "c16", "19" = "c19", "20" = "c20",
         "46" = "dot", NA_character_)
}

# Is a set constant usable in ink mode? (one finite value; alpha may be NA)
point_param_ok <- function(name, v) {
  if (length(v) != 1L) return(FALSE)
  switch(name,
    shape = !is.na(point_pch(v)),
    alpha = (is.logical(v) && is.na(v)) || (is.numeric(v) && (is.na(v) || (v >= 0 && v <= 1))),
    size = , stroke = is.numeric(v) && is.finite(v) && v >= 0,
    TRUE)
}

# Which mode a build of geom_point_fast() uses. Returns list(mode, why, cv,
# ckind, per). mode: "count", "colour" (existing count rasters), "value",
# "ink", or "stock" (draw with geom_point(); why says what is not
# supported). ckind: the kind of the colour mapping ("none", "discrete",
# "continuous"); per: the values of a mapped size and / or alpha.
point_mode <- function(self, m, data, n) {
  set <- names(self$aes_params)
  m <- m[setdiff(names(m), set)]  # set constants win over mappings, as in ggplot2
  # a mapped size, alpha, shape, stroke or fill: discrete or plain numbers
  # (see point_per_aes)
  per <- list()
  for (a in intersect(names(point_per_aes), names(m))) {
    v <- eval_mapped(m[[a]], data)
    if (length(v) == 1L) v <- rep(v, n)
    kinds <- point_per_aes[[a]]
    ok <- length(v) == n &&
      (("d" %in% kinds && is_discrete_vec(v)) ||
         ("n" %in% kinds && (is.double(v) || is.integer(v)) && !is.object(v)))
    if (!ok) {
      what <- if (length(v) == n && is_discrete_vec(v)) "that is discrete" else
        if ("d" %in% kinds && !"n" %in% kinds) "that is numeric" else
          paste("of class", class(v)[1])
      return(list(mode = "stock", why = paste0("It does not draw a mapped ", a, " ",
                                               what, ".")))
    }
    per[[a]] <- v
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
                                               " (shapes 0 to 25 and \".\" only).")))
    }
  }
  if (length(ink) || length(per)) {
    return(list(mode = "ink", cv = if (kind != "none") cv, ckind = kind, per = per))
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
  extra <- list()
  if (mode$mode == "value" || identical(mode$ckind, "continuous")) {
    cv <- mode$cv
    con <- point_continuous(plot, "colour", cv)
    colour <- rep(list(con$vals), G)
    if (mode$mode == "value") {
      rec$z <- con$vt
      rec$zrange <- con$range
      rec$fun <- self$colour_fun %||% "mean"
    } else {
      rec$cz <- con$vt
    }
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
  # mapped size / alpha: the values their scales train on go into the tiny
  # layer; the rows' values (transformed, or level codes) are kept to be
  # mapped through the trained scales at draw time
  for (a in names(mode$per)) {
    v <- mode$per[[a]]
    if (is_discrete_vec(v)) {
      lev <- colour_levels(v, n)
      if (as.integer(lev$L) > 64L) {
        return(list(stock = paste0("It draws a mapped ", a, " with at most 64 levels.")))
      }
      present <- levels_present(lev)
      extra[[a]] <- list(vals = lev$level_values[present], ids = present)
      rec$per[[a]] <- list(lev = lev[c("code", "cmin", "lut", "na_level", "L")])
    } else {
      con <- point_continuous(plot, a, v)
      extra[[a]] <- list(vals = con$vals, ids = NULL)
      rec$per[[a]] <- list(vt = con$vt)
      rec$scales <- compat_scales_list(plot)
    }
  }
  out <- tiny_frame_draw(data, r, G, x_raw, y_raw, m, colour, level, extra)
  # build token: lets several built-but-not-drawn plots share one layer
  store$last_draw <- NULL
  store$counter <- (store$counter %||% 0L) + 1L
  token <- store$counter
  store$builds[[as.character(token)]] <- rec
  if (length(store$builds) > 8L) store$builds <- utils::tail(store$builds, 8L)
  # keep the per-row vectors of the two newest builds only
  heavy <- names(store$builds)[vapply(store$builds, function(b) !is.null(b$x), TRUE)]
  for (k in utils::head(heavy, -2L)) {
    store$builds[[k]][c("x", "y", "pid", "z", "cz", "lev", "per", "scales")] <- list(NULL)
    store$builds[[k]]$dropped <- TRUE
  }
  # per-row values mapped at draw time, kept for the builds that keep rows
  store$mapped <- store$mapped[intersect(names(store$mapped), utils::tail(heavy, 2L))]
  if (nrow(out)) out$.ggfast_token <- token
  cols <- c(x = ".ggfast_x", y = ".ggfast_y", ggfast_panel = ".ggfast_panel",
            ggfast_token = ".ggfast_token")
  if (!is.null(colour)) cols <- c(cols, colour = ".ggfast_colour", ggfast_level = ".ggfast_level")
  for (a in names(extra)) {
    cols[c(a, paste0("ggfast_", a, "_level"))] <- paste0(".ggfast_", c(a, paste0(a, "_level")))
  }
  self$computed_mapping <- ggplot2::aes(!!!rlang::syms(cols))
  attr(out, "layout") <- lay
  out
}

# A continuous colour, size or alpha mapping: values transformed by the
# plot's scale for that aesthetic (if it has a transformation), and the two
# rows holding the extremes of the transformed values (what the scale trains
# on; missing values when none is finite).
point_continuous <- function(plot, aes, v) {
  tr <- scale_trans(plot, aes)
  vt <- as.double(if (is.null(tr)) v else tr$transform(v))
  zr <- range2d_grouped_raw(vt, vt, integer(), 1L)
  ext <- as.integer(zr[5:6])
  vals <- if (ext[1] > 0L) v[ext] else v[c(NA_integer_, NA_integer_)]
  list(vt = vt, range = zr[1:2], vals = vals)
}

# Tiny layer data for the draw modes: per panel the rows holding the x / y
# extremes (position scales train on the data range) and one row per colour
# value the colour scale has to see (colour[[g]], with its level ids in
# level[[g]]). extra: per mapped size / alpha, list(vals, ids) of the values
# its scale trains on (ids: level ids, NULL when continuous), the same in
# every panel. Carries the original columns of a representative row so facet
# expressions evaluate.
tiny_frame_draw <- function(data, r, G, x_raw, y_raw, m, colour = NULL, level = NULL,
                            extra = list()) {
  rows <- vector("list", G)
  for (g in seq_len(G)) {
    if (r[5, g] == 0 && r[7, g] == 0) next
    # a panel with finite values in one position only: that row stands in
    # for the other (its non-finite value trains nothing)
    if (r[5, g] == 0) r[5:6, g] <- r[7, g]
    if (r[7, g] == 0) r[7:8, g] <- r[5, g]
    cg <- colour[[g]]
    k <- max(2L, length(cg), vapply(extra, function(e) length(e$vals), 0L))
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
    for (a in names(extra)) {
      e <- extra[[a]]
      pick <- c(seq_along(e$vals), rep.int(1L, k - length(e$vals)))
      sm[[paste0(".ggfast_", a)]] <- e$vals[pick]
      sm[[paste0(".ggfast_", a, "_level")]] <- if (is.null(e$ids)) NA_integer_ else e$ids[pick]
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
    for (a in names(extra)) {
      nm <- paste0(".ggfast_", a)
      out[[nm]] <- with_label(out[[nm]], rlang::as_label(m[[a]]))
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
  # a non-linear coord: the rows' panel npc positions come from the coord's
  # transform() when the panel is drawn (point_draw_xy()); the map from npc
  # to the panel is the identity
  nonlin <- !compat_guard("Coord$is_linear()", isTRUE(coord$is_linear()))
  aff <- if (nonlin) c(0, 1, 0, 0, 0, 1) else npc_affine(data, panel_params, coord)
  x <- list(st = st, panel = g, aff = aff, store = store,
            npc = if (nonlin) list(coord = coord, pp = panel_params))
  if (st$mode == "ink") {
    d1 <- data[1, , drop = FALSE]
    size_mapped <- !is.null(st$per$size)
    alpha_mapped <- !is.null(st$per$alpha)
    stroke_mapped <- !is.null(st$per$stroke)
    x$token <- data$ggfast_token[1]
    # per-level values of a discrete mapped aesthetic (as mapped in the
    # tiny rows; the same in every panel)
    for (aa in names(st$per)) {
      id <- data[[paste0("ggfast_", aa, "_level")]]
      if (is.null(st$per[[aa]]$lev) || is.null(id)) next
      tab <- rep(data[[aa]][NA_integer_], st$per[[aa]]$lev$L)
      k <- !is.na(id)
      tab[id[k]] <- data[[aa]][k]
      x[[paste0(aa, "_tab")]] <- tab
    }
    stroke <- d1$stroke; size <- d1$size
    ok_num <- function(v) is.numeric(v) && length(v) == 1L && is.finite(v) && v >= 0
    shape <- point_shape_code(d1$shape)
    # the disc kernel: a constant 16, 19, 20 or "." and no mapped shape,
    # stroke or fill; every other shape goes to the shape kernel
    x$kernel <- if (!is.na(shape) && !any(c("shape", "stroke", "fill") %in% names(st$per))) {
      "disc"
    } else {
      "shape"
    }
    if (x$kernel == "shape") {
      if (!is.null(st$per$shape)) {
        # mapped shape: every level the scale maps to a value must be a
        # shape the kernel draws (NA: those rows are not drawn)
        pt <- point_pch(x$shape_tab)
        bad <- !is.na(x$shape_tab) & is.na(pt)
        x$pch_tab <- pt
        ok_shape <- !any(bad)
      } else {
        x$pch0 <- point_pch(d1$shape)
        ok_shape <- length(x$pch0) == 1L && !is.na(x$pch0)
      }
    } else {
      ok_shape <- TRUE
    }
    ok <- ok_shape && (stroke_mapped || ok_num(stroke)) && (size_mapped || ok_num(size))
    if (!ok) {
      inform_once("point_ink_theme", paste(
        "geom_point_fast() drew a panel with geom_point(): a point shape, size or",
        "stroke from the theme or a shape scale is not one it draws (shapes 0 to",
        "25 and \".\")."))
      return(point_stock_grob(st, x, data, panel_params, coord))
    }
    # colour per level (data rows carry one level each; single colour: row 1);
    # a mapped alpha is applied per row instead
    lv <- data$ggfast_level
    nl <- if (is.null(lv) || all(is.na(lv))) 1L else as.integer(st$lev$L)
    rgba <- matrix(0, 4L, nl)
    keep <- if (nl == 1L) 1L else which(!duplicated(lv) & !is.na(lv))
    cols <- ggplot2::alpha(data$colour[keep], if (alpha_mapped) NA else data$alpha[keep])
    m8 <- grDevices::col2rgb(cols, alpha = TRUE) / 255
    if (x$kernel == "shape") m8[, is.na(cols)] <- NaN  # no colour, also with a mapped alpha
    rgba[, if (nl == 1L) 1L else lv[keep]] <- m8
    x$rgba <- as.double(rgba)
    x$alpha <- if (alpha_mapped) NA else d1$alpha
    x$shape <- shape
    x$stroke_pt <- if (!stroke_mapped) stroke * ggplot2::.stroke / 2
    x$fontsize <- if (!size_mapped && !stroke_mapped) size * ggplot2::.pt + x$stroke_pt
    x$lwd <- x$stroke_pt
    x$size <- if (!size_mapped) size
    if (x$kernel == "shape" && is.null(st$per$fill)) {
      # a constant fill (NA unless set): with a set alpha as ggplot2 applies it
      x$fill0 <- ggplot2::alpha(d1$fill, if (alpha_mapped) NA else d1$alpha)
    }
    if (!is.null(x$fill_tab) && !alpha_mapped) {
      x$fill_tab <- ggplot2::alpha(x$fill_tab, d1$alpha)
    }
  }
  grid::gTree(x = x, name = "ggfast_point_fast", cl = "ggfast_point_draw")
}

# Stock geom_point() drawing of one panel from the kept rows (used when the
# theme's or a scale's shape / size / stroke cannot be drawn in ink mode).
point_stock_grob <- function(st, a, data, panel_params, coord) {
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
  rows <- point_rows(st, a)
  if (!is.null(rows$colid)) {
    id <- rows$colid[idx]
    d1$colour <- rows$pal[ifelse(id > 0L, id, NA_integer_)]
  }
  for (aa in names(st$per)) {
    p <- st$per[[aa]]
    d1[[aa]] <- if (aa %in% c("shape", "fill") && !is.null(p$lev)) {
      a[[paste0(aa, "_tab")]][row_levels(p$lev, idx)]
    } else if (aa == "fill") {
      id <- rows$fillid[idx]
      rows$fillpal[ifelse(id > 0L, id, NA_integer_)]
    } else {
      rows[[aa]][idx]
    }
  }
  ggplot2::GeomPoint$draw_panel(d1, panel_params, coord)
}

# Distinct colours of a colour vector and each element's 1-based index
# into them (0 = missing colour, not drawn).
colour_ids <- function(cols) {
  u <- unique(cols)
  id <- match(cols, u)
  miss <- which(is.na(u))
  if (length(miss)) id[id == miss] <- 0L
  list(id = id, pal = u)
}

# Per-row values of an ink build, mapped through the trained scales once
# per build (cached in the layer's store): colid / pal (a continuous
# colour: 1-based index into pal, the distinct colours; 0 = missing
# colour, not drawn), fillid / fillpal (a continuous fill, the same way),
# size, alpha and stroke (doubles) when mapped, pch (integer, NA = not
# drawn) for a mapped shape. Continuous values go through the scale's map()
# (its oob, limits and na.value apply as for geom_point()); a stroke has no
# scale and is used as it is. Discrete ones use the level values the tiny
# rows were mapped to (a discrete fill: fillid is the row's level, the
# palette the levels' colours).
point_rows <- function(st, a) {
  store <- a$store
  key <- as.character(a$token)
  if (is.environment(store) && !is.null(store$mapped[[key]])) return(store$mapped[[key]])
  out <- list()
  if (!is.null(st$cz)) {
    ci <- colour_ids(compat_scale_map(compat_list_scale(st$scales, "colour"), st$cz))
    out$colid <- ci$id
    out$pal <- ci$pal
  }
  all_rows <- seq_along(st$x)
  for (aa in names(st$per)) {
    p <- st$per[[aa]]
    if (aa == "fill") {
      if (!is.null(p$vt)) {
        ci <- colour_ids(compat_scale_map(compat_list_scale(st$scales, "fill"), p$vt))
        out$fillid <- ci$id
        out$fillpal <- ci$pal
      } else {
        id <- row_levels(p$lev, all_rows)
        id[is.na(id)] <- 0L
        out$fillid <- id
      }
      next
    }
    if (aa == "shape") {
      out$pch <- point_pch(a$shape_tab)[row_levels(p$lev, all_rows)]
      next
    }
    out[[aa]] <- if (!is.null(p$vt)) {
      sc <- if (!is.null(st$scales)) compat_list_scale(st$scales, aa)
      as.double(if (is.null(sc)) p$vt else compat_scale_map(sc, p$vt))
    } else {
      as.double(a[[paste0(aa, "_tab")]][row_levels(p$lev, all_rows)])
    }
  }
  if (is.environment(store)) {
    if (is.null(store$mapped)) store$mapped <- list()
    store$mapped[[key]] <- out
  }
  out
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
  if (!is.null(a$npc)) {
    st <- point_draw_xy(st, g, a$npc)
    if (is.null(st)) return(grid::setChildren(x, grid::gList()))
  }
  nr <- if (st$mode == "value") {
    point_value_native(st, g, map, w, h)
  } else if (identical(a$kernel, "shape")) {
    point_shape_native(st, a, g, map, w, h, c(px0, py0), dpi[1])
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
  rows <- point_rows(st, a)
  rgba <- a$rgba
  if (is.null(lev)) rgba <- rgba[1:4]
  colid <- integer()
  if (!is.null(rows$colid)) {
    # a continuous colour: one colour per distinct mapped value
    pal <- if (is.na(a$alpha)) rows$pal else ggplot2::alpha(rows$pal, a$alpha)
    rgba <- as.double(grDevices::col2rgb(pal, alpha = TRUE) / 255)
    colid <- rows$colid
    code <- integer()
  }
  shape <- a$shape
  fac <- switch(shape, c16 = , c19 = 0.375, c20 = 0.25, 0)
  rad <- double()
  r <- 0
  if (!is.null(rows$size)) {
    if (shape != "dot") rad <- fac * (rows$size * ggplot2::.pt + a$stroke_pt) / 72 * dpi
  } else {
    r <- fac * a$fontsize / 72 * dpi
  }
  lw <- if (shape %in% c("c19", "c20")) a$lwd * dpi / 96 else 0
  dot <- max(0.5, 0.005 * dpi)
  stamp_points_raw(st$x, st$y, st$pid, g, code,
                   if (is.null(lev)) 0L else as.integer(lev$cmin),
                   if (is.null(lev)) integer() else as.integer(lev$lut),
                   if (is.null(lev)) 0L else as.integer(lev$na_level),
                   rgba, map, w, h, as.double(origin),
                   if (shape == "dot") 1L else 0L, r, lw, dot,
                   colid, if (is.null(rows$alpha)) double() else rows$alpha, rad,
                   isTRUE(st$parallel))
}

# Colours as 4 x n straight RGBA values 0-1; a missing colour is NaN (never
# drawn, also when a mapped alpha replaces the alpha).
rgba_values <- function(cols) {
  m <- grDevices::col2rgb(cols, alpha = TRUE) / 255
  m[, is.na(cols)] <- NaN
  as.double(m)
}

# The shape kernel: every pch 0 to 25 and ".", with per-row shape, size,
# stroke, colour, fill and alpha.
point_shape_native <- function(st, a, g, map, w, h, origin, dpi) {
  rows <- point_rows(st, a)
  n <- length(st$x)
  # colours: one palette, colour entries first, then fill entries
  cid <- integer()
  if (!is.null(rows$colid)) {
    pal <- if (is.na(a$alpha)) rows$pal else ggplot2::alpha(rows$pal, a$alpha)
    cpal <- rgba_values(pal)
    cid <- rows$colid
  } else if (!is.null(st$lev)) {
    cpal <- a$rgba
    cid <- row_levels(st$lev, seq_len(n))
    cid[is.na(cid)] <- 0L
  } else {
    cpal <- a$rgba[1:4]
  }
  nc <- as.integer(length(cpal) / 4)
  fid <- integer()
  if (!is.null(rows$fillid)) {
    fp <- if (!is.null(rows$fillpal)) {
      if (is.na(a$alpha)) rows$fillpal else ggplot2::alpha(rows$fillpal, a$alpha)
    } else {
      a$fill_tab
    }
    fpal <- rgba_values(fp)
    fid <- rows$fillid
    k <- fid > 0L
    fid[k] <- fid[k] + nc
    fid0 <- 0L
  } else {
    fpal <- rgba_values(a$fill0)
    fid0 <- nc + 1L
  }
  # symbol size (font size) and line width in device pixels
  sz <- rows$size %||% a$size
  stp <- if (!is.null(rows$stroke)) {
    s <- rows$stroke
    s[is.na(s)] <- 0  # as geom_point(): a missing stroke draws no border
    s * ggplot2::.stroke / 2
  } else {
    a$stroke_pt
  }
  fs <- (sz * ggplot2::.pt + stp) / 72 * dpi
  lw <- stp * dpi / 96
  one <- function(v) if (length(v) == 1L) v else 0
  many <- function(v) if (length(v) == 1L) double() else as.double(v)
  stamp_shapes_raw(st$x, st$y, st$pid, g, map, w, h, as.double(origin),
                   if (is.null(rows$pch)) integer() else rows$pch,
                   if (is.null(rows$pch)) as.integer(a$pch0) else 0L,
                   many(fs), as.double(one(fs)), many(lw), as.double(one(lw)),
                   cid, 1L, fid, as.integer(fid0), c(cpal, fpal),
                   if (is.null(rows$alpha)) double() else rows$alpha,
                   max(0.5, 0.005 * dpi), isTRUE(st$parallel))
}

# A build record whose x / y are the panel npc positions of panel g's rows
# (other rows NaN, so no kernel draws them), through a non-linear coord's
# transform() with the panel's parameters. NULL if the transform fails
# (with a message: the panel is drawn without the layer).
point_draw_xy <- function(st, g, npc) {
  n <- length(st$x)
  idx <- if (length(st$pid)) which(st$pid == g) else seq_len(n)
  pos <- tryCatch(point_npc(npc$coord, npc$pp, st$x[idx], st$y[idx]), error = function(e) {
    inform_once("point_npc_failed", paste(
      "geom_point_fast() did not draw a panel: the coord's transform() failed:",
      conditionMessage(e)))
    NULL
  })
  if (is.null(pos)) return(NULL)
  x <- rep(NaN, n); y <- rep(NaN, n)
  x[idx] <- pos$x; y[idx] <- pos$y
  st$x <- x; st$y <- y
  st
}

