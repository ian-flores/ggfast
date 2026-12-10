# geom_boxplot_fast(): stat_boxplot() with the per-group work in Rust. See
# summaries.R for the reduction.

# Every group's statistics in one Rust pass over all rows (summ_compute_layer()).
box_precompute <- function(data, params, stash) {
  flipped <- isTRUE(params$flipped_aes)
  va <- if (flipped) "x" else "y"
  pa <- if (flipped) "y" else "x"
  v <- stash$vals[[va]]
  if (is.null(v) || !is.double(data[[va]])) {
    compat_abort("the boxplot values were not stored as numbers")
  }
  sl <- summ_slots(data, stash)
  coef <- params$coef %||% 1.5
  stash$res <- boxplot_stats_raw(v, stash$vals[[pa]] %||% double(), stash$cell,
                                 sl$cell_slot, length(sl$keys), as.double(coef), TRUE)
  stash$res_keys <- sl$keys
  invisible()
}

# StatBoxplot$setup_params() takes the default width from resolution() of all
# x values; with stand-in rows that is recomputed from the stored values of a
# continuous x (ggplot2's own resolution(), on the same values).
box_setup_params <- function(self, data, params) {
  width <- params$width
  out <- ggplot2::ggproto_parent(ggplot2::StatBoxplot, self)$setup_params(data, params)
  stash <- params$ggfast_stash
  if (is.null(width) && !is.null(data$ggfast_cell) && is.environment(stash)) {
    pa <- if (isTRUE(out$flipped_aes)) "y" else "x"
    full <- stash$vals[[pa]]
    x <- data[[pa]]
    if (!is.null(full) && is.double(x) && !inherits(x, "mapped_discrete")) {
      out$width <- ggplot2::resolution(full, discrete = TRUE) * 0.75
    }
  }
  out
}

# StatBoxplot$compute_group() (ggplot2 4.0) without weights, with the
# quantiles, outliers and counts taken from the Rust pass; the rest is the
# same code on the group's stand-in rows (whose x range and distinct x values
# are those of the full group).
box_group <- function(self, data, scales, width = NULL, na.rm = FALSE, coef = 1.5,
                      flipped_aes = FALSE, quantile.type = 7, ggfast_stash = NULL) {
  if (is.null(data$ggfast_cell)) {
    bins_record(ggfast_stash, "stock")
    return(ggplot2::ggproto_parent(ggplot2::StatBoxplot, self)$compute_group(
      data, scales, width = width, na.rm = na.rm, coef = coef, flipped_aes = flipped_aes,
      quantile.type = quantile.type))
  }
  st <- ggfast_stash
  j <- summ_lookup(st, summ_slot_key(data$PANEL[1L], data$group[1L]))
  res <- st$res
  data <- ggplot2::flip_data(data, flipped_aes)
  stats <- res$stats[(5L * j - 4L):(5L * j)]
  names(stats) <- c("ymin", "lower", "middle", "upper", "ymax")
  iqr <- diff(stats[c(2, 4)])
  if (length(data$width) > 0L) {
    width <- data$width[1L]
  } else if (vctrs::vec_unique_count(data$x) > 1) {
    width <- diff(range(data$x)) * 0.9
  }
  df <- vctrs::data_frame(!!!as.list(stats), .name_repair = "minimal")
  out <- if (res$out_off[j + 1L] > res$out_off[j]) {
    res$out[(res$out_off[j] + 1L):res$out_off[j + 1L]]
  } else {
    numeric()
  }
  df$outliers <- list(out)
  n <- res$n[j]
  df$notchupper <- df$middle + 1.58 * iqr / sqrt(n)
  df$notchlower <- df$middle - 1.58 * iqr / sqrt(n)
  df$x <- if (is.factor(data$x)) data$x[1] else mean(range(data$x))
  df$width <- width
  df$relvarwidth <- sqrt(n)
  df$flipped_aes <- flipped_aes
  bins_record(st, "rust")
  ggplot2::flip_data(df, flipped_aes)
}

StatBoxplotFast <- ggplot2::ggproto(NULL, ggplot2::StatBoxplot,
  ggfast_bins = "boxplot",
  dropped_aes = c(ggplot2::StatBoxplot$dropped_aes, "ggfast_cell"),
  setup_params = box_setup_params,
  compute_layer = function(self, data, params, layout) {
    summ_compute_layer(ggplot2::StatBoxplot, box_precompute, self, data, params, layout)
  },
  compute_group = box_group)

bins_stats <- c(bins_stats, list(boxplot = StatBoxplotFast))

#' Fast boxplot layer for large data
#'
#' A drop-in for [ggplot2::geom_boxplot()]: the same boxes, whiskers,
#' outliers and notches, computed from every row in Rust. `layer_data()` is
#' identical to `geom_boxplot()`'s.
#'
#' ggplot2's own code computes the boxes, with a message, for weighted
#' boxplots, `quantile.type` other than 7, position scale limits, a scale
#' `na.value` or a binned position scale.
#'
#' Every outlier is still drawn, as with `geom_boxplot()`. With many groups
#' and heavy tails that drawing is most of the time; `outliers = FALSE`
#' leaves them out.
#'
#' @inheritParams ggplot2::geom_boxplot
#' @inheritParams geom_histogram_fast
#' @param stat The statistical transformation. Only the default,
#'   `"boxplot"`, is computed by `ggfast`; with any other stat the layer is
#'   [ggplot2::geom_boxplot()]'s, with a message.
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
#' d <- data.frame(
#'   site = sample(c("north", "south", "east", "west"), n, TRUE),
#'   year = sample(c("2023", "2024"), n, TRUE)
#' )
#' d$value <- rlnorm(n, meanlog = as.integer(factor(d$site)) / 4)
#' ggplot(d, aes(site, value)) +
#'   geom_boxplot_fast()
#'
#' # Dodged by a fill group, as with geom_boxplot()
#' ggplot(d, aes(site, value, fill = year)) +
#'   geom_boxplot_fast(outlier.alpha = 0.2) +
#'   scale_y_log10()
#'
#' # Same layer data as geom_boxplot()
#' p <- ggplot(d, aes(site, value)) + geom_boxplot()
#' q <- ggplot(d, aes(site, value)) + geom_boxplot_fast()
#' identical(layer_data(p), layer_data(q))
#' \dontshow{ggplot2::theme_set(.old_theme)}
#' @export
geom_boxplot_fast <- function(mapping = NULL, data = NULL, stat = "boxplot",
                              position = "dodge2", ..., outliers = TRUE,
                              outlier.colour = NULL, outlier.color = NULL,
                              outlier.fill = NULL, outlier.shape = NULL,
                              outlier.size = NULL, outlier.stroke = 0.5,
                              outlier.alpha = NULL, whisker.colour = NULL,
                              whisker.color = NULL, whisker.linetype = NULL,
                              whisker.linewidth = NULL, staple.colour = NULL,
                              staple.color = NULL, staple.linetype = NULL,
                              staple.linewidth = NULL, median.colour = NULL,
                              median.color = NULL, median.linetype = NULL,
                              median.linewidth = NULL, box.colour = NULL,
                              box.color = NULL, box.linetype = NULL,
                              box.linewidth = NULL, notch = FALSE, notchwidth = 0.5,
                              staplewidth = 0, varwidth = FALSE, na.rm = FALSE,
                              orientation = NA, show.legend = NA, inherit.aes = TRUE) {
  data <- source_arg(data)
  base <- ggplot2::geom_boxplot(
    mapping = mapping, data = data, stat = stat, position = position, ...,
    outliers = outliers, outlier.colour = outlier.colour, outlier.color = outlier.color,
    outlier.fill = outlier.fill, outlier.shape = outlier.shape, outlier.size = outlier.size,
    outlier.stroke = outlier.stroke, outlier.alpha = outlier.alpha,
    whisker.colour = whisker.colour, whisker.color = whisker.color,
    whisker.linetype = whisker.linetype, whisker.linewidth = whisker.linewidth,
    staple.colour = staple.colour, staple.color = staple.color,
    staple.linetype = staple.linetype, staple.linewidth = staple.linewidth,
    median.colour = median.colour, median.color = median.color,
    median.linetype = median.linetype, median.linewidth = median.linewidth,
    box.colour = box.colour, box.color = box.color, box.linetype = box.linetype,
    box.linewidth = box.linewidth, notch = notch, notchwidth = notchwidth,
    staplewidth = staplewidth, varwidth = varwidth, na.rm = na.rm,
    orientation = orientation, show.legend = show.legend, inherit.aes = inherit.aes)
  if (!identical(base$stat, ggplot2::StatBoxplot)) {
    inform_once("boxplot_stat", paste(
      "{.fn geom_boxplot_fast} computes only with {.code stat = \"boxplot\"};",
      "other stats are drawn by {.fn geom_boxplot}."))
    return(base)
  }
  if (!bins_ok("boxplot")) {
    bins_fallback("geom_boxplot_fast", "geom_boxplot")
    return(base)
  }
  bins_fast_layer(base, "boxplot", "LayerBoxplotFast", "geom_boxplot_fast")
}
