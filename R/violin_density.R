# Kernel density estimate for geom_violin_fast(): what stats::density()
# returns, with its linear binning (C_BinDist) done in Rust (bin_dist_raw())
# and the rest (bandwidth rules, the FFT convolution, approx()) by the same R
# code as stats::density.default() in R 4.5. bin_dist_raw() performs the same
# floating-point operations in the same order as C_BinDist, so the result is
# identical to stats::density() wherever R's build and this one fuse (or do
# not fuse) the multiply-add of each binning update alike (aarch64: fused;
# x86: not); the tests compare with a tolerance of 1e-10 relative so that a
# build that differs there still passes.
#
# Arguments as for stats::density(): x numeric (non-finite values are
# dropped and reduce the total mass, missing values are an error), w
# weights or NULL (1 / length), bw a number or a rule name, n points from
# `from` to `to` (default: the data range extended by cut * bw), ext
# bandwidths of padding for the convolution. Returns list(x, y, bw, n).
density_fast <- function(x, w = NULL, bw = "nrd0", adjust = 1, kernel = "gaussian",
                         n = 512, from = NULL, to = NULL, cut = 3, ext = 4) {
  kernel <- match.arg(kernel, c("gaussian", "epanechnikov", "rectangular", "triangular",
                                "biweight", "cosine", "optcosine"))
  if (!is.numeric(x)) stop("argument 'x' must be numeric")
  x <- as.vector(x)
  N <- length(x)
  has_wts <- !is.null(w)
  if (has_wts && length(w) != N) stop("'x' and 'weights' have unequal length")
  if (anyNA(x)) stop("'x' contains missing values")
  nx <- N <- as.integer(N)
  x_finite <- is.finite(x)
  if (any(!x_finite)) {
    x <- x[x_finite]
    nx <- length(x)
  }
  if (!has_wts) {
    w <- rep.int(1 / nx, nx)
    tot_mass <- nx / N
  } else {
    if (!all(is.finite(w))) stop("'weights' must all be finite")
    if (any(w < 0)) stop("'weights' must not be negative")
    wsum <- sum(w)
    if (any(!x_finite)) {
      w <- w[x_finite]
      tot_mass <- sum(w) / wsum
    } else {
      tot_mass <- 1
    }
    if (!isTRUE(all.equal(1, wsum))) warning("sum(weights) != 1  -- will not get true density")
  }
  n_user <- n
  n <- max(n, 512)
  if (n > 512) n <- 2^ceiling(log2(n))
  if (is.character(bw)) {
    if (nx < 2) stop("need at least 2 points to select a bandwidth automatically")
    bw <- switch(tolower(bw),
      nrd0 = stats::bw.nrd0(x), nrd = stats::bw.nrd(x), ucv = stats::bw.ucv(x),
      bcv = stats::bw.bcv(x), sj = , `sj-ste` = stats::bw.SJ(x, method = "ste"),
      `sj-dpi` = stats::bw.SJ(x, method = "dpi"), stop("unknown bandwidth rule"))
  }
  if (!is.finite(bw)) stop("non-finite 'bw'")
  bw <- adjust * bw
  if (bw <= 0) stop("'bw' is not positive.")
  if (is.null(from)) from <- min(x) - cut * bw
  if (is.null(to)) to <- max(x) + cut * bw
  if (!is.finite(from)) stop("non-finite 'from'")
  if (!is.finite(to)) stop("non-finite 'to'")
  lo <- from - ext * bw
  up <- to + ext * bw
  y <- bin_dist_raw(as.double(x), as.double(w), lo, up, as.integer(n)) * tot_mass
  kords <- seq.int(0, (2L * n - 1) / (n - 1) * (up - lo), length.out = 2L * n)
  kords[(n + 2):(2 * n)] <- -kords[n:2]
  kords <- switch(kernel,
    gaussian = stats::dnorm(kords, sd = bw),
    rectangular = {
      a <- bw * sqrt(3)
      ifelse(abs(kords) < a, 0.5 / a, 0)
    },
    triangular = {
      a <- bw * sqrt(6)
      ax <- abs(kords)
      ifelse(ax < a, (1 - ax / a) / a, 0)
    },
    epanechnikov = {
      a <- bw * sqrt(5)
      ax <- abs(kords)
      ifelse(ax < a, 3 / 4 * (1 - (ax / a)^2) / a, 0)
    },
    biweight = {
      a <- bw * sqrt(7)
      ax <- abs(kords)
      ifelse(ax < a, 15 / 16 * (1 - (ax / a)^2)^2 / a, 0)
    },
    cosine = {
      a <- bw / sqrt(1 / 3 - 2 / pi^2)
      ifelse(abs(kords) < a, (1 + cos(pi * kords / a)) / (2 * a), 0)
    },
    optcosine = {
      a <- bw / sqrt(1 - 8 / pi^2)
      ifelse(abs(kords) < a, pi / 4 * cos(pi * kords / (2 * a)) / a, 0)
    })
  kords <- stats::fft(stats::fft(y) * Conj(stats::fft(kords)), inverse = TRUE)
  kords <- pmax.int(0, Re(kords)[1L:n] / length(y))
  xords <- seq.int(lo, up, length.out = n)
  x <- seq.int(from, to, length.out = n_user)
  list(x = x, y = stats::approx(xords, kords, x)$y, bw = bw, n = N)
}
