# Slow, independent R references for the line-family kernels
# (extrema_grouped_raw, stack_extrema_raw, path_cells_raw). All return
# sorted 1-based row indices.

# Bucket of each value in [lo, hi] with n_bins buckets; -1 left, n_bins right.
ref_bucket <- function(x, lo, hi, n_bins) {
  scale <- if (hi > lo) n_bins / (hi - lo) else 0
  ifelse(x < lo, -1, ifelse(x > hi, n_bins, pmin(floor((x - lo) * scale), n_bins - 1)))
}

# Rows `rr` (already in visiting order, all finite x, no NaN values) of one
# group: per bucket run first, last and argmin / argmax of every series.
ref_extrema_runs <- function(rr, xb, vals, n_bins) {
  keep <- integer()
  seg <- cumsum(c(TRUE, diff(xb) != 0))
  for (s in unique(seg)) {
    ss <- rr[seg == s]; bb <- xb[seg == s][1]
    if (bb == -1) keep <- c(keep, ss[length(ss)])
    else if (bb == n_bins) keep <- c(keep, ss[1])
    else {
      keep <- c(keep, ss[1], ss[length(ss)])
      for (v in vals) keep <- c(keep, ss[which.min(v[ss])], ss[which.max(v[ss])])
    }
  }
  keep
}

# vals: list of value vectors (length n). Groups visited in x order (ties by
# row). Rows with non-finite x: all kept. A row where any value is NaN / NA
# belongs to an NA run: first and last kept.
extrema_ref <- function(x, vals, group = rep(1L, length(x)), n_bins, lo = NA, hi = NA,
                        windows = NULL) {
  ok_x <- is.finite(x)
  glo <- if (is.na(lo)) min(x[ok_x]) else lo
  ghi <- if (is.na(hi)) max(x[ok_x]) else hi
  keep <- which(!ok_x)
  is_na <- Reduce(`|`, lapply(vals, is.na))
  for (g in unique(group[ok_x])) {
    lo_g <- glo; hi_g <- ghi
    if (!is.null(windows)) { w <- windows[[as.character(g)]]; lo_g <- w[1]; hi_g <- w[2] }
    rows <- which(ok_x & group == g)
    rows <- rows[order(x[rows], rows)]
    na <- is_na[rows]
    run <- cumsum(c(TRUE, diff(na) != 0))
    for (r in unique(run)) {
      rr <- rows[run == r]
      if (na[run == r][1]) { keep <- c(keep, rr[1], rr[length(rr)]); next }
      keep <- c(keep, ref_extrema_runs(rr, ref_bucket(x[rr], lo_g, hi_g, n_bins), vals, n_bins))
    }
  }
  sort(unique(keep))
}

# Stacked areas: list(idx, status) as stack_extrema_raw.
stack_ref <- function(x, y, panel, sgroup, n_bins, lo = NA, hi = NA, windows = NULL,
                      reverse = FALSE) {
  ok_x <- is.finite(x)
  glo <- if (is.na(lo)) min(x[ok_x]) else lo
  ghi <- if (is.na(hi)) max(x[ok_x]) else hi
  keep <- integer()
  for (p in sort(unique(panel))) {
    lo_p <- glo; hi_p <- ghi
    if (!is.null(windows)) { w <- windows[[as.character(p)]]; lo_p <- w[1]; hi_p <- w[2] }
    rows_p <- which(panel == p)
    gs <- sort(unique(sgroup[rows_p]))
    if (length(gs) > 1 && !all(ok_x[rows_p])) return(list(idx = NULL, status = 3L))
    keep <- c(keep, rows_p[!ok_x[rows_p]])
    per <- lapply(gs, function(g) {
      r <- rows_p[sgroup[rows_p] == g & ok_x[rows_p]]
      r[order(x[r], r)]
    })
    for (r in per) if (anyDuplicated(x[r])) return(list(idx = NULL, status = 1L))
    if (length(gs) == 1) {
      r1 <- per[[1]]
      keep <- c(keep, r1[extrema_ref(x[r1], list(y[r1]), n_bins = n_bins, lo = lo_p, hi = hi_p)])
      next
    }
    xs <- x[per[[1]]]
    for (r in per) if (length(r) != length(xs) || any(x[r] != xs)) return(list(idx = NULL, status = 2L))
    ym <- sapply(per, function(r) y[r])
    if (!all(is.finite(ym))) return(list(idx = NULL, status = 3L))
    if (any(ym < 0) && any(ym >= 0)) return(list(idx = NULL, status = 4L))
    # running sums from the bottom group: the last one unless reverse
    ord <- if (reverse) seq_len(ncol(ym)) else ncol(ym):1
    sums <- t(apply(ym[, ord, drop = FALSE], 1, cumsum))
    curves <- lapply(seq_len(ncol(sums)), function(k) sums[, k])
    pos <- ref_extrema_runs(seq_along(xs), ref_bucket(xs, lo_p, hi_p, n_bins), curves, n_bins)
    pos <- sort(unique(pos))
    for (r in per) keep <- c(keep, r[pos])
  }
  list(idx = sort(unique(keep)), status = 0L)
}

# Paths: per group in data order; windows: list per group value of
# c(xlo, xhi, ylo, yhi); a unit is 1 / nx (1 / ny) of the window. Keeps the
# first row of each stretch, every row more than 1 unit (in x or y) from the
# last kept row, and the last row before a break; NA runs keep first and
# last; rows with an infinite coordinate are kept and end the stretch.
path_ref <- function(x, y, group = rep(1L, length(x)), windows, nx, ny) {
  keep <- integer()
  for (g in unique(group)) {
    w <- windows[[as.character(g)]]
    fx <- if (w[2] > w[1]) nx / (w[2] - w[1]) else 0
    fy <- if (w[4] > w[3]) ny / (w[4] - w[3]) else 0
    rows <- which(group == g)
    na <- is.na(x[rows]) | is.na(y[rows])
    fin <- is.finite(x[rows]) & is.finite(y[rows])
    cls <- ifelse(na, "na", ifelse(fin, "ok", paste0("inf", seq_along(rows))))
    run <- cumsum(c(TRUE, cls[-1] != cls[-length(cls)]))
    for (r in unique(run)) {
      rr <- rows[run == r]
      if (cls[run == r][1] != "ok") { keep <- c(keep, rr[1], rr[length(rr)]); next }
      u <- (x[rr] - w[1]) * fx; v <- (y[rr] - w[3]) * fy
      a <- 1L
      k <- 1L
      for (j in seq_along(rr)[-1]) {
        if (abs(u[j] - u[a]) > 1 || abs(v[j] - v[a]) > 1) { a <- j; k <- c(k, j) }
      }
      keep <- c(keep, rr[k], rr[length(rr)])
    }
  }
  sort(unique(keep))
}

# Per bucket of [lo, hi]: lowest and highest y of the polyline v (list of
# x, y) over the segments touching the bucket (a segment counts in every
# bucket its x range touches, with its end values).
seg_extents <- function(v, lo, hi, nb) {
  k <- length(v$x) - 1L
  b <- pmin(floor((v$x - lo) * nb / (hi - lo)), nb - 1)
  b0 <- pmin(b[-1], b[-(k + 1)]); b1 <- pmax(b[-1], b[-(k + 1)])
  slo <- pmin(v$y[-1], v$y[-(k + 1)]); shi <- pmax(v$y[-1], v$y[-(k + 1)])
  len <- b1 - b0 + 1
  seg <- rep(seq_len(k), len)
  bb <- b0[seg] + sequence(len) - 1
  rbind(lo = tapply(slo[seg], bb, min), hi = tapply(shi[seg], bb, max))
}

