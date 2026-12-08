# Vectorised position_stack() for reduced stacked areas.
#
# ggplot2's PositionStack stacks with one R call per x position (collide()
# -> dapply(data, "xmin", pos_stack)). After geom_area_fast() has reduced a
# stack, every group has a row at every x position, and stat_align()
# triples the positions, so that per-position loop takes most of the build
# time (about 10 s for 40,000 positions). stack_panel_fast() computes the
# same numbers as PositionStack$compute_panel() for area data (rows with
# ymin / ymax, no width), with a fixed number of vectorised passes.
#
# It replicates ggplot2 4.0's behaviour rather than calling internals, so
# stack_fast_ok() compares it with PositionStack$compute_panel() once per
# session on a small stack (both signs, missing values, uneven groups,
# reverse, vjust, flipped); if they differ, the stock position is used.

# One sign's rows (collide(..., pos_stack) for data with ymax and no width).
stack_rows_fast <- function(data, vjust, fill, reverse) {
  if (!all(c("xmin", "xmax") %in% names(data))) {
    data$xmin <- data$x
    data$xmax <- data$x
  }
  ord <- if (reverse) order(data$xmin, data$group) else order(data$xmin, -data$group)
  df <- data[ord, , drop = FALSE]
  n <- nrow(df)
  if (n == 0L) return(data)
  xm <- df$xmin
  # runs of one xmin (NA xmin, sorted last, forms its own runs as in dapply)
  brk <- c(TRUE, !(xm[-1] == xm[-n] | (is.na(xm[-1]) & is.na(xm[-n]))))
  brk[is.na(brk)] <- TRUE
  run <- cumsum(brk)
  pos <- seq_len(n) - match(run, run) + 1L
  y <- df$y
  y[is.na(y)] <- 0
  # running sums within each run, added in the same order as cumsum()
  acc <- numeric(run[n])
  before <- after <- numeric(n)
  for (k in seq_len(max(pos))) {
    i <- which(pos == k)
    r <- run[i]
    before[i] <- acc[r]
    acc[r] <- acc[r] + y[i]
    after[i] <- acc[r]
  }
  if (isTRUE(fill)) {
    total <- abs(acc[run])
    ok <- total > sqrt(.Machine$double.eps)
    before[ok] <- before[ok] / total[ok]
    after[ok] <- after[ok] / total[ok]
  }
  max_is_lower <- if (!is.null(df$ymin) && !is.null(df$ymax)) df$ymax < df$ymin else rep(FALSE, n)
  ymin <- pmin(before, after)
  ymax <- pmax(before, after)
  df$y <- (1 - vjust) * ymin + vjust * ymax
  df$ymin <- as.numeric(ifelse(max_is_lower, ymax, ymin))
  df$ymax <- as.numeric(ifelse(max_is_lower, ymin, ymax))
  out <- df[match(seq_along(ord), ord), , drop = FALSE]
  rownames(out) <- NULL
  out
}

stack_panel_fast <- function(data, params) {
  data <- ggplot2::flip_data(data, params$flipped_aes)
  if (is.null(params$var)) return(data)
  negative <- data$ymax < 0
  negative[is.na(negative)] <- FALSE
  neg <- data[negative, , drop = FALSE]
  pos <- data[!negative, , drop = FALSE]
  if (any(negative)) neg <- stack_rows_fast(neg, params$vjust, params$fill, params$reverse)
  if (!all(negative)) pos <- stack_rows_fast(pos, params$vjust, params$fill, params$reverse)
  data <- vctrs::vec_rbind(neg, pos)[match(seq_len(nrow(data)),
                                           c(which(negative), which(!negative))), ]
  ggplot2::flip_data(data, params$flipped_aes)
}

# A child of the layer's position (same vjust, reverse, fill and
# setup_params()) whose compute_panel() is vectorised.
position_stack_fast <- function(position) {
  force(position)
  ggplot2::ggproto(NULL, position,
    compute_panel = function(self, data, params, scales) stack_panel_fast(data, params))
}

# Session check: stack_panel_fast() gives what PositionStack$compute_panel()
# gives on area-like data ("areas", C9); stack_bars_fast() what it gives on
# bars ("bars", C18).
stack_fast_ok <- function(kind = c("areas", "bars")) {
  kind <- match.arg(kind)
  key <- if (kind == "areas") "stack_ok" else "stack_ok_bars"
  if (!is.null(.ggfast_state[[key]])) return(.ggfast_state[[key]])
  probe <- if (kind == "areas") stack_fast_probe else stack_fast_probe_bars
  ok <- tryCatch(probe(), error = function(e) FALSE)
  .ggfast_state[[key]] <- isTRUE(ok)
  .ggfast_state[[key]]
}

stack_fast_probe <- function() {
  base <- data.frame(x = rep(c(1, 2, 3, 3.5, 5), 3), group = rep(1:3, each = 5))
  base$y <- ((seq_len(15) * 7919) %% 97) / 13 - 2  # both signs
  base$y[c(4, 12)] <- NA
  base <- base[-9, ]                       # uneven groups
  base$ymin <- 0
  base$ymax <- base$y
  base$PANEL <- factor(1)
  ok <- TRUE
  for (rev in c(FALSE, TRUE)) for (vj in c(1, 0.5)) for (flip in c(FALSE, TRUE)) {
    d <- base
    d$flipped_aes <- flip
    if (flip) d <- ggplot2::flip_data(d, TRUE)
    pos <- ggplot2::position_stack(vjust = vj, reverse = rev)
    params <- pos$setup_params(d)
    d <- pos$setup_data(d, params)
    a <- pos$compute_panel(d, params, NULL)
    b <- stack_panel_fast(d, params)
    rownames(a) <- rownames(b) <- NULL
    ok <- ok && isTRUE(all.equal(a, b, tolerance = 1e-12, check.attributes = FALSE)) &&
      identical(names(a), names(b))
  }
  ok
}

# --- bars (geom_col_fast(), C18) ----------------------------------------------
#
# PositionStack$compute_panel() for bars as GeomBar$setup_data() makes them
# (xmin / xmax present): per sign, collide() sorts the rows by xmin and
# group (-group unless reverse), warns when the x intervals overlap, and
# stacks each run of one xmin with pos_stack(); rows come back in their
# original order. Here the per-run running sums are one Rust pass
# (stack_runs_raw()) and only the y, ymin and ymax columns are rewritten.
# The sums are added in pos_stack()'s order; R's cumsum() accumulates in
# long double where the platform has one (x86), so there the heights can
# differ from position_stack()'s in the last bits.
stack_bars_fast <- function(data, params) {
  data <- ggplot2::flip_data(data, params$flipped_aes)
  if (is.null(params$var)) return(data)
  negative <- data$ymax < 0
  negative[is.na(negative)] <- FALSE
  y <- data$y
  out_y <- as.double(y)
  out_ymin <- as.double(data$ymin)
  out_ymax <- as.double(data$ymax)
  for (rows in list(which(negative), which(!negative))) {
    if (!length(rows)) next
    xm <- data$xmin[rows]
    ord <- if (isTRUE(params$reverse)) order(xm, data$group[rows]) else
      order(xm, -data$group[rows])
    ii <- rows[ord]
    stack_overlap_warn(data$xmin[ii], data$xmax[ii])
    xs <- xm[ord]
    n <- length(ii)
    # runs of one xmin (NA xmin, sorted last, forms its own run as in dapply)
    brk <- c(TRUE, !(xs[-1] == xs[-n] | (is.na(xs[-1]) & is.na(xs[-n]))))
    brk[is.na(brk)] <- TRUE
    ys <- y[ii]
    ys[is.na(ys)] <- 0
    rs <- stack_runs_raw(as.double(ys), brk, isTRUE(params$fill))
    lo <- pmin(rs$before, rs$after)
    hi <- pmax(rs$before, rs$after)
    max_is_lower <- data$ymax[ii] < data$ymin[ii]
    out_y[ii] <- (1 - params$vjust) * lo + params$vjust * hi
    out_ymin[ii] <- as.numeric(ifelse(max_is_lower, hi, lo))
    out_ymax[ii] <- as.numeric(ifelse(max_is_lower, lo, hi))
  }
  data$y <- out_y
  data$ymin <- out_ymin
  data$ymax <- out_ymax
  # the stock stack binds its rows again, which drops the group column's
  # attributes (its "n")
  attributes(data$group) <- NULL
  ggplot2::flip_data(data, params$flipped_aes)
}

# collide()'s warning when bars overlap (xmin, xmax sorted as collide()
# sorts the rows).
stack_overlap_warn <- function(xmin, xmax) {
  u <- vctrs::vec_unique(data.frame(xmin = xmin, xmax = xmax))
  intervals <- as.numeric(t(u))
  intervals <- intervals[!is.na(intervals)]
  if (vctrs::vec_unique_count(intervals) > 1 & any(diff(scale(intervals)) < -1e-06)) {
    cli::cli_warn("{.fn position_stack} requires non-overlapping {.field x} intervals.")
  }
}

# A child of a bar layer's position_stack() / position_fill() whose
# compute_panel() is stack_bars_fast().
position_stack_bars <- function(position) {
  force(position)
  ggplot2::ggproto(NULL, position,
    compute_panel = function(self, data, params, scales) stack_bars_fast(data, params))
}

# C18: bars as GeomBar$setup_data() makes them: uneven widths, both signs,
# missing values, a missing x, reverse, vjust, fill, flipped, and the
# overlap warning. Heights compared within 1e-12 (x86 long double sums).
stack_fast_probe_bars <- function() {
  base <- data.frame(x = rep(c(1, 2, 3, 4, 6), 3), group = rep(1:3, each = 5))
  base$y <- ((seq_len(15) * 7919) %% 97) / 13 - 3  # both signs
  base$y[c(4, 12)] <- NA
  base$x[7] <- NA
  base <- base[-9, ]                       # uneven groups
  width <- ifelse(base$x %in% c(4, 6), 0.5, 0.9)
  base$xmin <- base$x - width / 2
  base$xmax <- base$x + width / 2
  base$ymin <- pmin(base$y, 0)
  base$ymax <- pmax(base$y, 0)
  base$PANEL <- factor(1)
  run <- function(f) {
    w <- character()
    out <- withCallingHandlers(f(), warning = function(e) {
      w <<- c(w, conditionMessage(e))
      invokeRestart("muffleWarning")
    })
    rownames(out) <- NULL
    list(out = out, w = w)
  }
  ok <- TRUE
  for (fill in c(FALSE, TRUE)) for (rev in c(FALSE, TRUE)) for (vj in c(1, 0.5)) {
    for (flip in c(FALSE, TRUE)) for (overlap in c(FALSE, TRUE)) {
      d <- base
      if (overlap) d$xmax[1] <- d$xmax[1] + 0.8
      d$flipped_aes <- flip
      if (flip) d <- ggplot2::flip_data(d, TRUE)
      pos <- if (fill) ggplot2::position_fill(vjust = vj, reverse = rev) else
        ggplot2::position_stack(vjust = vj, reverse = rev)
      params <- pos$setup_params(d)
      d <- pos$setup_data(d, params)
      a <- run(function() pos$compute_panel(d, params, NULL))
      b <- run(function() stack_bars_fast(d, params))
      ok <- ok && isTRUE(all.equal(a$out, b$out, tolerance = 1e-12, check.attributes = FALSE)) &&
        identical(names(a$out), names(b$out)) && identical(a$w, b$w) &&
        (!overlap || length(a$w) > 0L)
    }
  }
  ok
}
