# Pixel geometry of the last images a geom_point_fast() layer drew

For diagnostics: per panel, the device pixels the image covered and the
number of cells it holds. A ratio of 1 means one cell per pixel.

## Usage

``` r
last_draw_geometry(layer)
```

## Arguments

- layer:

  A layer returned by
  [`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
  (e.g. `p@layers[[1]]`).

## Value

A data frame with one row per drawn panel (columns panel, raster_px_w,
raster_px_h, cells_w, cells_h, rebinned, ratio_w, ratio_h), or NULL.
`rebinned` is `TRUE` when a count image was binned again at draw time
because the panel's pixels differed from those measured when the plot
was built.

## Examples

``` r
library(ggplot2)
set.seed(1)
pts <- data.frame(x = rnorm(1e4), y = rnorm(1e4))
p <- ggplot(pts, aes(x, y)) +
  geom_point_fast()
print(p)


# A ratio of 1 means one bin per device pixel
last_draw_geometry(p@layers[[1]])
#>   panel raster_px_w raster_px_h cells_w cells_h rebinned ratio_w ratio_h
#> 1     1         391         444     391     444    FALSE       1       1
```
