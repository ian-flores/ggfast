# Reduce a line to its M4 rows before plotting

Reduce a line to its M4 rows before plotting

## Usage

``` r
m4_reduce(data, x = "x", y = "y", n_bins = 1600L)
```

## Arguments

- data:

  Data frame.

- x, y:

  Column names.

- n_bins:

  Number of buckets (pixel width).

## Value

`data` subset to the M4 rows.

## Examples

``` r
library(ggplot2)
set.seed(1)
n <- 1e5
walk <- data.frame(x = seq_len(n), y = cumsum(rnorm(n)))

small <- m4_reduce(walk, n_bins = 500)
nrow(small)
#> [1] 1934
ggplot(small, aes(x, y)) +
  geom_line()
```
