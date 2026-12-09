# Count layers: geom_bar_fast() (stat_count()) and geom_count_fast()
# (stat_sum()).
#
# These reuse the machinery of the binned layers (bins.R): a ggproto child
# of the stock stat (same class) and a setup_layer() reduction that hands
# ggplot2 a few stand-in rows. Here there are no bins to compute: the stat
# sums weights per distinct position, so the reduction keeps one stand-in
# row per cell (group x panel x discrete aesthetics) and distinct position
# (x for stat_count(), x and y for stat_sum()), counted in Rust
# (count_prep_raw()), plus every row with a missing or infinite position
# (ggplot2 removes and reports those rows) and per distinct position the
# first row whose weight differs from its first row's (so the same columns
# are constant within each group: groups are unions of these keys). The
# stand-in rows keep their own values, so ggplot2 trains the scales on the
# same set of values and levels and computes the same bar width
# (resolution() depends only on the distinct values). Each stand-in row
# carries its index in the hidden aesthetic ggfast_cell; the stat replaces
# the weights of the stand-in rows by the sums the reduction computed (the
# first row of a key carries the sum, the other stand-in rows 0) and runs
# ggplot2's own compute_group() / compute_panel() on them. See contract C14
# in compat-ggplot2.R.

# Integer codes of a discrete position, one per distinct value (NA too), as
# doubles for count_prep_raw(). Rows with the same value land at the same
# position after the scale maps them.
count_codes <- function(v) {
  if (is.factor(v)) {
    i <- as.integer(v)
    i[is.na(i)] <- 0L
    return(as.double(i))
  }
  as.double(vctrs::vec_group_id(v))
}

# A position as the stat will see it, or NULL when the reduction cannot model
# it exactly: continuous values as bins_position() gives them (transformed);
# discrete values as codes (`codes`), unless the scale has limits (values
# outside them become NA and every such row is reported) or drops NA
# (na.translate = FALSE) while there are NA values.
count_position <- function(plot, aes, v, codes = count_codes) {
  sc <- compat_get_scale(plot, aes)
  if (is_discrete_vec(v)) {
    if (!is.null(sc)) {
      if (!inherits(sc, "ScaleDiscrete") || !compat_scale_limits_unset(sc)) return(NULL)
      if (!compat_scale_na_translate(sc) && anyNA(v)) return(NULL)
    }
    return(list(vals = codes(v, aes), continuous = FALSE))
  }
  if (!is.null(sc) && inherits(sc, "ScaleDiscrete")) return(NULL)
  vals <- bins_position(plot, aes, v)
  if (is.null(vals)) return(NULL)
  list(vals = vals, continuous = TRUE)
}

# The counted positions, weights and cell keys of `data` for kind "count"
# (stat_count()) or "sum" (stat_sum()), or NULL when the reduction cannot
# model the layer exactly. `codes(v, aes)` codes a discrete position.
count_eval <- function(self, data, plot, kind, nm, codes = function(v, aes) count_codes(v)) {
  n <- nrow(data)
  m <- self$computed_mapping
  if (kind == "count") {
    axes <- intersect(c("x", "y"), nm)
    # both or neither: ggplot2's own error
    if (length(axes) != 1L) return(NULL)
  } else {
    axes <- c("x", "y")
    if (!all(axes %in% nm)) return(NULL)
  }
  vals <- list()
  continuous <- character()
  for (a in axes) {
    v <- eval_mapped(m[[a]], data)
    if (length(v) != n) return(NULL)
    pos <- count_position(plot, a, v, codes)
    if (is.null(pos)) return(NULL)
    vals[[a]] <- pos$vals
    if (pos$continuous) continuous <- c(continuous, a)
  }
  w <- NULL
  if ("weight" %in% nm) {
    w <- eval_mapped(m$weight, data)
    if (is_discrete_vec(w) || !is.numeric(w) || is.object(w) || !length(w) %in% c(1L, n)) {
      return(NULL)
    }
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
  list(axes = axes, vals = vals, continuous = continuous, w = w,
       keys = c(keys, facet_columns(plot, data)))
}

# TRUE when integer weights would make ggplot2's integer sum overflow.
count_overflow <- function(w) {
  is.integer(w) && sum(abs(as.double(w))) > .Machine$integer.max
}

# The reduction for kind "count" (stat_count()) or "sum" (stat_sum()),
# called by bins_reduce() with the names of the mapped aesthetics that are
# evaluated before the stat (`nm`). Returns the data unchanged when it
# cannot be modelled exactly; the stat then counts the full data.
count_reduce <- function(self, data, plot, kind, nm) {
  n <- nrow(data)
  ev <- count_eval(self, data, plot, kind, nm)
  if (is.null(ev)) return(data)
  vals <- ev$vals
  w <- ev$w
  # an integer sum ggplot2 would overflow: let ggplot2 count
  if (count_overflow(w)) return(data)
  cid <- combine_ids(ev$keys, n)
  prep <- count_prep_raw(vals[[ev$axes[1]]], if (kind == "sum") vals[[ev$axes[2]]] else double(),
                         cid$id, as.integer(cid$n),
                         if (is.null(w)) double() else as.double(w), TRUE)
  count_standins(self, data, prep$standin, prep$sum, vals, ev$continuous, is.integer(w),
                 as.integer(cid$n))
}

# The stand-in rows `standin` of `data` with the sums they carry; records
# what the stat needs.
count_standins <- function(self, data, standin, sums, vals, continuous, w_int, n_cells) {
  stash <- self$ggfast_bins
  lay <- attr(data, "layout")
  out <- vctrs::vec_slice(data, standin)
  out$.ggfast_cell <- seq_along(standin)
  attr(out, "layout") <- lay
  key <- as.character(out$.ggfast_cell)
  for (a in continuous) {
    v <- vals[[a]][standin]
    key <- paste(key, ifelse(is.finite(v), sprintf("%a", v),
                             ifelse(is.na(v), "NA", ifelse(v > 0, "Inf", "-Inf"))))
  }
  stash$axes <- continuous
  stash$sums <- sums
  # ggplot2 keeps integer weights integer (stat_count() then gives integer
  # counts)
  stash$w_int <- w_int
  stash$standin_key <- key
  stash$mode <- "reduced"
  stash$n_out <- nrow(out)
  stash$n_cells <- n_cells
  mapping <- self$computed_mapping
  self$ggfast_mapping <- mapping
  mapping$ggfast_cell <- rlang::new_quosure(quote(.ggfast_cell), emptyenv())
  self$computed_mapping <- mapping
  out
}

# The weights the stock stat should sum for the stand-in rows in `data`.
count_weights <- function(data, stash) {
  s <- stash$sums[data$ggfast_cell]
  if (anyNA(s)) compat_abort("a stand-in row without its count")
  if (isTRUE(stash$w_int)) s <- as.integer(s)
  s
}

count_group <- function(self, data, scales, width = NULL, flipped_aes = FALSE,
                        ggfast_stash = NULL) {
  parent <- ggplot2::ggproto_parent(ggplot2::StatCount, self)
  if (!is.null(data$ggfast_cell)) {
    data$weight <- count_weights(data, ggfast_stash)
    bins_record(ggfast_stash, "rust")
  }
  parent$compute_group(data, scales, width = width, flipped_aes = flipped_aes)
}

StatCountFast <- ggplot2::ggproto(NULL, ggplot2::StatCount,
  ggfast_bins = "count",
  dropped_aes = c(ggplot2::StatCount$dropped_aes, "ggfast_cell"),
  compute_layer = bins_compute_layer(ggplot2::StatCount),
  compute_group = count_group)

count_sum_panel <- function(self, data, scales, ggfast_stash = NULL) {
  if (!is.null(data$ggfast_cell)) {
    data$weight <- count_weights(data, ggfast_stash)
    data$ggfast_cell <- NULL
    bins_record(ggfast_stash, "rust")
  }
  ggplot2::ggproto_parent(ggplot2::StatSum, self)$compute_panel(data, scales)
}

StatSumFast <- ggplot2::ggproto(NULL, ggplot2::StatSum,
  ggfast_bins = "sum",
  dropped_aes = c(ggplot2::StatSum$dropped_aes, "ggfast_cell"),
  compute_layer = bins_compute_layer(ggplot2::StatSum),
  compute_panel = count_sum_panel)

bins_stats <- c(bins_stats, list(count = StatCountFast, sum = StatSumFast))

# ---------------------------------------------------------------------------
# Constructors
# ---------------------------------------------------------------------------

#' Bar chart of counts that counts in Rust
#'
#' A drop-in for `geom_bar()`: the same bars, computed faster on large data.
#' `stat_count()` is already vectorised; most of the time `geom_bar()`
#' spends on large data goes into ggplot2 evaluating, transforming, mapping
#' and splitting every row before the stat sums them. This layer counts the
#' rows per position, group and panel in Rust and hands ggplot2 one row per
#' distinct position, group and panel instead; `stat_count()` then sums the
#' counts those rows carry. See the
#' [internals article](https://ian-flores.github.io/ggfast/articles/internals.html#bars-and-counts).
#'
#' @section Same output as geom_bar():
#' The layer data (`layer_data()`) equals that of `geom_bar()` with the same
#' arguments: `count`, `prop`, `width` (given or computed from the data),
#' `just`, orientation, positions (`"stack"`, `"dodge"`, `"dodge2"`,
#' `"fill"`, `"identity"`), groups and discrete `fill` or `colour`, facets
#' with fixed or free scales, after-stat mappings such as
#' `aes(y = after_stat(prop))`, and the same warnings (e.g. "Removed n rows"
#' for missing or infinite continuous x). x can be a factor (unused levels
#' kept or dropped as the scale says), character, logical (with an NA
#' level), integer, numeric or Date, also on a transformed scale.
#' Unweighted counts and counts with integer weights are exact; weighted
#' counts are sums of doubles and can differ from ggplot2's in the last
#' bits, because the order of the additions differs.
#'
#' What changes the method, not the result: with discrete scale limits,
#' `na.translate = FALSE` and missing x, continuous scale limits, a scale
#' `na.value`, a binned position scale, `stage()`, a continuous aesthetic
#' other than x / y / weight / group, weights that are not all finite, or
#' an x of another class, the data is not reduced and ggplot2 counts every
#' row as usual.
#'
#' @inheritParams ggplot2::geom_bar
#' @inheritParams geom_histogram_fast
#' @param stat The statistical transformation. Only the default, `"count"`,
#'   is counted by `ggfast`; with any other stat the layer is
#'   [ggplot2::geom_bar()]'s, with a message.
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
#'   grade = sample(c("A", "B", "C", "D"), n, TRUE, prob = c(2, 4, 3, 1)),
#'   term = sample(c("spring", "fall"), n, TRUE)
#' )
#' ggplot(d, aes(grade)) +
#'   geom_bar_fast()
#'
#' # Dodged by a fill group, as with geom_bar()
#' ggplot(d, aes(grade, fill = term)) +
#'   geom_bar_fast(position = "dodge")
#'
#' # Same layer data as geom_bar()
#' p <- ggplot(d, aes(grade, fill = term)) + geom_bar()
#' q <- ggplot(d, aes(grade, fill = term)) + geom_bar_fast()
#' identical(layer_data(p), layer_data(q))
#' \dontshow{ggplot2::theme_set(.old_theme)}
#' @export
geom_bar_fast <- function(mapping = NULL, data = NULL, stat = "count", position = "stack",
                          ..., just = 0.5, lineend = "butt", linejoin = "mitre",
                          na.rm = FALSE, show.legend = NA, inherit.aes = TRUE) {
  data <- source_arg(data)
  base <- ggplot2::geom_bar(
    mapping = mapping, data = data, stat = stat, position = position, ..., just = just,
    lineend = lineend, linejoin = linejoin, na.rm = na.rm, show.legend = show.legend,
    inherit.aes = inherit.aes)
  if (!identical(base$stat, ggplot2::StatCount)) {
    inform_once("bar_stat", paste(
      "{.fn geom_bar_fast} counts only with {.code stat = \"count\"};",
      "other stats are drawn by {.fn geom_bar}."))
    return(base)
  }
  if (!bins_ok("count")) {
    bins_fallback("geom_bar_fast", "geom_bar")
    return(base)
  }
  bins_fast_layer(base, "count", "LayerBarFast", "geom_bar_fast")
}

#' Counts of overlapping points that counts in Rust
#'
#' A drop-in for `geom_count()`: the same points, sized by the number of
#' rows at each x, y location, computed faster on large data. The layer
#' counts the rows per location, group and panel in Rust and hands ggplot2
#' one row per distinct location, group and panel; `stat_sum()` then sums
#' the counts those rows carry (as [geom_bar_fast()] does for
#' `stat_count()`).
#'
#' @section Same output as geom_count():
#' The layer data equals that of `geom_count()` with the same arguments:
#' `n` and `prop` (also with `aes(size = after_stat(prop), group = ...)`),
#' with weights, discrete or continuous x and y (also on transformed
#' scales), discrete colour or other aesthetics, facets with fixed or free
#' scales, and the same "Removed n rows" warnings. Unweighted counts and
#' counts with integer weights are exact; sums of double weights can differ
#' from ggplot2's in the last bits. The cases that are not reduced are those
#' listed for [geom_bar_fast()].
#'
#' The gain is large when many rows share a location (discrete or rounded
#' data, which is what `geom_count()` is for); with mostly distinct
#' locations there is little to gain, as ggplot2 still gets one row per
#' location.
#'
#' @inheritParams ggplot2::geom_count
#' @inheritParams geom_histogram_fast
#' @param stat The statistical transformation. Only the default, `"sum"`,
#'   is counted by `ggfast`; with any other stat the layer is
#'   [ggplot2::geom_count()]'s, with a message.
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
#' d <- data.frame(x = rpois(n, 4), y = rpois(n, 2))
#' ggplot(d, aes(x, y)) +
#'   geom_count_fast()
#'
#' # Same layer data as geom_count()
#' p <- ggplot(d, aes(x, y)) + geom_count()
#' q <- ggplot(d, aes(x, y)) + geom_count_fast()
#' identical(layer_data(p), layer_data(q))
#' \dontshow{ggplot2::theme_set(.old_theme)}
#' @export
geom_count_fast <- function(mapping = NULL, data = NULL, stat = "sum", position = "identity",
                            ..., na.rm = FALSE, show.legend = NA, inherit.aes = TRUE) {
  data <- source_arg(data)
  base <- ggplot2::geom_count(
    mapping = mapping, data = data, stat = stat, position = position, ..., na.rm = na.rm,
    show.legend = show.legend, inherit.aes = inherit.aes)
  if (!identical(base$stat, ggplot2::StatSum)) {
    inform_once("count_stat", paste(
      "{.fn geom_count_fast} counts only with {.code stat = \"sum\"};",
      "other stats are drawn by {.fn geom_count}."))
    return(base)
  }
  if (!bins_ok("sum")) {
    bins_fallback("geom_count_fast", "geom_count")
    return(base)
  }
  bins_fast_layer(base, "sum", "LayerCountFast", "geom_count_fast")
}
