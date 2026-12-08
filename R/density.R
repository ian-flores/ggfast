# Density layers: geom_density_fast(), geom_density_2d_fast(),
# geom_density_2d_filled_fast().
#
# Same two parts as the binned layers (R/bins.R):
#
# 1. A stat for each layer (a ggproto child of StatDensity, StatDensity2d or
#    StatDensity2dFilled, so messages name the stock stat). Its
#    compute_group() follows ggplot2 4.0's compute_density() and
#    stats::density.default() (or StatDensity2d$compute_group() and
#    MASS::kde2d()) step by step. The passes over all rows run in Rust: the
#    weight sums, the variance and quartiles of the bandwidth rules, R's
#    linear binning (BinDist) and kde2d's kernel sums. The FFT convolution,
#    the interpolation, the reflection at bounds and the contours are R's
#    and ggplot2's own code on the small grid. The results differ from the
#    stock stat only by the order in which the sums are added (see
#    dens_close()). Cases the stat does not handle itself (unusual or invalid
#    arguments, groups too small for a bandwidth, problem weights) go to the
#    stock compute_group() on the group's values, which gives ggplot2's own
#    result, warning or error.
#
# 2. The stand-in reduction of the binned layers (bins_reduce()): ggplot2
#    sees a few rows per group and panel, holding each cell's lowest and
#    highest values, so the scales are trained to the same range, and every
#    row with a missing or infinite value, so the same rows are removed and
#    reported. The stat reads the values of all rows from the stash.
#
# The parts of ggplot2 (and stats, MASS) this mirrors are contract C15 in
# compat-ggplot2.R; dens_ok() checks them once per session.

# ---------------------------------------------------------------------------
# Mirrors of stats::density.default() after BinDist, ggplot2's
# reflect_density() and the bandwidth rules
# ---------------------------------------------------------------------------

dens_kernels <- c("gaussian", "epanechnikov", "rectangular", "triangular", "biweight",
                  "cosine", "optcosine")

# density.default() from `y <- BinDist(...)` on: y is the binned mass on the
# 2n grid over [lo, up], n the grid size after rounding up, n.user the
# number of output points.
dens_finish <- function(y, bw, kernel, n, n.user, lo, up, from, to) {
  kords <- seq.int(0, ((2L * n - 1) / (n - 1)) * (up - lo), length.out = 2L * n)
  kords[(n + 2):(2 * n)] <- -kords[n:2]
  kords <- switch(kernel,
    gaussian = stats::dnorm(kords, sd = bw),
    rectangular = {
      a <- bw * sqrt(3)
      ifelse(abs(kords) < a, 0.5 / a, 0)
    },
    triangular = {
      a <- bw * sqrt(6)
      ax <- abs(kords)
      ifelse(ax < a, (1 - ax / a) / a, 0)
    },
    epanechnikov = {
      a <- bw * sqrt(5)
      ax <- abs(kords)
      ifelse(ax < a, 3 / 4 * (1 - (ax / a)^2) / a, 0)
    },
    biweight = {
      a <- bw * sqrt(7)
      ax <- abs(kords)
      ifelse(ax < a, 15 / 16 * (1 - (ax / a)^2)^2 / a, 0)
    },
    cosine = {
      a <- bw / sqrt(1 / 3 - 2 / pi^2)
      ifelse(abs(kords) < a, (1 + cos(pi * kords / a)) / (2 * a), 0)
    },
    optcosine = {
      a <- bw / sqrt(1 - 8 / pi^2)
      ifelse(abs(kords) < a, pi / 4 * cos(pi * kords / (2 * a)) / a, 0)
    })
  kords <- stats::fft(stats::fft(y) * Conj(stats::fft(kords)), inverse = TRUE)
  kords <- pmax.int(0, Re(kords)[1L:n] / length(y))
  xords <- seq.int(lo, up, length.out = n)
  x <- seq.int(from, to, length.out = n.user)
  list(x = x, y = stats::approx(xords, kords, x)$y)
}

dens_reflect <- function(dens, bounds, from, to) {
  if (all(is.infinite(bounds))) return(dens)
  f_dens <- stats::approxfun(x = dens$x, y = dens$y, method = "linear", yleft = 0,
                             yright = 0)
  left <- max(from, bounds[1])
  right <- min(to, bounds[2])
  out_x <- seq(from = left, to = right, length.out = length(dens$x))
  left_reflection <- f_dens(bounds[1] + (bounds[1] - out_x))
  right_reflection <- f_dens(bounds[2] + (bounds[2] - out_x))
  out_y <- f_dens(out_x) + left_reflection + right_reflection
  list(x = out_x, y = out_y)
}

# Variance and the type 7 quartiles of the values within [lo, hi] of the
# rows of `src` (Rust), as var() and quantile(x, c(0.25, 0.75)) give them.
dens_moments <- function(vals, src, n, lo = -Inf, hi = Inf) {
  index <- 1 + max(n - 1, 0) * c(0.25, 0.75)
  lo_i <- floor(index)
  hi_i <- ceiling(index)
  m <- density_moments_raw(vals, src$perm, src$ranges, lo, hi, c(lo_i, hi_i), TRUE)
  q <- m$ord[1:2]
  xh <- m$ord[3:4]
  i <- which(index > lo_i & xh != q)
  h <- (index - lo_i)[i]
  q[i] <- (1 - h) * q[i] + h * xh[i]
  list(var = m$var, q = q)
}

# stats::bw.nrd0() from the moments; `first` is x[1L].
dens_bw_nrd0 <- function(mo, n, first) {
  hi <- sqrt(mo$var)
  if (!(lo <- min(hi, (mo$q[2L] - mo$q[1L]) / 1.34))) {
    (lo <- hi) || (lo <- abs(first)) || (lo <- 1)
  }
  0.9 * lo * n^(-0.2)
}

dens_bw_nrd <- function(mo, n) {
  h <- (mo$q[2L] - mo$q[1L]) / 1.34
  1.06 * min(sqrt(mo$var), h) * n^(-1 / 5)
}

# MASS::bandwidth.nrd()
dens_bandwidth_nrd <- function(mo, n) {
  h <- (mo$q[2L] - mo$q[1L]) / 1.34
  4 * 1.06 * min(sqrt(mo$var), h) * n^(-1 / 5)
}

# The values of the group as a plain vector (for the bandwidth selectors
# that need them all).
dens_group_values <- function(src, ax) as.double(src$data_vals()[[ax]])

# ---------------------------------------------------------------------------
# Stats
# ---------------------------------------------------------------------------

# The stock compute_group() of `stat` on the group's own values (no message:
# what reaches it is not a limitation of the fast path but a case whose
# result, warning or error is ggplot2's).
dens_stock_group <- function(stat, self, src, data, stash, ...) {
  bins_record(stash, "stock")
  d <- src$data_vals()
  if (isTRUE(src$reduced) && !is.null(data$group)) d$group <- rep_len(data$group[1], nrow(d))
  ggplot2::ggproto_parent(stat, self)$compute_group(d, ...)
}

dens_group <- function(self, data, scales, bw = "nrd0", adjust = 1, kernel = "gaussian",
                       n = 512, trim = FALSE, na.rm = FALSE, bounds = c(-Inf, Inf),
                       flipped_aes = FALSE, ggfast_stash = NULL) {
  ax <- ggplot2::flipped_names(flipped_aes)$x
  src <- bins_source(data, ggfast_stash, ax)
  stock <- function() {
    dens_stock_group(ggplot2::StatDensity, self, src, data, ggfast_stash,
                     scales = scales, bw = bw, adjust = adjust, kernel = kernel, n = n,
                     trim = trim, na.rm = na.rm, bounds = bounds, flipped_aes = flipped_aes)
  }
  kern <- tryCatch(match.arg(kernel, dens_kernels), error = function(e) NULL)
  num1 <- function(v) is.numeric(v) && length(v) == 1L && is.finite(v)
  if (is.null(kern) || !num1(adjust) || !num1(n) || n < 1 || n > 2^24 ||
      !is.numeric(bounds) || length(bounds) != 2L || anyNA(bounds) ||
      length(bw) < 1L || !(is.character(bw) || is.numeric(bw))) {
    return(stock())
  }
  vals <- src$vals[[ax]]
  w <- src$w
  wd <- if (is.null(w)) double() else as.double(w)
  # compute_density(): all rows of the group, then fit_data_to_bounds()
  all <- density_sums_raw(vals, wd, src$perm, src$ranges, -Inf, Inf, 1, 1, TRUE)
  nx <- as.integer(all$n)
  if (nx < 2L) return(stock())
  if (is.null(w)) {
    c1 <- 1 / nx
    w_sum <- nx
    div1 <- 1
  } else {
    if (all$wbad > 0 || !(all$wmin >= 0) || !(all$s > 0) || !is.finite(all$s) ||
        (is.integer(w) && all$s > .Machine$integer.max)) return(stock())
    c1 <- 1
    w_sum <- all$s
    div1 <- all$s
  }
  inside <- if (all(is.infinite(bounds)) && bounds[1] < bounds[2]) {
    all
  } else {
    density_sums_raw(vals, wd, src$perm, src$ranges, bounds[1], bounds[2], c1, div1, TRUE)
  }
  removed <- inside$n < all$n
  div2 <- 1
  s_sum <- 1
  if (removed) {
    if (!(inside$s > 0) || inside$n < 2) return(stock())
    div2 <- inside$s
    s_sum <- inside$s
  }
  nx_in <- as.integer(inside$n)
  w_total <- s_sum * w_sum
  # precompute_bw(): user bandwidths are checked here, rules computed below
  bw <- bw[1]
  rule <- NULL
  if (is.character(bw)) {
    rule <- tolower(bw)
    if (!rule %in% c("nrd0", "nrd", "ucv", "bcv", "sj", "sj-ste", "sj-dpi")) return(stock())
  } else if (!is.numeric(bw) || !isTRUE(bw > 0) || !is.finite(bw) ||
             !is.finite(adjust * bw) || !(adjust * bw > 0)) {
    return(stock())
  }
  if (!(adjust > 0)) return(stock())
  # StatDensity$compute_group(): the range (trim: of the group's values)
  range <- if (trim) c(all$min, all$max) else scales[[ax]]$dimension()
  from <- range[1]
  to <- range[2]
  n_out <- n
  bnd <- bounds
  if (any(is.finite(bnd))) {
    bnd <- sort(bnd)
    rg <- range(from, to)
    width <- diff(rg)
    rg[1] <- rg[1] - width * as.numeric(is.finite(bnd[1]))
    rg[2] <- rg[2] + width * as.numeric(is.finite(bnd[2]))
    n_out <- n * (sum(is.finite(bnd)) + 1)
    from <- rg[1]
    to <- rg[2]
  }
  n.user <- n_out
  ng <- max(n_out, 512)
  if (ng > 512) ng <- 2^ceiling(log2(ng))
  if (!is.finite(from) || !is.finite(to) || ng > 2^26) return(stock())
  # from here on the stock path would repeat the bounds warning
  msg <- "Some data points are outside of `bounds`. Removing them."
  if (removed) cli::cli_warn(msg)
  stock_quiet <- function() {
    withCallingHandlers(stock(), warning = function(w) {
      if (removed && grepl("outside of `bounds`", conditionMessage(w), fixed = TRUE)) {
        invokeRestart("muffleWarning")
      }
    })
  }
  if (!is.null(rule)) {
    bw <- if (rule %in% c("nrd0", "nrd")) {
      mo <- dens_moments(vals, src, nx_in, bounds[1], bounds[2])
      if (rule == "nrd0") dens_bw_nrd0(mo, nx_in, inside$first) else dens_bw_nrd(mo, nx_in)
    } else {
      xin <- dens_group_values(src, ax)
      xin <- xin[is.finite(xin) & bounds[1] <= xin & xin <= bounds[2]]
      switch(rule,
        ucv = stats::bw.ucv(xin), bcv = stats::bw.bcv(xin),
        sj = , `sj-ste` = stats::bw.SJ(xin, method = "ste"),
        `sj-dpi` = stats::bw.SJ(xin, method = "dpi"))
    }
    if (!is.numeric(bw) || !isTRUE(bw > 0) || !is.finite(bw) ||
        !is.finite(adjust * bw) || !(adjust * bw > 0)) {
      return(stock_quiet())
    }
  }
  # stats::density.default() with weights
  bw <- adjust * bw
  lo <- from - 4 * bw
  up <- to + 4 * bw
  y <- density_bindist_raw(vals, wd, src$perm, src$ranges, bounds[1], bounds[2],
                           c1 / div2, div1, div2, lo, up, as.integer(ng), TRUE)
  dens <- dens_finish(y, bw, kern, ng, n.user, lo, up, from, to)
  if (any(is.finite(bnd))) dens <- dens_reflect(dens, bnd, from, to)
  out <- vctrs::data_frame(
    x = dens$x, density = dens$y, scaled = dens$y / max(dens$y, na.rm = TRUE),
    ndensity = dens$y / max(dens$y, na.rm = TRUE), count = dens$y * nx_in,
    wdensity = dens$y * w_total, n = nx_in, .size = length(dens$x),
    .name_repair = "minimal")
  out$flipped_aes <- flipped_aes
  bins_record(ggfast_stash, "rust")
  ggplot2::flip_data(out, flipped_aes)
}

StatDensityFast <- ggplot2::ggproto(NULL, ggplot2::StatDensity,
  ggfast_bins = "density",
  dropped_aes = c(ggplot2::StatDensity$dropped_aes, "ggfast_cell"),
  compute_layer = bins_compute_layer(ggplot2::StatDensity),
  compute_group = dens_group)

# StatDensity2d$compute_group() with ggplot2's precompute_2d_bw() and
# MASS::kde2d() (kernel sums in Rust).
dens2d_group <- function(self, data, scales, na.rm = FALSE, h = NULL, adjust = c(1, 1),
                         n = 100, ..., ggfast_stash = NULL) {
  src <- bins_source(data, ggfast_stash, c("x", "y"))
  parent <- if (identical(self$contour_type, "bands")) {
    ggplot2::StatDensity2dFilled
  } else {
    ggplot2::StatDensity2d
  }
  stock <- function() {
    dens_stock_group(parent, self, src, data, ggfast_stash, scales = scales,
                     na.rm = na.rm, h = h, adjust = adjust, n = n, ...)
  }
  if (!is.numeric(n) || !length(n) %in% 1:2 || anyNA(n) || any(n < 1) || any(n > 1e4) ||
      !is.numeric(adjust) || !length(adjust) %in% 1:2 || anyNA(adjust)) {
    return(stock())
  }
  xs <- density_sums_raw(src$vals$x, double(), src$perm, src$ranges, -Inf, Inf, 1, 1, TRUE)
  nx <- as.integer(xs$n)
  if (nx < 2L) return(stock())
  if (is.null(h)) {
    mx <- dens_moments(src$vals$x, src, nx)
    my <- dens_moments(src$vals$y, src, nx)
    h <- c(dens_bandwidth_nrd(mx, nx), dens_bandwidth_nrd(my, nx))
    if (isTRUE(h[1] == 0)) h[1] <- dens_bw_nrd0(mx, nx, xs$first) * 4
    if (isTRUE(h[2] == 0)) {
      ys <- density_sums_raw(src$vals$y, double(), src$perm, src$ranges, -Inf, Inf, 1, 1,
                             TRUE)
      h[2] <- dens_bw_nrd0(my, nx, ys$first) * 4
    }
    h <- h * adjust
  }
  if (!is.numeric(h) || length(h) != 2L || any(is.na(h) | h <= 0) || !all(is.finite(h))) {
    return(stock())
  }
  lims <- c(scales$x$dimension(), scales$y$dimension())
  if (!all(is.finite(lims))) return(stock())
  # MASS::kde2d(x, y, h = h, n = n, lims = lims)
  n2 <- rep(n, length.out = 2L)
  gx <- seq.int(lims[1L], lims[2L], length.out = n2[1L])
  gy <- seq.int(lims[3L], lims[4L], length.out = n2[2L])
  h <- h / 4
  z <- kde2d_raw(src$vals$x, src$vals$y, src$perm, src$ranges, gx, gy, h[1L], h[2L], TRUE)
  z <- z / (nx * h[1L] * h[2L])
  df <- expand.grid(x = gx, y = gy)
  df$density <- z
  df$group <- data$group[1]
  df$ndensity <- df$density / max(df$density, na.rm = TRUE)
  df$count <- nx * df$density
  df[["n"]] <- nx
  df$level <- 1
  df$piece <- 1
  bins_record(ggfast_stash, "rust")
  df
}

StatDensity2dFast <- ggplot2::ggproto(NULL, ggplot2::StatDensity2d,
  ggfast_bins = "density2d",
  dropped_aes = c(ggplot2::StatDensity2d$dropped_aes, "ggfast_cell"),
  compute_layer = bins_compute_layer(ggplot2::StatDensity2d),
  compute_group = dens2d_group)

StatDensity2dFilledFast <- ggplot2::ggproto(NULL, ggplot2::StatDensity2dFilled,
  ggfast_bins = "density2d_filled",
  dropped_aes = c(ggplot2::StatDensity2dFilled$dropped_aes, "ggfast_cell"),
  compute_layer = bins_compute_layer(ggplot2::StatDensity2dFilled),
  compute_group = dens2d_group)

dens_stats <- list(density = StatDensityFast, density2d = StatDensity2dFast,
                   density2d_filled = StatDensity2dFilledFast)
dens_stock_stats <- function() {
  list(density = ggplot2::StatDensity, density2d = ggplot2::StatDensity2d,
       density2d_filled = ggplot2::StatDensity2dFilled)
}
# the kind of stand-in reduction: one or two positions
dens_reduce_kind <- function(kind) if (kind == "density") "density" else "density2d"

# ---------------------------------------------------------------------------
# Layers
# ---------------------------------------------------------------------------

# A layer (child of the stock layer `base`) whose stat is the fast density
# stat and whose setup_layer() reduces the data (as bins_fast_layer()).
dens_fast_layer <- function(base, kind, class, fname) {
  force(base)
  if (!identical(base$stat, dens_stock_stats()[[kind]])) return(base)
  stash <- new.env(parent = emptyenv())
  stash$fname <- fname
  compat_extend_layer(base, class,
    stat = dens_stats[[kind]],
    stat_params = c(base$stat_params, list(ggfast_stash = stash)),
    ggfast_bins = stash, ggfast_mapping = NULL,
    setup_layer = function(self, data, plot) {
      data <- compat_parent_setup_layer(base, self, data, plot)
      self$ggfast_mapping <- NULL
      tryCatch(bins_reduce(self, data, plot, dens_reduce_kind(kind)),
        ggfast_compat_error = function(e) {
          compat_warn_once(paste0(fname, "() used the full data: ", conditionMessage(e)))
          bins_clear(self$ggfast_bins)
          data
        })
    },
    compute_aesthetics = function(self, data, plot) {
      out <- compat_parent_compute_aesthetics(base, self, data, plot)
      if (!is.null(self$ggfast_mapping)) self$computed_mapping <- self$ggfast_mapping
      out
    })
}

# Numeric columns within `tol` of the largest absolute value of the column
# (per column), everything else identical. The sums in Rust are added in a
# different order than R's (and R adds in extended precision on x86), and
# the FFT spreads such last-bit differences over the grid as absolute
# errors of the order of 1e-16 times the largest density.
dens_close <- function(a, b, tol = 1e-9) {
  if (!identical(names(a), names(b)) || !identical(dim(a), dim(b))) return(FALSE)
  for (nm in names(a)) {
    u <- a[[nm]]
    v <- b[[nm]]
    if (is.double(u) && is.double(v)) {
      if (!identical(is.na(u), is.na(v))) return(FALSE)
      ok <- !is.na(u)
      scale <- max(abs(u[ok]), 0)
      if (any(abs(u[ok] - v[ok]) > tol * scale)) return(FALSE)
    } else if (!identical(u, v)) {
      return(FALSE)
    }
  }
  TRUE
}

# TRUE if the fast density layer of `kind` gives ggplot2's layer_data() on a
# probe plot within dens_close() (cached per session and kind).
dens_ok <- function(kind = c("density", "density2d", "density2d_filled")) {
  kind <- match.arg(kind)
  key <- paste0("dens_ok_", kind)
  if (!is.null(.ggfast_state[[key]])) return(.ggfast_state[[key]])
  ok <- tryCatch(dens_probe(kind), error = function(e) {
    .ggfast_state$dens_why <- paste0(kind, ": ", conditionMessage(e))
    FALSE
  })
  .ggfast_state[[key]] <- isTRUE(ok)
  .ggfast_state[[key]]
}

dens_probe <- function(kind) {
  if (!compat_ok()) stop(.ggfast_state$why %||% "ggplot2 contract check failed")
  d <- data.frame(
    x = c(-3, -1, 0, 0, 0.5, 1, 1, 2.5, 3, NA, 4, 0.25, 1.5, -0.5, 2, 0.75),
    y = c(1, 2, 2, 3, NA, 1, 0, 2, 5, 1, 3, 2, 2.5, 1.5, 4, 0.5),
    w = c(1, 2, 1, 1, 3, 1, 2, 1, 1, 1, 2, 4, 1, 2, 3, 1),
    g = rep(c("a", "b"), 8),
    f = rep(c("p", "q"), each = 8))
  same <- function(stock, base) {
    fast_layer <- dens_fast_layer(stock, kind, NULL, "probe")
    a <- suppressWarnings(suppressMessages(ggplot2::layer_data(base + stock)))
    b <- suppressWarnings(suppressMessages(ggplot2::layer_data(base + fast_layer)))
    st <- bins_last_build(fast_layer)
    if (!dens_close(a, b)) stop("layer_data() differs from ggplot2's")
    if (!identical(st$mode, "reduced") || st$stock > 0L || st$rust < 1L) {
      stop("the reduced Rust path was not used")
    }
    TRUE
  }
  switch(kind,
    density = same(ggplot2::geom_density(ggplot2::aes(weight = w), bounds = c(-1, Inf),
                                         position = "stack"),
                   ggplot2::ggplot(d, ggplot2::aes(x, fill = g)) + ggplot2::facet_wrap(~f)) &&
      same(ggplot2::geom_density(kernel = "epanechnikov", adjust = 0.7, n = 64),
           ggplot2::ggplot(d, ggplot2::aes(y = x, colour = g))),
    density2d = {
      # without MASS there is no stock result to compare with
      if (!requireNamespace("MASS", quietly = TRUE)) return(TRUE)
      same(ggplot2::geom_density_2d(n = 20, bins = 4),
           ggplot2::ggplot(d, ggplot2::aes(x, y, group = g)) + ggplot2::facet_wrap(~f))
    },
    density2d_filled = {
      if (!requireNamespace("MASS", quietly = TRUE)) return(TRUE)
      same(ggplot2::geom_density_2d_filled(n = 20, bins = 4),
           ggplot2::ggplot(d, ggplot2::aes(x, y)))
    })
}

dens_fallback <- function(stock) {
  compat_warn_once(paste0("Falling back to ", stock, "(): ",
                          .ggfast_state$dens_why %||% .ggfast_state$why %||%
                            "contract check failed"))
}
