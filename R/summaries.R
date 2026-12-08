# Per-group summary layers: geom_boxplot_fast() (stat_boxplot()),
# stat_summary_fast() (stat_summary()) and geom_violin_fast()
# (stat_ydensity()).
#
# They use the machinery of the binned and count layers (bins.R, counts.R):
# a ggproto child of the stock stat (same class) and a setup_layer()
# reduction that hands ggplot2 a few stand-in rows per cell (one cell per
# combination of discrete aesthetics, discrete positions, group and facet
# values). What the stock stat computes from every row of a group is
# computed in Rust from the stored values of all rows, in one parallel pass
# over all groups, before the stat runs (summ_compute_layer()); the stat
# then runs ggplot2's own code on the stand-in rows with the summaries put
# in. The stand-in rows give ggplot2 the same groups, the same levels and
# ranges, the same rows to remove (every row with a missing or infinite
# position) and the same columns that are constant within a group:
#   * boxplot, violin: per cell the first row and the rows with the lowest and
#     highest value of each continuous position (bins_prep_raw()), so the
#     x range, the number of distinct x values and the orientation
#     ggplot2 infers are those of the full data;
#   * summary: per cell and distinct value of the summarised-by position
#     the first row and the first row whose weight differs
#     (count_prep_raw()), so stat_summary()'s groups of rows by x are the
#     same.
# The parts of ggplot2 this relies on are listed as contract C15 in
# compat-ggplot2.R.

summ_kinds <- c("boxplot", "summary", "ydensity")

# Leaves the data unreduced (the stock stat computes it), with one message
# per session per reason for the layer functions.
summ_stock <- function(stash, why, data) {
  # layers switched by ggfast_enable() stay silent, as the stock layer is
  if (!is.environment(stash) || is.null(stash$fname)) return(data)
  fname <- stash$fname
  inform_once(paste0("summ_stock_", fname, "_", why), paste0(
    "{.fn ", fname, "} computed the layer with ggplot2's own code: ",
    summ_stock_reason(why), "."))
  data
}

summ_stock_reason <- function(why) {
  switch(why,
    weights = "weights are not computed in Rust",
    quantile_type = "only {.code quantile.type = 7} is computed in Rust",
    scale = "a position scale has limits, a {.code na.value} or bins, or a position is of another class",
    continuous_aes = "an aesthetic other than x, y, weight or group is continuous",
    discrete = "the summarised position is discrete",
    why)
}

# The stat's orientation for stat_summary(), as has_flipped_aes(data, params)
# decides it: the orientation argument, else a discrete y with a continuous
# x. Checked against ggplot2's at every build (summ_compute_layer()).
summ_flipped <- function(params, disc) {
  o <- params$orientation
  if (!is.null(o) && length(o) == 1L && !is.na(o)) return(identical(o, "y"))
  "y" %in% disc && !"x" %in% disc
}

# The reduction for kind "boxplot" or "summary", called by bins_reduce() with
# the names of the mapped aesthetics evaluated before the stat (`nm`).
# Returns the data unchanged when it cannot be modelled exactly; the stock
# stat then computes the full data.
summ_reduce <- function(self, data, plot, kind, nm) {
  stash <- self$ggfast_bins
  n <- nrow(data)
  m <- self$computed_mapping
  p <- self$stat_params
  if (kind %in% c("boxplot", "ydensity") && "weight" %in% nm) {
    return(summ_stock(stash, "weights", data))
  }
  if (kind == "boxplot") {
    qt <- p$quantile.type %||% 7
    if (!is.numeric(qt) || length(qt) != 1L || !identical(as.double(qt), 7)) {
      return(summ_stock(stash, "quantile_type", data))
    }
    coef <- p$coef %||% 1.5
    # ggplot2's own error or result for other values
    if (!is.numeric(coef) || length(coef) != 1L || !is.finite(coef)) return(data)
  } else if (kind == "summary") {
    # a function given by the user: the stock stat calls it, silently
    stash$spec <- summ_spec(p)
    if (is.null(stash$spec)) return(data)
  }
  axes <- intersect(c("x", "y"), nm)
  if (kind == "summary" && !all(c("x", "y") %in% axes)) return(data)
  if (!length(axes)) return(data)
  vals <- list()
  disc <- list()
  for (a in axes) {
    v <- eval_mapped(m[[a]], data)
    if (length(v) == 1L) v <- rep_len(v, n)
    if (length(v) != n) return(data)
    if (is_discrete_vec(v)) {
      # as count_position(), without the codes (the values split cells)
      sc <- compat_get_scale(plot, a)
      if (!is.null(sc) && (!inherits(sc, "ScaleDiscrete") || !compat_scale_limits_unset(sc) ||
                           (!compat_scale_na_translate(sc) && anyNA(v)))) {
        return(summ_stock(stash, "scale", data))
      }
      disc[[a]] <- v
      next
    }
    pos <- count_position(plot, a, v)
    if (is.null(pos)) return(summ_stock(stash, "scale", data))
    vals[[a]] <- pos$vals
  }
  if (!length(vals)) return(summ_stock(stash, "discrete", data))
  flipped <- NULL
  if (kind == "summary") {
    flipped <- summ_flipped(p, names(disc))
    va <- if (flipped) "x" else "y"
    if (is.null(vals[[va]])) return(summ_stock(stash, "discrete", data))
  }
  w <- NULL
  if ("weight" %in% nm) {
    w <- eval_mapped(m$weight, data)
    if (is_discrete_vec(w) || !is.numeric(w) || is.object(w) || !length(w) %in% c(1L, n) ||
        !all(is.finite(w))) {
      return(summ_stock(stash, "weights", data))
    }
    if (length(w) == 1L) w <- rep_len(w, n)
  }
  # every other aesthetic must be constant or discrete (it then splits cells)
  keys <- list()
  for (a in setdiff(nm, c(axes, "weight"))) {
    v <- eval_mapped(m[[a]], data)
    if (length(v) == 1L) next
    if (length(v) != n) return(data)
    if (a != "group" && !is_discrete_vec(v)) return(summ_stock(stash, "continuous_aes", data))
    keys[[a]] <- v
  }
  keys <- c(keys, unname(disc), facet_columns(plot, data))
  cid <- combine_ids(keys, n)
  cont <- names(vals)
  if (kind != "summary") {
    prep <- bins_prep_raw(vals[[cont[1]]], if (length(cont) == 2L) vals[[cont[2]]] else double(),
                          double(), cid$id, as.integer(cid$n))
  } else {
    ka <- if (flipped) "y" else "x"
    a <- if (is.null(vals[[ka]])) numeric(n) else vals[[ka]]
    a[!is.finite(vals[[va]])] <- NA
    prep <- count_prep_raw(a, double(), cid$id, as.integer(cid$n),
                           if (is.null(w)) double() else as.double(w), TRUE)
  }
  standin <- prep$standin
  lay <- attr(data, "layout")
  out <- vctrs::vec_slice(data, standin)
  out$.ggfast_cell <- if (length(cid$id)) cid$id[standin] else rep_len(1L, length(standin))
  attr(out, "layout") <- lay
  key <- as.character(out$.ggfast_cell)
  for (a in cont) {
    v <- vals[[a]][standin]
    key <- paste(key, ifelse(is.finite(v), sprintf("%a", v),
                             ifelse(is.na(v), "NA", ifelse(v > 0, "Inf", "-Inf"))))
  }
  stash$axes <- cont
  stash$vals <- vals
  stash$cell <- cid$id
  stash$flipped <- flipped
  stash$standin_key <- key
  stash$mode <- "reduced"
  stash$n_out <- nrow(out)
  stash$n_cells <- as.integer(cid$n)
  mapping <- self$computed_mapping
  self$ggfast_mapping <- mapping
  mapping$ggfast_cell <- rlang::new_quosure(quote(.ggfast_cell), emptyenv())
  self$computed_mapping <- mapping
  out
}

# Which slot (group of rows the stat summarises) each cell belongs to, from
# the stand-in rows as they reach the stat: one per panel and group, and per
# value of the columns `cols` (discrete positions, mapped to numbers). Keys
# are "panel group value..." strings, the values as sprintf("%a") with -0
# made 0.
summ_slot_key <- function(panel, group, cols = list()) {
  parts <- c(list(as.integer(panel), group),
             lapply(cols, function(v) sprintf("%a", as.double(v) + 0)))
  do.call(paste, parts)
}

summ_slots <- function(data, stash, cols = character()) {
  key <- summ_slot_key(data$PANEL, data$group, lapply(cols, function(a) data[[a]]))
  pairs <- vctrs::vec_unique(vctrs::data_frame(cell = data$ggfast_cell, key = key))
  if (anyDuplicated(pairs$cell)) {
    compat_abort("the stand-in rows of one cell reached the stat in different groups")
  }
  keys <- unique(pairs$key)
  cell_slot <- integer(stash$n_cells)
  cell_slot[pairs$cell] <- match(pairs$key, keys)
  list(keys = keys, cell_slot = cell_slot)
}

# The compute_layer() of a summary stat: checks the stand-in rows (as the
# binned stats do), computes every group's summaries in Rust (`precompute`)
# and runs the stock compute_layer().
summ_compute_layer <- function(stat, precompute, self, data, params, layout) {
  stash <- params$ggfast_stash
  on.exit(if (is.environment(stash)) bins_clear(stash), add = TRUE)
  if (!is.null(data$ggfast_cell)) {
    if (!is.environment(stash) || is.null(stash$standin_key)) {
      compat_abort("summary layer data without its stored values")
    }
    bins_verify(data, stash)
    precompute(data, params, stash)
    # the values are no longer needed
    stash$vals <- NULL
    stash$cell <- NULL
  }
  out <- ggplot2::ggproto_parent(stat, self)$compute_layer(data, params, layout)
  out$ggfast_cell <- NULL
  out
}

summ_lookup <- function(stash, key) {
  j <- match(key, stash$res_keys)
  if (anyNA(j)) compat_abort("a group reached the stat that the reduction did not summarise")
  j
}

# --- probes -----------------------------------------------------------------

# Checks the fast layer of `kind` against the stock layer once per session
# (called by bins_ok()): layer_data() must be identical on probe plots whose
# sums are exact in floating point (violins: equal to 1e-10, see
# density_fast()), and the reduced Rust path must be used.
summ_probe <- function(kind) {
  same <- function(stock, base) {
    fast_layer <- bins_fast_layer(stock, kind, NULL, "probe")
    a <- suppressWarnings(suppressMessages(ggplot2::layer_data(base + stock)))
    b <- suppressWarnings(suppressMessages(ggplot2::layer_data(base + fast_layer)))
    st <- bins_last_build(fast_layer)
    ok <- if (kind == "ydensity") isTRUE(all.equal(a, b, tolerance = 1e-10)) else identical(a, b)
    if (!ok) stop("layer_data() differs from ggplot2's")
    if (!identical(st$mode, "reduced") || st$stock > 0L || st$rust < 1L) {
      stop("the reduced Rust path was not used")
    }
    TRUE
  }
  # values with exact sums and means (groups of 4 per x, g and f), outliers,
  # a missing and an infinite value
  d <- data.frame(
    v = c(1, 2, 3, 6, 2, 2, 4, 8, -5, 1, 2, 2, 0.5, 1.5, 2.5, 3.5,
          1, 1, 1, 1, 3, 4, 40, 5, 2, 6, 2, 6, 7, -30, 7, 8, NA, Inf),
    k = c(rep(c("a", "b", "c", "d"), each = 4, times = 2), "a", "b"),
    g = c(rep(c("u", "v"), each = 16), "u", "v"),
    f = c(rep(c("p", "q"), times = 16), "p", "q"))
  d$x <- match(d$k, c("a", "b", "c", "d")) * 1.5
  switch(kind,
    boxplot = same(ggplot2::geom_boxplot(position = "dodge2"),
                   ggplot2::ggplot(d, ggplot2::aes(k, v, fill = g)) + ggplot2::facet_wrap(~f)) &&
      same(ggplot2::geom_boxplot(),
           ggplot2::ggplot(d, ggplot2::aes(v, x, group = k, colour = g))),
    ydensity = same(ggplot2::geom_violin(quantiles = c(0.1, 0.5)),
                    ggplot2::ggplot(d, ggplot2::aes(k, v, fill = g)) +
                      ggplot2::facet_wrap(~f)) &&
      same(ggplot2::geom_violin(trim = FALSE, bounds = c(-40, Inf), scale = "count"),
           ggplot2::ggplot(d, ggplot2::aes(v, x, group = k))),
    summary = same(ggplot2::stat_summary(),
                   ggplot2::ggplot(d, ggplot2::aes(k, v, colour = g)) + ggplot2::facet_wrap(~f)) &&
      same(ggplot2::stat_summary(fun = "median", fun.min = min, fun.max = "max"),
           ggplot2::ggplot(d, ggplot2::aes(v, x, colour = g)) +
             ggplot2::facet_wrap(~f)))
}
