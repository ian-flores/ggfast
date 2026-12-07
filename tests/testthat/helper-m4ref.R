# Slow, independent R reference for the grouped / NA-breaking / windowed M4
# used by geom_line_fast(). Returns sorted 1-based row indices.
# * rows with non-finite x are all kept
# * runs of non-finite y of one class (NA/NaN, +Inf, -Inf) keep first + last
# * windows: optional list, per group value, of c(lo, hi)
m4_ref <- function(x, y, group = rep(1L, length(x)), n_bins, lo = NA, hi = NA,
                   windows = NULL) {
  ok_x <- is.finite(x)
  glo <- if (is.na(lo)) min(x[ok_x]) else lo
  ghi <- if (is.na(hi)) max(x[ok_x]) else hi
  keep <- which(!ok_x)
  cls <- ifelse(is.finite(y), 0L, ifelse(is.na(y), 1L, ifelse(y > 0, 2L, 3L)))
  for (g in unique(group[ok_x])) {
    lo_g <- glo; hi_g <- ghi
    if (!is.null(windows)) { w <- windows[[as.character(g)]]; lo_g <- w[1]; hi_g <- w[2] }
    scale <- if (hi_g > lo_g) n_bins / (hi_g - lo_g) else 0
    rows <- which(ok_x & group == g)
    rows <- rows[order(x[rows], rows)]
    cr <- cls[rows]
    run <- cumsum(c(TRUE, diff(cr) != 0))
    for (r in unique(run)) {
      rr <- rows[run == r]
      if (cr[run == r][1] != 0L) { keep <- c(keep, rr[1], rr[length(rr)]); next }
      xb <- x[rr]
      b <- ifelse(xb < lo_g, -1, ifelse(xb > hi_g, n_bins, pmin(floor((xb - lo_g) * scale), n_bins - 1)))
      seg <- cumsum(c(TRUE, diff(b) != 0))
      for (s in unique(seg)) {
        ss <- rr[seg == s]; bb <- b[seg == s][1]
        if (bb == -1) keep <- c(keep, ss[length(ss)])
        else if (bb == n_bins) keep <- c(keep, ss[1])
        else keep <- c(keep, ss[1], ss[length(ss)], ss[which.min(y[ss])], ss[which.max(y[ss])])
      }
    }
  }
  sort(unique(keep))
}
