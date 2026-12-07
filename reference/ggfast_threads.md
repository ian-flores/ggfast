# Number of threads used by ggfast's Rust kernels

The parallel kernels (binning, the M4 sort permutation) run in a rayon
pool of this size. The default comes from the option `ggfast.threads`,
else the environment variable `OMP_THREAD_LIMIT`, else 2 when the
variable `_R_CHECK_LIMIT_CORES_` is set (as during CRAN-style checks),
else all cores.

## Usage

``` r
ggfast_threads(n = NULL)
```

## Arguments

- n:

  Number of threads; 0 means all available cores. `NULL` only reports
  the current value.

## Value

The effective number of threads (invisibly when setting).

## Examples

``` r
ggfast_threads()          # current number of threads
#> [1] 4
old <- ggfast_threads(1)  # use one thread
ggfast_threads(old)       # restore
```
