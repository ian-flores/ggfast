# Thread control for the Rust kernels (rayon). CRAN policy: use at most 2
# cores during checks. Default resolution, first match wins:
#   1. options(ggfast.threads = n)
#   2. OMP_THREAD_LIMIT (set to 2 on CRAN check machines)
#   3. _R_CHECK_LIMIT_CORES_ set and not "false" (set by R CMD check --as-cran) -> 2
#   4. all available cores

default_threads <- function() {
  opt <- getOption("ggfast.threads")
  if (!is.null(opt)) return(max(0L, as.integer(opt)))
  omp <- suppressWarnings(as.integer(Sys.getenv("OMP_THREAD_LIMIT", "")))
  if (!is.na(omp) && omp > 0L) return(omp)
  lim <- Sys.getenv("_R_CHECK_LIMIT_CORES_", "")
  if (nzchar(lim) && !identical(tolower(lim), "false")) return(2L)
  0L
}

#' Number of threads used by ggfast's Rust kernels
#'
#' The parallel kernels (binning, the M4 sort permutation) run in a rayon
#' pool of this size. The default comes from the option `ggfast.threads`,
#' else the environment variable `OMP_THREAD_LIMIT`, else 2 when the
#' variable `_R_CHECK_LIMIT_CORES_` is set (as during CRAN-style checks),
#' else all cores.
#'
#' @param n Number of threads; 0 means all available cores. `NULL` only
#'   reports the current value.
#' @return The effective number of threads (invisibly when setting).
#' @examples
#' ggfast_threads()          # current number of threads
#' old <- ggfast_threads(1)  # use one thread
#' ggfast_threads(old)       # restore
#' @export
ggfast_threads <- function(n = NULL) {
  if (is.null(n)) return(set_threads_raw(.ggfast_state$threads %||% default_threads()))
  .ggfast_state$threads <- max(0L, as.integer(n))
  invisible(set_threads_raw(.ggfast_state$threads))
}

.onLoad <- function(libname, pkgname) {
  set_threads_raw(default_threads())
  invisible()
}
