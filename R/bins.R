# Binned layers: geom_histogram_fast(), geom_bin_2d_fast(), geom_hex_fast().
#
# Two parts, both exact:
#
# 1. A stat for each layer (a ggproto child of StatBin, StatBin2d or
#    StatBinhex with the same class, so messages and warnings name the stock
#    stat). Its compute_group() computes the bins with R code that mirrors
#    ggplot2 4.0 (and hexbin 1.28 for hexagons), assigns rows to bins in Rust
#    and returns the same columns as the stock stat. ggplot2's own
#    compute_group() is run on the scale range (two rows) for every group,
#    so the breaks are checked against ggplot2's at each build; if they
#    differ, or a case is not supported, the stock compute_group() bins the
#    group (see bins_stock_group()).
#
# 2. A setup_layer() that shrinks the layer data before ggplot2 sees it
#    (as the line layers do), so ggplot2 does not evaluate, transform, map
#    and split millions of rows only to have the stat count them. The data
#    is cut into "cells" (one per combination of discrete aesthetics, group
#    and facet values) and replaced by a few stand-in rows per cell: the
#    rows holding the cell's lowest and highest binned values (so every
#    scale is trained to the same range and the same levels), every row with
#    a missing or infinite binned value (so ggplot2 removes and reports the
#    same rows), and the first row whose weight differs (so ggplot2 warns
#    about the same dropped aesthetics). The transformed binned values of all
#    rows are kept in an environment passed to the stat as a parameter; the
#    stand-in rows carry their cell id in a hidden aesthetic (ggfast_cell),
#    and the stat bins the stored values of the cells in each group.
#    Before that, the stat checks that every stand-in row reached it with
#    the value the reduction computed for it (bins_verify()).
#
# The parts of ggplot2 this relies on are listed as contracts C10 and C11 in
# compat-ggplot2.R.

# ---------------------------------------------------------------------------
# Mirrors of ggplot2 4.0 internals (compute_bins() and helpers, bin_out(),
# inner_runs(), hexBinSummarise()) and of scales::zero_range(). Checked
# against ggplot2 once per session (bins_probe()) and, for the breaks, at
# every build (bins_check_breaks()).
# ---------------------------------------------------------------------------

bins_zero_range <- function(x, tol = 1000 * .Machine$double.eps) {
  if (length(x) == 1) return(TRUE)
  if (length(x) != 2) cli::cli_abort("{.arg x} must be length 1 or 2")
  if (anyNA(x)) return(NA)
  if (x[1] == x[2]) return(TRUE)
  if (any(is.infinite(x))) return(FALSE)
  x <- as.numeric(unclass(x))
  m <- min(abs(x))
  if (m == 0) return(FALSE)
  abs((x[1] - x[2]) / m) < tol
}

bins_allow_lambda <- function(x) {
  if (rlang::is_formula(x, lhs = FALSE) && !inherits(x, "call")) rlang::as_function(x) else x
}

# ggplot2's bins(): sorted breaks, the fuzzy breaks used by cut(), side.
bins_object <- function(breaks, closed = "right", fuzz = NULL) {
  closed <- rlang::arg_match0(closed, c("right", "left"))
  breaks <- sort(breaks)
  fuzz <- fuzz %||% 1e-08 * stats::median(diff(breaks[is.finite(breaks)]))
  if (!is.finite(fuzz)) fuzz <- .Machine$double.eps * 1000
  fuzzes <- if (closed == "right") {
    c(-fuzz, rep.int(fuzz, length(breaks) - 1))
  } else {
    c(rep.int(-fuzz, length(breaks) - 1), fuzz)
  }
  list(breaks = breaks, fuzzy = breaks + fuzzes, right_closed = closed == "right")
}

bins_breaks_width <- function(x_range, width = NULL, center = NULL, boundary = NULL,
                              closed = c("right", "left")) {
  if (is.null(boundary)) {
    boundary <- if (is.null(center)) width / 2 else center - width / 2
  }
  shift <- floor((x_range[1] - boundary) / width)
  origin <- boundary + shift * width
  max_x <- x_range[2] + (1 - 1e-08) * width
  if (isTRUE((max_x - origin) / width > 1e+06)) {
    cli::cli_abort(c("The number of histogram bins must be less than 1,000,000.",
                     i = "Did you make {.arg binwidth} too small?"))
  }
  breaks <- seq(origin, max_x, width)
  if (length(breaks) == 1) breaks <- c(breaks, breaks + width)
  bins_object(breaks, closed)
}

bins_breaks_bins <- function(x_range, bins = 30, center = NULL, boundary = NULL,
                             closed = c("right", "left")) {
  if (bins_zero_range(x_range)) {
    width <- 0.1
  } else if (bins == 1) {
    width <- diff(x_range)
    boundary <- x_range[1]
    center <- NULL
  } else {
    width <- (x_range[2] - x_range[1]) / (bins - 1)
    if (is.null(center)) boundary <- boundary %||% (x_range[1] - width / 2)
    if (!is.null(boundary) && any(x_range %% width == boundary %% width)) {
      width <- (x_range[2] - x_range[1]) / bins
    }
  }
  bins_breaks_width(x_range, width, boundary = boundary, center = center, closed = closed)
}

# ggplot2's compute_bins(). Function-valued breaks / binwidth / bins are
# evaluated by the caller (bins_eval_fns()) before this is called.
bins_compute <- function(x, scale, breaks = NULL, binwidth = NULL, bins = NULL,
                         center = NULL, boundary = NULL, closed = c("right", "left")) {
  range <- scale$dimension()
  if (!is.null(breaks)) {
    if (!scale$is_discrete()) breaks <- scale$transform(breaks)
    return(bins_object(breaks, closed))
  }
  if (!is.null(binwidth)) {
    return(bins_breaks_width(range, binwidth, center = center, boundary = boundary,
                             closed = closed))
  }
  bins_breaks_bins(range, bins, center = center, boundary = boundary, closed = closed)
}

bins_out <- function(count = integer(0), x = numeric(0), width = numeric(0),
                     xmin = x - width / 2, xmax = x + width / 2) {
  density <- count / width / sum(abs(count))
  vctrs::data_frame(count = count, x = x, xmin = xmin, xmax = xmax, width = width,
                    density = density, ncount = count / max(abs(count)),
                    ndensity = density / max(abs(density)), .size = length(count),
                    .name_repair = "minimal")
}

bins_inner_runs <- function(x) {
  rle <- vctrs::vec_unrep(x)
  nruns <- nrow(rle)
  inner <- rep(TRUE, nruns)
  i <- unique(c(1, nruns))
  inner[i] <- inner[i] & rle$key[i]
  rep(inner, rle$times)
}

bins_dual_param <- function(x, default = list(x = NULL, y = NULL)) {
  if (is.null(x)) {
    default
  } else if (length(x) == 2) {
    if (is.list(x) && !is.null(names(x))) x else list(x = x[[1]], y = x[[2]])
  } else {
    list(x = x, y = x)
  }
}

bins_bin_loc <- function(x, id) {
  left <- x[-length(x)]
  right <- x[-1]
  list(left = left[id], right = right[id], mid = ((left + right) / 2)[id],
       length = diff(x)[id])
}

bins_round_any <- function(x, accuracy, f = round) f(x / accuracy) * accuracy

# ---------------------------------------------------------------------------
# Where the stat's values come from
# ---------------------------------------------------------------------------

# The rows of one group as the kernels see them: the stored values of the
# group's cells (reduced layer) or the group's own data.
#   vals: list(x =, y =) full vectors; w: weights or NULL; perm, ranges as
#   for the kernels; data_vals(): the group's values as a data frame in
#   row order (for the stock fallback and function-valued arguments).
bins_source <- function(data, stash, axes) {
  if (!is.null(data$ggfast_cell) && is.environment(stash) && !is.null(stash$stream)) {
    # a ggfast_source(): the kernels run batch by batch (R/sources.R)
    return(source_bins_group(stash, sort(unique(data$ggfast_cell)), axes))
  }
  if (!is.null(data$ggfast_cell) && is.environment(stash) && !is.null(stash$perm)) {
    cells <- sort(unique(data$ggfast_cell))
    rg <- stash$ranges
    ranges <- as.integer(rbind(rg[2L * cells - 1L], rg[2L * cells]))
    vals <- stash$vals
    w <- stash$w
    perm <- stash$perm
    rows <- function() {
      unlist(lapply(seq_along(cells), function(k) {
        s <- ranges[2L * k - 1L]; e <- ranges[2L * k]
        if (e > s) perm[(s + 1L):e] + 1L else integer()
      }), use.names = FALSE)
    }
    data_vals <- function() {
      r <- rows()
      out <- lapply(axes, function(a) vals[[a]][r])
      names(out) <- axes
      if (!is.null(w)) out$weight <- w[r]
      vctrs::new_data_frame(out, n = length(r))
    }
    return(list(vals = vals, w = w, perm = perm, ranges = ranges, data_vals = data_vals,
                reduced = TRUE))
  }
  n <- nrow(data)
  vals <- lapply(axes, function(a) as.double(data[[a]]))
  names(vals) <- axes
  list(vals = vals, w = data$weight, perm = integer(), ranges = c(0L, as.integer(n)),
       data_vals = function() data, reduced = FALSE)
}

# A binning kernel (bin1d_raw(), bin2d_cells_raw(), hexbin_raw(): arguments
# positions, weights, perm, ranges, then `...`) on the rows of `src`; for a
# ggfast_source() summed over its batches (source_bins_kernel()).
bins_kernel <- function(src, fun, axes, w, ...) {
  if (!is.null(src$stream)) return(source_bins_kernel(src, fun, axes, length(w) > 0L, list(...)))
  f <- get(fun, envir = asNamespace("ggfast"), inherits = FALSE)
  do.call(f, c(unname(src$vals[axes]), list(w, src$perm, src$ranges), list(...)))
}

bins_is_fn <- function(x) is.function(x) || rlang::is_formula(x, lhs = FALSE)

# Evaluates function-valued arguments on the group's values, as ggplot2 does.
bins_eval_fns <- function(args, x) {
  for (a in intersect(names(args), c("breaks", "binwidth", "bins"))) {
    f <- bins_allow_lambda(args[[a]])
    if (is.function(f)) args[a] <- list(f(x))
  }
  args
}

bins_record <- function(stash, path) {
  if (!is.environment(stash)) return(invisible())
  stash$paths[[path]] <- (stash$paths[[path]] %||% 0L) + 1L
  invisible()
}

# The stock compute_group() of `stat` on the group's full data. Used when a
# case is not supported, with one message per session per reason.
bins_stock_group <- function(stat, self, src, why, fname, ...) {
  if (!is.null(why)) {
    inform_once(paste0("bins_stock_", fname, "_", why), paste0(
      "{.fn ", fname, "} binned a group with ggplot2's own code: ",
      bins_stock_reason(why), "."))
  }
  data <- src$data_vals()
  ggplot2::ggproto_parent(stat, self)$compute_group(data, ...)
}

bins_stock_reason <- function(why) {
  switch(why,
    weights = "its weights are not all finite",
    breaks = "the bins computed by ggfast did not match ggplot2's",
    overflow = "an integer weight sum exceeds the integer range",
    lattice = "the data does not fit the hexagon lattice",
    why)
}

# Breaks as ggplot2 makes them for one axis: ggplot2's StatBin$compute_group()
# on the two ends of the scale range returns every bin's centre and width.
# Errors from it (bad arguments) are ggplot2's own and propagate.
bins_stock_bins <- function(scale, args) {
  tiny <- data.frame(x = scale$dimension())
  ggplot2::StatBin$compute_group(tiny, list(x = scale), binwidth = args$binwidth,
    bins = args$bins, center = args$center, boundary = args$boundary,
    closed = args$closed, pad = FALSE, breaks = args$breaks, flipped_aes = FALSE,
    drop = "none")
}

# TRUE if the mirrored breaks give exactly ggplot2's bin centres and widths.
bins_check_breaks <- function(b, ref) {
  br <- b$breaks
  mids <- (br[-length(br)] + br[-1]) / 2
  identical(mids, ref$x) && identical(diff(br), ref$width)
}

# ---------------------------------------------------------------------------
# Stats
# ---------------------------------------------------------------------------

# The stand-in rows must reach the stat with the values the reduction
# computed for them; checked once per build before the stat runs.
bins_verify <- function(data, stash) {
  key <- function(cell, cols) {
    k <- as.character(cell)
    for (v in cols) {
      s <- ifelse(is.finite(v), sprintf("%a", v),
                  ifelse(is.na(v), "NA", ifelse(v > 0, "Inf", "-Inf")))
      k <- paste(k, s)
    }
    k
  }
  got <- key(data$ggfast_cell, lapply(stash$axes, function(a) as.double(data[[a]])))
  if (anyNA(match(got, stash$standin_key))) {
    compat_abort(paste(
      "a stand-in row reached the stat with a value the reduction did not",
      "compute (please report this, with the plot code); the stock layer draws it"))
  }
  invisible()
}

bins_compute_layer <- function(stat) {
  force(stat)
  function(self, data, params, layout) {
    stash <- params$ggfast_stash
    if (!is.null(data$ggfast_cell)) {
      if (!is.environment(stash) || is.null(stash$standin_key)) {
        compat_abort("binned layer data without its stored values")
      }
      bins_verify(data, stash)
    }
    on.exit(if (is.environment(stash)) bins_clear(stash), add = TRUE)
    if (is.environment(stash) && !is.null(stash$stream) && !is.null(data$ggfast_cell)) {
      # a ggfast_source(): one pass over its batches for every group's counts
      source_bins_plan(stash, function() {
        ggplot2::ggproto_parent(stat, self)$compute_layer(data, params, layout)
      })
    }
    out <- ggplot2::ggproto_parent(stat, self)$compute_layer(data, params, layout)
    out$ggfast_cell <- NULL
    out
  }
}

bins_clear <- function(stash) {
  for (f in c("vals", "w", "perm", "ranges", "standin_key", "sums", "cell", "res",
              "res_keys", "stream")) {
    stash[[f]] <- NULL
  }
  invisible()
}

# --- histogram ---------------------------------------------------------------

bins_hist_group <- function(self, data, scales, binwidth = NULL, bins = NULL,
                            center = NULL, boundary = NULL,
                            closed = c("right", "left"), pad = FALSE,
                            breaks = NULL, flipped_aes = FALSE, drop = "none",
                            ggfast_stash = NULL) {
  x <- ggplot2::flipped_names(flipped_aes)$x
  src <- bins_source(data, ggfast_stash, x)
  args <- list(binwidth = binwidth, bins = bins, center = center, boundary = boundary,
               closed = closed, breaks = breaks)
  stock <- function(why) {
    bins_record(ggfast_stash, "stock")
    fname <- if (is.environment(ggfast_stash)) ggfast_stash$fname
    bins_stock_group(ggplot2::StatBin, self, src, why, fname %||% "geom_histogram_fast",
                     scales = scales, binwidth = binwidth, bins = bins, center = center,
                     boundary = boundary, closed = closed, pad = pad, breaks = breaks,
                     flipped_aes = flipped_aes, drop = drop)
  }
  if (any(vapply(args[c("breaks", "binwidth", "bins")], bins_is_fn, TRUE))) {
    args <- bins_eval_fns(args, src$data_vals()[[x]])
  }
  w <- src$w
  if (!is.null(w)) {
    w <- as.double(w)
    if (any(is.infinite(w))) return(stock("weights"))
  }
  ref <- bins_stock_bins(scales[[x]], args)
  b <- bins_compute(NULL, scales[[x]], breaks = args$breaks, binwidth = args$binwidth,
                    bins = args$bins, center = args$center, boundary = args$boundary,
                    closed = args$closed)
  if (!bins_check_breaks(b, ref)) return(stock("breaks"))
  bin_count <- bins_kernel(src, "bin1d_raw", x, w %||% double(),
                           b$fuzzy, b$right_closed, TRUE)
  bin_count[is.na(bin_count)] <- 0
  bin_x <- (b$breaks[-length(b$breaks)] + b$breaks[-1]) / 2
  bin_widths <- diff(b$breaks)
  if (pad) {
    bin_count <- c(0, bin_count, 0)
    width1 <- bin_widths[1]
    widthn <- bin_widths[length(bin_widths)]
    bin_widths <- c(width1, bin_widths, widthn)
    bin_x <- c(bin_x[1] - width1, bin_x, bin_x[length(bin_x)] + widthn)
  }
  out <- bins_out(bin_count, bin_x, bin_widths)
  keep <- switch(drop, all = out$count != 0, extremes = bins_inner_runs(out$count != 0), TRUE)
  out <- vctrs::vec_slice(out, keep)
  out$flipped_aes <- flipped_aes
  bins_record(ggfast_stash, "rust")
  ggplot2::flip_data(out, flipped_aes)
}

StatBinFast <- ggplot2::ggproto(NULL, ggplot2::StatBin,
  ggfast_bins = "hist",
  dropped_aes = c(ggplot2::StatBin$dropped_aes, "ggfast_cell"),
  compute_layer = bins_compute_layer(ggplot2::StatBin),
  compute_group = bins_hist_group)

# --- bin 2d -------------------------------------------------------------------

bins_2d_group <- function(self, data, scales, binwidth = NULL, bins = 30,
                          breaks = NULL, drop = TRUE, boundary = NULL,
                          closed = NULL, center = NULL, ggfast_stash = NULL) {
  src <- bins_source(data, ggfast_stash, c("x", "y"))
  stock <- function(why) {
    bins_record(ggfast_stash, "stock")
    bins_stock_group(ggplot2::StatBin2d, self, src, why, "geom_bin_2d_fast",
                     scales = scales, binwidth = binwidth, bins = bins, breaks = breaks,
                     drop = drop, boundary = boundary, closed = closed, center = center)
  }
  z <- src$w
  if (!is.null(z) && !all(is.finite(z))) return(stock("weights"))
  # StatBin2d$compute_group, then StatSummary2d$compute_group
  boundary <- boundary %||% if (is.null(center)) list(x = 0, y = 0)
  bins2 <- bins_dual_param(bins, list(x = 30, y = 30))
  axis_bins <- function(a) {
    args <- list(breaks = breaks[[a]], binwidth = binwidth[[a]], bins = bins2[[a]],
                 center = center[[a]], boundary = boundary[[a]], closed = closed[[a]])
    if (any(vapply(args[c("breaks", "binwidth", "bins")], bins_is_fn, TRUE))) {
      args <- bins_eval_fns(args, src$data_vals()[[a]])
    }
    ref <- bins_stock_bins(scales[[a]], args)
    b <- bins_compute(NULL, scales[[a]], breaks = args$breaks, binwidth = args$binwidth,
                      bins = args$bins, center = args$center, boundary = args$boundary,
                      closed = args$closed)
    if (!bins_check_breaks(b, ref)) return(NULL)
    b
  }
  xbin <- axis_bins("x")
  ybin <- axis_bins("y")
  if (is.null(xbin) || is.null(ybin)) return(stock("breaks"))
  res <- bins_kernel(src, "bin2d_cells_raw", c("x", "y"),
                     if (is.null(z)) double() else as.double(z), xbin$fuzzy,
                     xbin$right_closed, ybin$fuzzy, ybin$right_closed, TRUE)
  nx <- length(xbin$fuzzy) - 1L
  ny <- length(ybin$fuzzy) - 1L
  n <- matrix(res$n, nx, ny)
  s <- if (is.null(z)) res$n else res$s
  if (is.integer(z)) {
    if (any(abs(s) > .Machine$integer.max)) return(stock("overflow"))
    s <- as.integer(s)
  }
  # tapply_df(): the levels are the bins with any row on that axis
  if (drop) {
    xs <- which(rowSums(n) > 0)
    ys <- which(colSums(n) > 0)
  } else {
    xs <- which(bins_kernel(src, "bin1d_raw", "x", double(), xbin$fuzzy,
                            xbin$right_closed, TRUE) > 0)
    ys <- which(bins_kernel(src, "bin1d_raw", "y", double(), ybin$fuzzy,
                            ybin$right_closed, TRUE) > 0)
  }
  out <- expand.grid(list(xbin = xs, ybin = ys), KEEP.OUT.ATTRS = FALSE,
                     stringsAsFactors = FALSE)
  cell <- out$xbin + (out$ybin - 1L) * nx
  out$value <- s[cell]
  if (drop) out <- out[res$n[cell] > 0, , drop = FALSE]
  xdim <- bins_bin_loc(xbin$breaks, out$xbin)
  out$x <- xdim$mid
  out$width <- xdim$length
  ydim <- bins_bin_loc(ybin$breaks, out$ybin)
  out$y <- ydim$mid
  out$height <- ydim$length
  out$count <- out$value
  out$ncount <- out$count / max(out$count, na.rm = TRUE)
  out$density <- out$count / sum(out$count, na.rm = TRUE)
  out$ndensity <- out$density / max(out$density, na.rm = TRUE)
  bins_record(ggfast_stash, "rust")
  out
}

StatBin2dFast <- ggplot2::ggproto(NULL, ggplot2::StatBin2d,
  ggfast_bins = "bin2d",
  dropped_aes = c(ggplot2::StatBin2d$dropped_aes, "ggfast_cell"),
  compute_layer = bins_compute_layer(ggplot2::StatBin2d),
  compute_group = bins_2d_group)

# --- hexagons -------------------------------------------------------------------

# hexbin::hexbin()'s lattice for ggplot2's hexBinSummarise() (hexbin 1.28),
# or NULL where hexbin would stop with an error.
bins_hex_lattice <- function(x, y, binwidth) {
  if (length(binwidth) == 1) binwidth <- rep(binwidth, 2)
  hex_bounds <- function(v, bw) {
    c(bins_round_any(min(v), bw, floor) - 1e-06, bins_round_any(max(v), bw, ceiling) + 1e-06)
  }
  xbnds <- hex_bounds(x, binwidth[1])
  xbins <- diff(xbnds) / binwidth[1]
  ybnds <- hex_bounds(y, binwidth[2])
  ybins <- diff(ybnds) / binwidth[2]
  shape <- ybins / xbins
  ok <- isTRUE(diff(xbnds) > 0) && isTRUE(diff(ybnds) > 0) &&
    !any(sign(xbnds - range(x)) == c(1, -1)) && !any(sign(ybnds - range(y)) == c(1, -1))
  if (!ok) return(NULL)
  jmax <- floor(xbins + 1.5001)
  c1 <- 2 * floor((xbins * shape) / sqrt(3) + 1.5001)
  imax <- trunc((jmax * c1 - 1) / jmax + 1)
  if (!is.finite(imax * jmax) || imax * jmax > 2^31 - 1) return(NULL)
  list(binwidth = binwidth, xbnds = xbnds, ybnds = ybnds, xbins = as.double(xbins),
       shape = as.double(shape), dimen = c(imax, jmax))
}

bins_hex_group <- function(self, data, scales, binwidth = NULL, bins = 30,
                           na.rm = FALSE, ggfast_stash = NULL) {
  src <- bins_source(data, ggfast_stash, c("x", "y"))
  stock <- function(why) {
    bins_record(ggfast_stash, "stock")
    bins_stock_group(ggplot2::StatBinhex, self, src, why, "geom_hex_fast",
                     scales = scales, binwidth = binwidth, bins = bins, na.rm = na.rm)
  }
  binwidth <- binwidth %||% c(diff(scales$x$dimension()) / bins,
                              diff(scales$y$dimension()) / bins)
  wt <- src$w
  if (!is.null(wt) && !all(is.finite(wt))) return(stock("weights"))
  # the group's x and y ranges: stand-in rows hold every cell's extremes
  lat <- bins_hex_lattice(as.double(data$x), as.double(data$y), binwidth)
  if (is.null(lat)) return(stock("lattice"))
  res <- bins_kernel(src, "hexbin_raw", c("x", "y"),
                     if (is.null(wt)) double() else as.double(wt), lat$xbins, lat$shape,
                     lat$xbnds, lat$ybnds, as.integer(lat$dimen[1]),
                     as.integer(lat$dimen[2]), TRUE)
  # every row must land in the lattice (hexbin warns "Lost counts" otherwise)
  n_rows <- sum(src$ranges[c(FALSE, TRUE)] - src$ranges[c(TRUE, FALSE)])
  if (sum(res$n) != n_rows) return(stock("lattice"))
  cell <- which(res$n > 0)
  value <- if (is.null(wt)) as.integer(res$n[cell]) else res$s[cell]
  if (is.integer(wt) || is.null(wt)) {
    if (any(abs(value) > .Machine$integer.max)) return(stock("overflow"))
    value <- as.integer(value)
  }
  # hexbin::hcell2xy()
  c3 <- diff(lat$xbnds) / lat$xbins
  c4 <- (diff(lat$ybnds) * sqrt(3)) / (2 * lat$shape * lat$xbins)
  jmax <- lat$dimen[2]
  cl <- cell - 1
  i <- cl %/% jmax
  j <- cl %% jmax
  out <- vctrs::data_frame(x = c3 * ifelse(i %% 2 == 0, j, j + 0.5) + lat$xbnds[1],
                           y = c4 * i + lat$ybnds[1], .name_repair = "minimal")
  out$value <- as.vector(value)
  out$width <- lat$binwidth[1]
  out$height <- lat$binwidth[2]
  out <- stats::na.omit(out)
  # StatBinhex$compute_group
  out$density <- as.vector(out$value / sum(out$value, na.rm = TRUE))
  out$ndensity <- out$density / max(out$density, na.rm = TRUE)
  out$count <- out$value
  out$ncount <- out$count / max(out$count, na.rm = TRUE)
  out$value <- NULL
  bins_record(ggfast_stash, "rust")
  out
}

StatBinhexFast <- ggplot2::ggproto(NULL, ggplot2::StatBinhex,
  ggfast_bins = "hex",
  dropped_aes = c(ggplot2::StatBinhex$dropped_aes, "ggfast_cell"),
  compute_layer = bins_compute_layer(ggplot2::StatBinhex),
  compute_group = bins_hex_group)

bins_stats <- list(hist = StatBinFast, bin2d = StatBin2dFast, hex = StatBinhexFast)
bins_stock_stats <- function() {
  list(hist = ggplot2::StatBin, bin2d = ggplot2::StatBin2d, hex = ggplot2::StatBinhex,
       count = ggplot2::StatCount, sum = ggplot2::StatSum, boxplot = ggplot2::StatBoxplot,
       summary = ggplot2::StatSummary, ydensity = ggplot2::StatYdensity)
}

# ---------------------------------------------------------------------------
# The reduction (setup_layer)
# ---------------------------------------------------------------------------

# A binned position as the stat will see it (scale transformation applied),
# or NULL when the reduction cannot model it exactly.
bins_position <- function(plot, aes, v) {
  if (is_discrete_vec(v)) return(NULL)
  ok_class <- is.null(oldClass(v)) || inherits(v, c("Date", "POSIXct"))
  if (!ok_class || !is.numeric(unclass(v))) return(NULL)
  sc <- compat_get_scale(plot, aes)
  if (!is.null(sc)) {
    # limits, a non-missing na.value or binning change the values the stat
    # sees (map_position()); the stat then bins the unreduced data
    if (inherits(sc, "ScaleBinned") || !compat_scale_limits_unset(sc) ||
        !compat_scale_na_value_is_na(sc)) return(NULL)
  }
  tr <- compat_scale_transformation(sc)
  out <- if (is.null(tr)) unclass(v) else suppressWarnings(tr$transform(v))
  if (!is.numeric(unclass(out)) || length(out) != length(v)) return(NULL)
  as.double(unclass(out))
}

# The aesthetics evaluated before the stat (mapped, not set; not
# after_stat() / after_scale()), or NULL when one uses stage(), which the
# reduction does not model (it also has a start value).
bins_mapped_names <- function(self) {
  m <- self$computed_mapping
  set <- names(self$aes_params)
  nm <- setdiff(names(m), set)
  calc <- vapply(nm, function(a) {
    # a constant (aes(group = 1)) is stored as itself, not as a quosure
    e <- if (rlang::is_quosure(m[[a]])) rlang::quo_get_expr(m[[a]]) else m[[a]]
    if (!is.call(e)) return(FALSE)
    fn <- e[[1]]
    if (identical(fn, quote(stage)) || identical(fn, quote(ggplot2::stage))) return(NA)
    identical(fn, quote(after_stat)) || identical(fn, quote(after_scale)) ||
      identical(fn, quote(ggplot2::after_stat)) || identical(fn, quote(ggplot2::after_scale))
  }, NA)
  if (anyNA(calc)) return(NULL)
  nm[!calc]
}

# The positions (transformed), weights and cell keys (discrete aesthetics
# and facets) of `data` for the stand-in reduction, or NULL when the
# reduction cannot model the layer exactly. `nm`: bins_mapped_names().
bins_eval <- function(self, data, plot, kind, nm) {
  n <- nrow(data)
  m <- self$computed_mapping
  # one position (histograms, densities) or two
  one <- kind %in% c("hist", "density")
  axes <- if (one) intersect(c("x", "y"), nm) else c("x", "y")
  if (length(axes) != (if (one) 1L else 2L) || !all(axes %in% nm)) return(NULL)
  p <- self$stat_params
  # function-valued binning arguments see the data (the density layers'
  # bins / binwidth / breaks are contour levels and do not)
  if (!kind %in% c("density", "density2d") &&
      any(vapply(p[intersect(names(p), c("breaks", "binwidth", "bins"))], bins_is_fn, TRUE))) {
    return(NULL)
  }
  vals <- list()
  for (a in axes) {
    v <- eval_mapped(m[[a]], data)
    if (length(v) != n) return(NULL)
    vals[[a]] <- bins_position(plot, a, v)
    if (is.null(vals[[a]])) return(NULL)
  }
  w <- NULL
  if ("weight" %in% nm) {
    w <- eval_mapped(m$weight, data)
    if (is_discrete_vec(w) || !is.numeric(w) || !length(w) %in% c(1L, n)) return(NULL)
    if (!all(is.finite(w))) return(NULL)
    if (length(w) == 1L) w <- rep_len(w, n)
  }
  # every other aesthetic must be constant or discrete (it then splits cells)
  keys <- list()
  for (a in setdiff(nm, c(axes, "weight"))) {
    v <- eval_mapped(m[[a]], data)
    if (length(v) == 1L) next
    if (length(v) != n) return(NULL)
    if (a != "group" && !is_discrete_vec(v)) return(NULL)
    keys[[a]] <- v
  }
  list(axes = axes, vals = vals, w = w, keys = c(keys, facet_columns(plot, data)))
}

# The stand-in rows `standin` of `data` (cell `cell` and positions `vals`
# per row of `data`), with the hidden aesthetic that carries the cell.
# Records the keys the stat checks (bins_verify()).
bins_standins <- function(self, data, standin, cell, vals, axes) {
  stash <- self$ggfast_bins
  lay <- attr(data, "layout")
  out <- vctrs::vec_slice(data, standin)
  out$.ggfast_cell <- cell[standin]
  attr(out, "layout") <- lay
  key <- as.character(out$.ggfast_cell)
  for (a in axes) {
    v <- vals[[a]][standin]
    key <- paste(key, ifelse(is.finite(v), sprintf("%a", v),
                             ifelse(is.na(v), "NA", ifelse(v > 0, "Inf", "-Inf"))))
  }
  stash$axes <- axes
  stash$standin_key <- key
  stash$mode <- "reduced"
  stash$n_out <- nrow(out)
  mapping <- self$computed_mapping
  self$ggfast_mapping <- mapping
  mapping$ggfast_cell <- rlang::new_quosure(quote(.ggfast_cell), emptyenv())
  self$computed_mapping <- mapping
  out
}

# Reduces one build's data to stand-in rows (see the top of this file), or
# returns it unchanged when the layer is not one the reduction models
# exactly; the stat then bins the full data. A ggfast_source() is reduced
# batch by batch (R/sources.R).
bins_reduce <- function(self, data, plot, kind) {
  if (is_ggfast_source(data)) return(source_bins_reduce(self, data, plot, kind))
  stash <- self$ggfast_bins
  bins_clear(stash)
  stash$paths <- list()
  stash$mode <- "full"
  stash$n_in <- if (is.data.frame(data)) nrow(data) else 0L
  if (!is.data.frame(data) || nrow(data) == 0L) return(data)
  n <- nrow(data)
  nm <- bins_mapped_names(self)
  if (is.null(nm)) return(data)
  if (kind %in% c("count", "sum")) return(count_reduce(self, data, plot, kind, nm))
  if (kind %in% summ_kinds) return(summ_reduce(self, data, plot, kind, nm))
  ev <- bins_eval(self, data, plot, kind, nm)
  if (is.null(ev)) return(data)
  axes <- ev$axes
  vals <- ev$vals
  w <- ev$w
  cid <- combine_ids(ev$keys, n)
  prep <- bins_prep_raw(vals[[axes[1]]], if (length(axes) == 2L) vals[[axes[2]]] else double(),
                        if (is.null(w)) double() else as.double(w), cid$id, as.integer(cid$n))
  cell <- if (length(cid$id)) cid$id else rep_len(1L, n)
  # weights as the stat sees them: ggplot2 keeps integer weights integer
  if (!is.null(w) && !is.integer(w)) w <- as.double(w)
  stash$vals <- vals
  stash$w <- w
  stash$perm <- prep$perm
  stash$ranges <- prep$ranges
  stash$n_cells <- as.integer(cid$n)
  bins_standins(self, data, prep$standin, cell, vals, axes)
}

# A layer (child of the stock layer `base`) whose stat is the fast stat and
# whose setup_layer() reduces the data. Returns `base` unchanged when its
# stat is not the stock stat of `kind`.
bins_fast_layer <- function(base, kind, class, fname) {
  force(base)
  if (!identical(base$stat, bins_stock_stats()[[kind]])) return(base)
  stash <- new.env(parent = emptyenv())
  # the name the stat's messages use (the histogram stat serves several geoms)
  stash$fname <- fname
  compat_extend_layer(base, class,
    stat = bins_stats[[kind]],
    stat_params = c(base$stat_params, list(ggfast_stash = stash)),
    ggfast_bins = stash, ggfast_mapping = NULL, ggfast_streams = TRUE,
    setup_layer = function(self, data, plot) {
      data <- compat_parent_setup_layer(base, self, data, plot)
      self$ggfast_mapping <- NULL
      tryCatch(bins_reduce(self, data, plot, kind),
        ggfast_compat_error = function(e) {
          compat_warn_once(paste0(fname, "() binned the full data: ", conditionMessage(e)))
          bins_clear(self$ggfast_bins)
          data
        })
    },
    compute_aesthetics = function(self, data, plot) {
      out <- compat_parent_compute_aesthetics(base, self, data, plot)
      # the hidden aesthetic is only needed as a column; put the user's
      # mapping back so labels and guides see exactly that
      if (!is.null(self$ggfast_mapping)) self$computed_mapping <- self$ggfast_mapping
      out
    })
}

# The stat a layer built by bins_fast_layer() or switched by ggfast_enable()
# used in its last build, for tests: mode "reduced" or "full", and how many
# groups were binned in Rust ("rust") and by ggplot2's code ("stock").
bins_last_build <- function(layer) {
  st <- layer$ggfast_bins
  if (!is.environment(st)) return(NULL)
  list(mode = st$mode, n_in = st$n_in, n_out = st$n_out,
       rust = st$paths$rust %||% 0L, stock = st$paths$stock %||% 0L)
}
