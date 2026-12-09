# geom_violin_fast(): stat_ydensity() on stand-in rows (see summaries.R for
# the reduction), with each group's values gathered from all rows in Rust and
# its density estimated by the density layers' code (density.R): R's
# BinDist in Rust (density_bindist_raw()), the FFT and approx() in R
# (dens_finish()).

# Every group's values, in row order, gathered in one Rust pass
# (summ_compute_layer()).
violin_precompute <- function(data, params, stash) {
  flipped <- isTRUE(params$flipped_aes)
  va <- if (flipped) "x" else "y"
  pa <- if (flipped) "y" else "x"
  v <- stash$vals[[va]]
  if (is.null(v) || !is.double(data[[va]])) {
    compat_abort("the violin values were not stored as numbers")
  }
  sl <- summ_slots(data, stash)
  stash$res <- slot_values_raw(v, stash$vals[[pa]] %||% double(), stash$cell, sl$cell_slot,
                               length(sl$keys))
  stash$res_keys <- sl$keys
  invisible()
}

# ggplot2 4.0's fit_data_to_bounds(), precompute_bw() and calc_bw(), and
# compute_density() with violin_kde() in place of stats::density().
violin_fit_bounds <- function(bounds, x, w) {
  is_inside_bounds <- (bounds[1] <= x) & (x <= bounds[2])
  w_sum <- 1
  if (!all(is_inside_bounds)) {
    cli::cli_warn("Some data points are outside of `bounds`. Removing them.")
    x <- x[is_inside_bounds]
    w <- w[is_inside_bounds]
    w_sum <- sum(w)
    if (w_sum > 0) w <- w / w_sum
  }
  list(x = x, w = w, w_sum = w_sum)
}

violin_bw_rule <- function(x, bw) {
  switch(tolower(bw),
    nrd0 = stats::bw.nrd0(x), nrd = stats::bw.nrd(x), ucv = stats::bw.ucv(x),
    bcv = stats::bw.bcv(x), sj = , `sj-ste` = stats::bw.SJ(x, method = "ste"),
    `sj-dpi` = stats::bw.SJ(x, method = "dpi"), NULL)
}

violin_calc_bw <- function(x, bw) {
  if (is.character(bw)) {
    if (length(x) < 2) {
      cli::cli_abort("{.arg x} must contain at least 2 elements to select a bandwidth automatically.")
    }
    rule <- bw
    bw <- violin_bw_rule(x, rule)
    if (is.null(bw)) cli::cli_abort("{.var {rule}} is not a valid bandwidth rule.")
  }
  bw
}

violin_precompute_bw <- function(x, bw = "nrd0") {
  bw <- bw[1]
  if (is.character(bw)) {
    bw <- rlang::arg_match0(tolower(bw), c("nrd0", "nrd", "ucv", "bcv", "sj", "sj-ste", "sj-dpi"))
    bw <- violin_bw_rule(x, bw)
  }
  if (!is.numeric(bw) || bw <= 0 || !is.finite(bw)) {
    cli::cli_abort("{.arg bw} must be a finite, positive number.")
  }
  bw
}

# stats::density.default() as compute_density() calls it: finite x, equal
# weights `w` summing to 1, a numeric bandwidth.
violin_kde <- function(x, w, bw, adjust, kernel, n, from, to) {
  kernel <- match.arg(kernel, dens_kernels)
  n_user <- n
  n <- max(n, 512)
  if (n > 512) n <- 2^ceiling(log2(n))
  if (!is.finite(bw)) stop("non-finite 'bw'")
  bw <- adjust * bw
  if (bw <= 0) stop("'bw' is not positive.")
  if (!is.finite(from)) stop("non-finite 'from'")
  if (!is.finite(to)) stop("non-finite 'to'")
  lo <- from - 4 * bw
  up <- to + 4 * bw
  y <- density_bindist_raw(x, double(), integer(), c(0L, length(x)), -Inf, Inf, w[1], 1, 1,
                           lo, up, as.integer(n), TRUE)
  dens_finish(y, bw, kernel, n, n_user, lo, up, from, to)
}

violin_density <- function(x, w, from, to, bw = "nrd0", adjust = 1, kernel = "gaussian",
                           n = 512, bounds = c(-Inf, Inf)) {
  nx <- w_sum <- length(x)
  if (is.null(w)) {
    w <- rep(1 / nx, nx)
  } else {
    w_sum <- sum(w)
    w <- w / w_sum
  }
  sample_data <- violin_fit_bounds(bounds, x, w)
  x <- sample_data$x
  w <- sample_data$w
  w_sum <- sample_data$w_sum * w_sum
  nx <- length(x)
  if (nx < 2) {
    cli::cli_warn("Groups with fewer than two data points have been dropped.")
    return(summ_df(x = NA_real_, density = NA_real_, scaled = NA_real_, ndensity = NA_real_,
                   count = NA_real_, wdensity = NA_real_, n = NA_integer_, .size = 1))
  }
  bw <- violin_precompute_bw(x, bw)
  if (any(is.finite(bounds))) {
    bounds <- sort(bounds)
    range <- range(from, to)
    width <- diff(range)
    range[1] <- range[1] - width * as.numeric(is.finite(bounds[1]))
    range[2] <- range[2] + width * as.numeric(is.finite(bounds[2]))
    n <- n * (sum(is.finite(bounds)) + 1)
    dens <- violin_kde(x, w, bw, adjust, kernel, n, range[1], range[2])
    dens <- dens_reflect(dens, bounds, range[1], range[2])
  } else {
    dens <- violin_kde(x, w, bw, adjust, kernel, n, from, to)
  }
  summ_df(x = dens$x, density = dens$y, scaled = dens$y / max(dens$y, na.rm = TRUE),
          ndensity = dens$y / max(dens$y, na.rm = TRUE), count = dens$y * nx,
          wdensity = dens$y * w_sum, n = nx, .size = length(dens$x))
}

# StatYdensity$compute_group() (ggplot2 4.0) without weights, on the group's
# values from all rows (y) and its stand-in rows (data: their x range, number
# of distinct x values and first x are those of the full group).
violin_group <- function(self, data, scales, width = NULL, bw = "nrd0", adjust = 1,
                         kernel = "gaussian", trim = TRUE, na.rm = FALSE, drop = TRUE,
                         flipped_aes = FALSE, bounds = c(-Inf, Inf),
                         quantiles = c(0.25, 0.5, 0.75), ggfast_stash = NULL) {
  if (is.null(data$ggfast_cell)) {
    return(ggplot2::ggproto_parent(ggplot2::StatYdensity, self)$compute_group(
      data, scales, width = width, bw = bw, adjust = adjust, kernel = kernel, trim = trim,
      na.rm = na.rm, drop = drop, flipped_aes = flipped_aes, bounds = bounds,
      quantiles = quantiles))
  }
  st <- ggfast_stash
  j <- summ_lookup(st, summ_slot_key(data$PANEL[1L], data$group[1L]))
  off <- st$res$off
  y <- if (off[j + 1L] > off[j]) st$res$vals[(off[j] + 1):off[j + 1L]] else numeric()
  bins_record(st, "rust")
  if (length(y) < 2) {
    if (isTRUE(drop)) {
      cli::cli_warn(c(
        "Groups with fewer than two datapoints have been dropped.",
        i = paste0("Set {.code drop = FALSE} to consider such groups for position ",
                   "adjustment purposes.")))
      return(summ_df())
    }
    return(summ_df(x = data$x, n = length(y)))
  }
  range <- range(y, na.rm = TRUE)
  modifier <- if (trim) 0 else 3
  bw <- violin_calc_bw(y, bw)
  dens <- violin_density(y, NULL, from = range[1] - modifier * bw,
                         to = range[2] + modifier * bw, bw = bw, adjust = adjust,
                         kernel = kernel, bounds = bounds)
  dens$y <- dens$x
  if (vctrs::vec_unique_count(data$x) > 1) {
    dens$x <- mean(range(data$x))
    width <- diff(range(data$x)) * 0.9
  } else {
    dens$x <- vctrs::vec_rep(data$x[1], nrow(dens))
  }
  dens$width <- width
  if (!is.null(quantiles)) {
    if (!(all(quantiles >= 0) && all(quantiles <= 1))) {
      cli::cli_abort("{.arg quantiles} must be between 0 and 1.")
    }
    quants <- stats::quantile(y, probs = quantiles)
    quants <- summ_df(y = unname(quants), quantile = quantiles)
    for (var in setdiff(names(dens), names(quants))) {
      quants[[var]] <- stats::approx(dens$y, dens[[var]], xout = quants$y, ties = "ordered")$y
    }
    dens <- vctrs::vec_slice(dens, !dens$y %in% quants$y)
    dens <- vctrs::vec_c(dens, quants)
  }
  dens
}

# StatYdensity$compute_panel() (ggplot2 4.0), which passes its arguments to
# compute_group() by name: the same code, passing the stored values on too.
violin_panel <- function(self, data, scales, width = NULL, bw = "nrd0", adjust = 1,
                         kernel = "gaussian", trim = TRUE, na.rm = FALSE, scale = "area",
                         flipped_aes = FALSE, drop = TRUE, bounds = c(-Inf, Inf),
                         quantiles = c(0.25, 0.5, 0.75), ggfast_stash = NULL) {
  if (is.null(data$ggfast_cell)) {
    bins_record(ggfast_stash, "stock")
    return(ggplot2::ggproto_parent(ggplot2::StatYdensity, self)$compute_panel(
      data, scales, width = width, bw = bw, adjust = adjust, kernel = kernel, trim = trim,
      na.rm = na.rm, scale = scale, flipped_aes = flipped_aes, drop = drop, bounds = bounds,
      quantiles = quantiles))
  }
  data <- ggplot2::flip_data(data, flipped_aes)
  data <- ggplot2::ggproto_parent(ggplot2::Stat, self)$compute_panel(
    data, scales, width = width, bw = bw, adjust = adjust, kernel = kernel, trim = trim,
    na.rm = na.rm, drop = drop, bounds = bounds, quantiles = quantiles,
    ggfast_stash = ggfast_stash)
  if (!drop && any(data[["n"]] < 2)) {
    cli::cli_warn("Cannot compute density for groups with fewer than two datapoints.")
  }
  data$violinwidth <- switch(scale,
    area = data$density / max(data$density, na.rm = TRUE),
    count = data$density / max(data$density, na.rm = TRUE) * data[["n"]] / max(data[["n"]]),
    width = data$scaled)
  data$flipped_aes <- flipped_aes
  ggplot2::flip_data(data, flipped_aes)
}

StatYdensityFast <- ggplot2::ggproto(NULL, ggplot2::StatYdensity,
  ggfast_bins = "ydensity",
  dropped_aes = c(ggplot2::StatYdensity$dropped_aes, "ggfast_cell"),
  compute_layer = function(self, data, params, layout) {
    summ_compute_layer(ggplot2::StatYdensity, violin_precompute, self, data, params, layout)
  },
  compute_panel = violin_panel,
  compute_group = violin_group)

bins_stats <- c(bins_stats, list(ydensity = StatYdensityFast))

#' Violins whose densities are computed in Rust
#'
#' A drop-in for `geom_violin()`: the same violins and quantile lines,
#' computed faster on large data. Before ggplot2 processes the data, the
#' layer replaces it with a few rows per group and panel that give the scales
#' the same ranges and levels; each group's values are gathered from all rows
#' in Rust, in one pass, and `stat_ydensity()`'s code estimates the density
#' with the density layers' code (the linear binning of `stats::density()`
#' in Rust). See the
#' [internals article](https://ian-flores.github.io/ggfast/articles/internals.html#boxplots-violins-and-summaries).
#'
#' @section Same output as geom_violin():
#' The layer data equals that of `geom_violin()` with the same arguments:
#' `bw` (a number or any rule, computed by R's own functions on each
#' group's values), `adjust`, `kernel`, `trim`, `bounds`, `scale` (`"area"`,
#' `"count"`, `"width"`), `quantiles`, `drop`, orientation, discrete or
#' continuous positions, dodged fill groups, facets, transformed scales and
#' the same warnings. The density is `stats::density()`'s, computed by the
#' same code as [geom_density_fast()]: its binning step adds the same terms
#' in Rust in another order, so the layer data equals `geom_violin()`'s up
#' to rounding (within 1e-9 of each numeric column's largest value; 0 to
#' about 1e-15 measured). Quantile lines, bandwidths and ranges are computed
#' by R's own functions on each group's values and are exact.
#'
#' Weighted violins (`aes(weight = )`) and layers the reduction cannot model
#' exactly (position scale limits, a scale `na.value`, a binned position
#' scale, a continuous aesthetic other than x, y and group) are computed by
#' ggplot2's own code, with one message.
#'
#' @inheritParams ggplot2::geom_violin
#' @inheritParams geom_histogram_fast
#' @param stat The statistical transformation. Only the default,
#'   `"ydensity"`, is computed by `ggfast`; with any other stat the layer is
#'   [ggplot2::geom_violin()]'s, with a message.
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
#'     palette.fill.discrete = c("#bf5a36", "#7c8a4e", "#3f5d72", "#d4a03c")))}
#' library(ggplot2)
#' set.seed(1)
#' n <- 2e5
#' d <- data.frame(dose = sample(c("low", "mid", "high"), n, TRUE))
#' d$response <- rnorm(n, mean = match(d$dose, c("low", "mid", "high")),
#'                     sd = 0.5 + (d$dose == "mid"))
#' ggplot(d, aes(dose, response)) +
#'   geom_violin_fast(quantile.linetype = 1)
#'
#' # Same layer data as geom_violin()
#' p <- ggplot(d, aes(dose, response)) + geom_violin()
#' q <- ggplot(d, aes(dose, response)) + geom_violin_fast()
#' all.equal(layer_data(p), layer_data(q))
#' \dontshow{ggplot2::theme_set(.old_theme)}
#' @export
geom_violin_fast <- function(mapping = NULL, data = NULL, stat = "ydensity",
                             position = "dodge", ..., trim = TRUE, bounds = c(-Inf, Inf),
                             quantile.colour = NULL, quantile.color = NULL,
                             quantile.linetype = 0L, quantile.linewidth = NULL,
                             scale = "area", na.rm = FALSE, orientation = NA,
                             show.legend = NA, inherit.aes = TRUE) {
  data <- source_arg(data)
  base <- ggplot2::geom_violin(
    mapping = mapping, data = data, stat = stat, position = position, ..., trim = trim,
    bounds = bounds, quantile.colour = quantile.colour, quantile.color = quantile.color,
    quantile.linetype = quantile.linetype, quantile.linewidth = quantile.linewidth,
    scale = scale, na.rm = na.rm, orientation = orientation, show.legend = show.legend,
    inherit.aes = inherit.aes)
  if (!identical(base$stat, ggplot2::StatYdensity)) {
    inform_once("violin_stat", paste(
      "{.fn geom_violin_fast} computes only with {.code stat = \"ydensity\"};",
      "other stats are drawn by {.fn geom_violin}."))
    return(base)
  }
  if (!bins_ok("ydensity")) {
    bins_fallback("geom_violin_fast", "geom_violin")
    return(base)
  }
  bins_fast_layer(base, "ydensity", "LayerViolinFast", "geom_violin_fast")
}
