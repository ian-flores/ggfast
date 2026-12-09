# stat_summary_fast(): stat_summary() with the named summaries people use on
# large data computed in Rust. See summaries.R for the reduction.

summ_base_funs <- function() {
  list(mean = base::mean, median = stats::median, min = base::min, max = base::max,
       sum = base::sum, length = base::length)
}

summ_data_funs <- function() {
  list(mean_se = ggplot2::mean_se, mean_sdl = ggplot2::mean_sdl,
       mean_cl_normal = ggplot2::mean_cl_normal, median_hilow = ggplot2::median_hilow)
}

# The name of a supported function given as a function or a name, or NULL.
summ_fun_name <- function(f, funs) {
  if (is.character(f)) {
    if (length(f) == 1L && !is.na(f) && f %in% names(funs)) return(f)
    return(NULL)
  }
  if (!is.function(f)) return(NULL)
  for (nm in names(funs)) if (identical(f, funs[[nm]])) return(nm)
  NULL
}

summ_scalar <- function(x, lo = -Inf, hi = Inf) {
  is.numeric(x) && length(x) == 1L && is.finite(x) && x >= lo && x <= hi
}

# What stat_summary() computes, from the layer's stat parameters, if every
# part is supported; else NULL (the stock stat calls the functions).
#   type "data": fun.data `fn` with arguments `args`; type "fun": the names
#   of fun.min, fun and fun.max ("none" when not given). `flags` and `probs`
#   are what summary_stats_raw() computes.
summ_spec <- function(p) {
  args <- p$fun.args %||% list()
  if (!is.list(args)) return(NULL)
  if (length(args) && (is.null(names(args)) || any(!nzchar(names(args))))) return(NULL)
  if (!is.null(p$fun.data)) {
    fn <- summ_fun_name(p$fun.data, summ_data_funs())
    if (is.null(fn)) return(NULL)
    ok_args <- switch(fn, mean_se = "mult", mean_sdl = "mult",
                      mean_cl_normal = c("mult", "conf.int"), median_hilow = "conf.int")
    if (!all(names(args) %in% ok_args)) return(NULL)
    if (!is.null(args$mult) && !summ_scalar(args$mult)) return(NULL)
    if (!is.null(args$conf.int) && !summ_scalar(args$conf.int, 0, 1)) return(NULL)
    # the Hmisc summaries call Hmisc (the stock stat stops without it)
    if (fn != "mean_se" && !nzchar(system.file(package = "Hmisc"))) return(NULL)
    probs <- double()
    flags <- switch(fn, mean_se = 3L, mean_sdl = 4L, mean_cl_normal = 4L, median_hilow = 8L)
    if (fn == "median_hilow") {
      ci <- args$conf.int %||% 0.95
      probs <- c(0.5, (1 - ci) / 2, (1 + ci) / 2)
    }
    return(list(type = "data", fn = fn, args = args, flags = flags, probs = probs))
  }
  if (is.null(p$fun) && is.null(p$fun.min) && is.null(p$fun.max)) {
    # make_summary_fun() defaults to mean_se()
    return(list(type = "data", fn = "mean_se", args = list(), flags = 3L, probs = double()))
  }
  if (length(args)) return(NULL)
  fs <- lapply(list(min = p$fun.min, y = p$fun, max = p$fun.max), function(f) {
    if (is.null(f)) "none" else summ_fun_name(f, summ_base_funs())
  })
  if (any(vapply(fs, is.null, TRUE))) return(NULL)
  fs <- unlist(fs)
  flags <- (if (any(fs == "mean")) 1L else 0L) + (if (any(fs == "median")) 8L else 0L)
  list(type = "fun", funs = fs, flags = flags, probs = double())
}

# Every group's summaries in one Rust pass over all rows (summ_compute_layer()).
sum_precompute <- function(data, params, stash) {
  flipped <- isTRUE(params$flipped_aes)
  if (!identical(flipped, stash$flipped)) {
    compat_abort("stat_summary()'s orientation is not the one the reduction assumed")
  }
  ka <- if (flipped) "y" else "x"
  va <- if (flipped) "x" else "y"
  spec <- stash$spec
  if (is.null(spec) || is.null(stash$vals[[va]]) || !is.double(data[[va]])) {
    compat_abort("the summarised values were not stored as numbers")
  }
  key_cont <- ka %in% stash$axes
  sl <- summ_slots(data, stash, if (key_cont) character() else ka)
  res <- summary_stats_raw(stash$vals[[va]], if (key_cont) stash$vals[[ka]] else double(),
                           stash$cell, sl$cell_slot, length(sl$keys), as.double(spec$probs),
                           spec$flags, TRUE)
  stash$res_keys <- if (key_cont) {
    paste(sl$keys[res$slot], sprintf("%a", res$key + 0))
  } else {
    sl$keys[res$slot]
  }
  stash$res <- res
  invisible()
}

summ_df <- function(...) vctrs::data_frame(..., .name_repair = "minimal")

# The data frame the stock summary function returns for summary j, from the
# Rust results: the same arithmetic as mean_se(), Hmisc's smean.sdl(),
# smean.cl.normal() and smedian.hilow(), and median() (the mean of the two
# middle order statistics, computed by mean() itself).
summ_row <- function(spec, res, j) {
  n <- res$n[j]
  if (spec$type == "data") {
    a <- spec$args
    switch(spec$fn,
      mean_se = {
        mult <- a$mult %||% 1
        v <- if (n < 2L) NA_real_ else res$ss[j] / (n - 1)
        mean <- res$mean[j]
        se <- mult * sqrt(v / n)
        summ_df(y = mean, ymin = mean - se, ymax = mean + se, .size = 1)
      },
      mean_sdl = {
        mult <- a$mult %||% 2
        xbar <- res$sum[j] / n
        sd <- sqrt(res$ss_h[j] / (n - 1))
        summ_df(y = xbar, ymin = xbar - mult * sd, ymax = xbar + mult * sd)
      },
      mean_cl_normal = {
        if (n < 2L) {
          # mean() of one value is that value
          summ_df(y = res$min[j], ymin = NA_real_, ymax = NA_real_)
        } else {
          conf.int <- a$conf.int %||% 0.95
          mult <- a$mult %||% stats::qt((1 + conf.int) / 2, n - 1)
          xbar <- res$sum[j] / n
          se <- sqrt(res$ss_h[j] / n / (n - 1))
          summ_df(y = xbar, ymin = xbar - mult * se, ymax = xbar + mult * se)
        }
      },
      median_hilow = {
        q <- res$q[(3L * j - 2L):(3L * j)]
        summ_df(y = q[1], ymin = q[2], ymax = q[3])
      })
  } else {
    val <- function(f) {
      switch(f,
        none = NA_real_,
        mean = res$mean[j],
        median = if (n %% 2L == 1L) res$med_lo[j] else mean(c(res$med_lo[j], res$med_hi[j])),
        min = res$min[j],
        max = res$max[j],
        sum = res$sum[j],
        length = n)
    }
    summ_df(ymin = val(spec$funs[["min"]]), y = val(spec$funs[["y"]]),
            ymax = val(spec$funs[["max"]]))
  }
}

# StatSummary$compute_panel() (ggplot2's own code) on the stand-in rows, with
# a summary function that returns the precomputed summary of each group and
# x instead of summarising the stand-in rows.
sum_panel <- function(self, data, scales, fun = NULL, na.rm = FALSE, flipped_aes = FALSE,
                      ggfast_stash = NULL) {
  parent <- ggplot2::ggproto_parent(ggplot2::StatSummary, self)
  if (is.null(data$ggfast_cell)) {
    bins_record(ggfast_stash, "stock")
    return(parent$compute_panel(data, scales, fun = fun, na.rm = na.rm,
                                flipped_aes = flipped_aes))
  }
  st <- ggfast_stash
  spec <- st$spec
  res <- st$res
  look <- function(df) {
    j <- summ_lookup(st, summ_slot_key(df$PANEL[1L], df$group[1L], list(df$x[1L])))
    summ_row(spec, res, j)
  }
  bins_record(st, "rust")
  parent$compute_panel(data, scales, fun = look, na.rm = na.rm, flipped_aes = flipped_aes)
}

StatSummaryFast <- ggplot2::ggproto(NULL, ggplot2::StatSummary,
  ggfast_bins = "summary",
  dropped_aes = c(ggplot2::StatSummary$dropped_aes, "ggfast_cell"),
  compute_layer = function(self, data, params, layout) {
    summ_compute_layer(ggplot2::StatSummary, sum_precompute, self, data, params, layout)
  },
  compute_panel = sum_panel)

bins_stats <- c(bins_stats, list(summary = StatSummaryFast))

#' Summaries of y at each x, computed in Rust
#'
#' A drop-in for `stat_summary()` for the summaries used on large data:
#' `fun.data = mean_se` (the default), `mean_sdl`, `mean_cl_normal` and
#' `median_hilow`, and `fun`, `fun.min` and `fun.max` given as `mean`,
#' `median`, `min`, `max`, `sum` or `length` (the functions themselves or
#' their names). These are computed from all rows in Rust, in one parallel
#' pass over all groups; before ggplot2 processes the data, the layer
#' replaces it with one row per group, x value and panel. See the
#' [internals article](https://ian-flores.github.io/ggfast/articles/internals.html#boxplots-violins-and-summaries).
#'
#' @section Same output as stat_summary():
#' The layer data equals that of `stat_summary()` with the same arguments,
#' with discrete or continuous x, orientation, groups, facets with fixed or
#' free scales, transformed scales, `fun.args` (`mult` and `conf.int`, as
#' the summary functions take them) and the same "Removed n rows" warnings.
#' Minima, maxima, medians, quantiles (`median_hilow`) and counts are
#' identical: they are selected values, and the median of an even number of
#' values is `mean()` of the same two values. Means, sums, variances and
#' what is computed from them are sums of doubles: the layer adds them with
#' compensated (Neumaier) summation, accurate to a few units in the last
#' place whatever the number of rows, and computes the mean as `mean()`
#' does (the sum divided by n, then the mean of the residuals added). R
#' adds in extended precision on x86 and in double precision elsewhere, so
#' its own error grows with the number of rows; the two agree to about
#' 1e-12 relative on the data in the tests and the benchmarks (see
#' `vignette("benchmarks", package = "ggfast")`), not to the last bit.
#'
#' Any other summary (your own function, a formula, other `fun.args`) is
#' computed by `stat_summary()` itself on the full data, without a message:
#' the layer then gains nothing. `mean_sdl`, `mean_cl_normal` and
#' `median_hilow` call the Hmisc package in ggplot2; without Hmisc
#' installed they are left to `stat_summary()` too. A weight, a continuous
#' aesthetic other than x and y, or position scale limits also leave the
#' layer to `stat_summary()`, with one message.
#'
#' @inheritParams ggplot2::stat_summary
#' @inheritParams geom_histogram_fast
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
#'     palette.colour.discrete = c("#bf5a36", "#7c8a4e", "#3f5d72", "#d4a03c")))}
#' library(ggplot2)
#' set.seed(1)
#' n <- 2e5
#' d <- data.frame(
#'   hour = sample(0:23, n, TRUE),
#'   line = sample(c("A", "B"), n, TRUE)
#' )
#' d$wait <- rgamma(n, shape = 2 + (d$line == "B"), rate = 1 + sin(d$hour / 4))
#'
#' # Mean and standard error per hour and line
#' ggplot(d, aes(hour, wait, colour = line)) +
#'   stat_summary_fast()
#'
#' # Median with the range, drawn as a line and a ribbon
#' ggplot(d, aes(hour, wait, colour = line, fill = line)) +
#'   stat_summary_fast(fun = median, fun.min = min, fun.max = max,
#'                     geom = "ribbon", alpha = 0.2, colour = NA) +
#'   stat_summary_fast(fun = median, geom = "line")
#'
#' # Same layer data as stat_summary() (means to about 1e-12)
#' p <- ggplot(d, aes(hour, wait)) + stat_summary(fun = median)
#' q <- ggplot(d, aes(hour, wait)) + stat_summary_fast(fun = median)
#' identical(layer_data(p), layer_data(q))
#' \dontshow{ggplot2::theme_set(.old_theme)}
#' @export
stat_summary_fast <- function(mapping = NULL, data = NULL, geom = "pointrange",
                              position = "identity", ..., fun.data = NULL, fun = NULL,
                              fun.max = NULL, fun.min = NULL, fun.args = list(),
                              na.rm = FALSE, orientation = NA, show.legend = NA,
                              inherit.aes = TRUE) {
  data <- source_arg(data)
  base <- ggplot2::stat_summary(
    mapping = mapping, data = data, geom = geom, position = position, ...,
    fun.data = fun.data, fun = fun, fun.max = fun.max, fun.min = fun.min,
    fun.args = fun.args, na.rm = na.rm, orientation = orientation,
    show.legend = show.legend, inherit.aes = inherit.aes)
  if (!bins_ok("summary")) {
    bins_fallback("stat_summary_fast", "stat_summary")
    return(base)
  }
  bins_fast_layer(base, "summary", "LayerSummaryFast", "stat_summary_fast")
}
