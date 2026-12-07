#' 2D count binning to a w x h grid (Rust)
#'
#' Orientation: returns an integer matrix with `w` rows and `h` columns.
#' Element (`i`, `j`) is the number of points in x-bin `i` (left to right)
#' and y-bin `j` (bottom to top), i.e. the same layout as
#' `table(xbin, ybin)`.
#' The bin of a value `v` is the floor of `(v - lo) * n / (hi - lo)`,
#' clamped to the last bin, so points exactly on `xmax` or `ymax` land in
#' the last bin. Points that are non-finite, or outside the x range
#' (`xmin` to `xmax`) or the y range (`ymin` to `ymax`), are skipped.
#'
#' @param x,y Numeric vectors of equal length.
#' @param xmin,xmax,ymin,ymax Finite binning range (inclusive).
#' @param w,h Number of bins in x and y.
#' @param parallel Use the rayon multi-threaded kernel.
#' @return Integer matrix `w x h`.
#' @export
bin2d <- function(x, y, xmin, xmax, ymin, ymax, w, h, parallel = FALSE) {
  x <- as.double(x); y <- as.double(y)
  f <- if (parallel) bin2d_par_raw else bin2d_raw
  out <- f(x, y, as.double(xmin), as.double(xmax), as.double(ymin),
           as.double(ymax), as.integer(w), as.integer(h))
  dim(out) <- c(as.integer(w), as.integer(h))
  out
}

#' Plain-R reference implementations (used in tests and benchmarks)
#'
#' `m4_indices_r()` is a vectorised base-R M4 with the same semantics as
#' [m4_indices()] (same bucket arithmetic, first occurrence on ties).
#' `m4_indices_dt()` is the same with data.table grouping.
#' `bin2d_r()` uses floor arithmetic + `tabulate()`; `bin2d_findinterval()`
#' uses `findInterval()` against explicit breaks; `bin2d_dt()` uses data.table.
#' @param x,y,n_bins,xmin,xmax,ymin,ymax,w,h See [m4_indices()], [bin2d()].
#' @name reference_impls
#' @export
m4_indices_r <- function(x, y, n_bins) {
  ok <- which(is.finite(x) & is.finite(y))
  if (!length(ok)) return(integer())
  xo <- x[ok]; yo <- y[ok]
  xmin <- min(xo); xmax <- max(xo)
  span <- xmax - xmin
  scale <- if (span > 0) n_bins / span else 0
  b <- floor((xo - xmin) * scale)
  b[b >= n_bins] <- n_bins - 1
  # first / last per bucket (by row order)
  first <- !duplicated(b)
  last <- !duplicated(b, fromLast = TRUE)
  # min / max per bucket: stable radix order, first in each group
  omin <- order(b, yo, method = "radix")
  omax <- order(b, -yo, method = "radix")
  kmin <- omin[!duplicated(b[omin])]
  kmax <- omax[!duplicated(b[omax])]
  keep <- c(which(first), which(last), kmin, kmax)
  sort(unique(ok[keep]))
}

#' @rdname reference_impls
#' @export
m4_indices_dt <- function(x, y, n_bins) {
  ok <- which(is.finite(x) & is.finite(y))
  if (!length(ok)) return(integer())
  dt <- data.table::data.table(i = ok, x = x[ok], y = y[ok])
  xmin <- min(dt$x); xmax <- max(dt$x)
  span <- xmax - xmin
  scale <- if (span > 0) n_bins / span else 0
  dt[, b := pmin(floor((x - xmin) * scale), n_bins - 1)]
  r <- dt[, list(a = i[1L], z = i[.N], lo = i[which.min(y)], hi = i[which.max(y)]),
          by = b]
  sort(unique(c(r$a, r$z, r$lo, r$hi)))
}

#' @rdname reference_impls
#' @export
bin2d_r <- function(x, y, xmin, xmax, ymin, ymax, w, h) {
  sx <- if (xmax > xmin) w / (xmax - xmin) else 0
  sy <- if (ymax > ymin) h / (ymax - ymin) else 0
  keep <- which(x >= xmin & x <= xmax & y >= ymin & y <= ymax)
  bx <- pmin(floor((x[keep] - xmin) * sx), w - 1)
  by <- pmin(floor((y[keep] - ymin) * sy), h - 1)
  out <- tabulate(bx + by * w + 1, nbins = w * h)
  dim(out) <- c(w, h)
  out
}

#' @rdname reference_impls
#' @export
bin2d_findinterval <- function(x, y, xmin, xmax, ymin, ymax, w, h) {
  keep <- which(x >= xmin & x <= xmax & y >= ymin & y <= ymax)
  bx <- findInterval(x[keep], seq(xmin, xmax, length.out = w + 1),
                     rightmost.closed = TRUE)
  by <- findInterval(y[keep], seq(ymin, ymax, length.out = h + 1),
                     rightmost.closed = TRUE)
  out <- tabulate(bx + (by - 1L) * w, nbins = w * h)
  dim(out) <- c(w, h)
  out
}

#' @rdname reference_impls
#' @export
bin2d_dt <- function(x, y, xmin, xmax, ymin, ymax, w, h) {
  sx <- if (xmax > xmin) w / (xmax - xmin) else 0
  sy <- if (ymax > ymin) h / (ymax - ymin) else 0
  dt <- data.table::data.table(x = x, y = y)
  r <- dt[x >= xmin & x <= xmax & y >= ymin & y <= ymax,
          list(N = .N),
          by = list(bx = pmin(floor((x - xmin) * sx), w - 1),
                    by = pmin(floor((y - ymin) * sy), h - 1))]
  out <- integer(w * h)
  out[r$bx + r$by * w + 1] <- r$N
  dim(out) <- c(w, h)
  out
}

#' M4 decimation indices (Rust)
#'
#' Buckets the finite x range into `n_bins` equal-width buckets and keeps, per
#' non-empty bucket, the first and last row and the rows holding the minimum
#' and maximum y (first occurrence on ties), following Jugel et al. (2014).
#' `x` is assumed sorted ascending (required for the kept rows to draw the
#' same line; the kernel does not check). Rows with non-finite x or y are
#' skipped, so NA gaps in a line are bridged rather than broken.
#'
#' @param x,y Numeric vectors of equal length.
#' @param n_bins Number of buckets (typically the pixel width of the panel).
#' @return Sorted unique 1-based integer row indices.
#' @export
m4_indices <- function(x, y, n_bins) {
  m4_indices_raw(as.double(x), as.double(y), as.integer(n_bins))
}
