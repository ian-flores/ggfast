# 2D count binning to a w x h grid (Rust)

Orientation: returns an integer matrix with `w` rows and `h` columns.
Element (`i`, `j`) is the number of points in x-bin `i` (left to right)
and y-bin `j` (bottom to top), i.e. the same layout as
`table(xbin, ybin)`. The bin of a value `v` is the floor of
`(v - lo) * n / (hi - lo)`, clamped to the last bin, so points exactly
on `xmax` or `ymax` land in the last bin. Points that are non-finite, or
outside the x range (`xmin` to `xmax`) or the y range (`ymin` to
`ymax`), are skipped.

## Usage

``` r
bin2d(x, y, xmin, xmax, ymin, ymax, w, h, parallel = FALSE)
```

## Arguments

- x, y:

  Numeric vectors of equal length.

- xmin, xmax, ymin, ymax:

  Finite binning range (inclusive).

- w, h:

  Number of bins in x and y.

- parallel:

  Use the rayon multi-threaded kernel.

## Value

Integer matrix `w x h`.

## Examples

``` r
library(ggplot2)
set.seed(1)
x <- rnorm(1e5)
y <- rnorm(1e5)
counts <- bin2d(x, y, xmin = -4, xmax = 4, ymin = -4, ymax = 4, w = 80, h = 60)
dim(counts)
#> [1] 80 60
sum(counts)
#> [1] 99988

# Rows are x bins, columns are y bins
grid <- expand.grid(x = seq_len(80), y = seq_len(60))
grid$count <- as.vector(counts)
ggplot(grid, aes(x, y, fill = count)) +
  geom_raster()
```
