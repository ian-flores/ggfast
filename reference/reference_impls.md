# Plain-R reference implementations (used in tests and benchmarks)

`m4_indices_r()` is a vectorised base-R M4 with the same semantics as
[`m4_indices()`](https://ian-flores.github.io/ggfast/reference/m4_indices.md)
(same bucket arithmetic, first occurrence on ties). `m4_indices_dt()` is
the same with data.table grouping. `bin2d_r()` uses floor arithmetic +
[`tabulate()`](https://rdrr.io/r/base/tabulate.html);
`bin2d_findinterval()` uses
[`findInterval()`](https://rdrr.io/r/base/findInterval.html) against
explicit breaks; `bin2d_dt()` uses data.table.

## Usage

``` r
m4_indices_r(x, y, n_bins)

m4_indices_dt(x, y, n_bins)

bin2d_r(x, y, xmin, xmax, ymin, ymax, w, h)

bin2d_findinterval(x, y, xmin, xmax, ymin, ymax, w, h)

bin2d_dt(x, y, xmin, xmax, ymin, ymax, w, h)
```

## Arguments

- x, y, n_bins, xmin, xmax, ymin, ymax, w, h:

  See
  [`m4_indices()`](https://ian-flores.github.io/ggfast/reference/m4_indices.md),
  [`bin2d()`](https://ian-flores.github.io/ggfast/reference/bin2d.md).

## Examples

``` r
set.seed(1)
x <- seq_len(1e4)
y <- cumsum(rnorm(1e4))
identical(m4_indices_r(x, y, 100), m4_indices(x, y, 100))
#> [1] TRUE
identical(m4_indices_dt(x, y, 100), m4_indices(x, y, 100))
#> [1] TRUE

u <- runif(1e4)
v <- runif(1e4)
identical(bin2d_r(u, v, 0, 1, 0, 1, 20, 10), bin2d(u, v, 0, 1, 0, 1, 20, 10))
#> [1] TRUE
```
