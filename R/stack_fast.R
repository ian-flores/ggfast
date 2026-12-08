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
# gives on area-like data.
stack_fast_ok <- function() {
  if (!is.null(.ggfast_state$stack_ok)) return(.ggfast_state$stack_ok)
  ok <- tryCatch(stack_fast_probe(), error = function(e) FALSE)
  .ggfast_state$stack_ok <- isTRUE(ok)
  .ggfast_state$stack_ok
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
