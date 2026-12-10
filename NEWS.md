# ggfast 0.1.0

First release.

* Fast versions of the ggplot2 line, path, ribbon and area layers.
* `geom_point_fast()`, which draws counts per pixel, a summary of a
  numeric colour, or the points themselves as one image per panel.
* Fast histograms, frequency polygons, 2D bins, hexagons, bars and counts
  with the same layer data as ggplot2.
* Fast 1D and 2D densities, boxplots, violins and `stat_summary()`.
* Fast segments, spokes, rugs, rects, tiles and columns.
* `ggfast_enable()` switches large plain ggplot2 layers to the fast
  layers for the session.
* `ggfast_source()` reads DuckDB, database, Arrow and Parquet data in
  batches.
* `ggfast_threads()` sets the number of threads.
* Lower-level layers and kernels: `stat_m4()`, `geom_point_raster()`,
  `m4_indices()`, `m4_reduce()` and `bin2d()`.
