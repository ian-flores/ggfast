# M4 decimation indices (Rust)

Buckets the finite x range into `n_bins` equal-width buckets and keeps,
per non-empty bucket, the first and last row and the rows holding the
minimum and maximum y (first occurrence on ties), following Jugel et al.
(2014). `x` is assumed sorted ascending (required for the kept rows to
draw the same line; the kernel does not check). Rows with non-finite x
or y are skipped, so NA gaps in a line are bridged rather than broken.

## Usage

``` r
m4_indices(x, y, n_bins)
```

## Arguments

- x, y:

  Numeric vectors of equal length.

- n_bins:

  Number of buckets (typically the pixel width of the panel).

## Value

Sorted unique 1-based integer row indices.

## Examples

``` r
library(ggplot2)
set.seed(4)
x <- seq_len(2000)
y <- cumsum(rnorm(2000))
keep <- m4_indices(x, y, n_bins = 25)
length(keep)
#> [1] 93

# The kept rows trace the outline of the full line
d <- data.frame(x, y)
ggplot(d, aes(x, y)) +
  geom_line(colour = "#c4a77a") +
  geom_line(data = d[keep, ], colour = "#2b1f12") +
  geom_point(data = d[keep, ])
```
