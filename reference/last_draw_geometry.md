# Geometry of the last geom_point_fast() rasters drawn by a layer

For diagnostics: per panel, the device pixels the raster covered versus
the number of bins it holds. A ratio of 1 means one bin per pixel.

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
raster_px_h, cells_w, cells_h, ratio_w, ratio_h), or NULL.
