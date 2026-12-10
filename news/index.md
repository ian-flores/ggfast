# Changelog

## ggfast 0.1.0

First release.

- Fast versions of the ggplot2 line, path, ribbon and area layers.
- [`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md),
  which draws counts per pixel, a summary of a numeric colour, or the
  points themselves as one image per panel.
- Fast histograms, frequency polygons, 2D bins, hexagons, bars and
  counts with the same layer data as ggplot2.
- Fast 1D and 2D densities, boxplots, violins and
  [`stat_summary()`](https://ggplot2.tidyverse.org/reference/stat_summary.html).
- Fast segments, spokes, rugs, rects, tiles and columns.
- [`ggfast_enable()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
  switches large plain ggplot2 layers to the fast layers for the
  session.
- [`ggfast_source()`](https://ian-flores.github.io/ggfast/reference/ggfast_source.md)
  reads DuckDB, database, Arrow and Parquet data in batches.
- [`ggfast_threads()`](https://ian-flores.github.io/ggfast/reference/ggfast_threads.md)
  sets the number of threads.
- Lower-level layers and kernels:
  [`stat_m4()`](https://ian-flores.github.io/ggfast/reference/stat_m4.md),
  [`geom_point_raster()`](https://ian-flores.github.io/ggfast/reference/geom_point_raster.md),
  [`m4_indices()`](https://ian-flores.github.io/ggfast/reference/m4_indices.md),
  [`m4_reduce()`](https://ian-flores.github.io/ggfast/reference/m4_reduce.md)
  and
  [`bin2d()`](https://ian-flores.github.io/ggfast/reference/bin2d.md).
