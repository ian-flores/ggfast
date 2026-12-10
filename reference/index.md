# Package index

## Lines and paths

- [`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
  : Fast line layer for large data
- [`geom_step_fast()`](https://ian-flores.github.io/ggfast/reference/geom_step_fast.md)
  : Fast step layer for large data
- [`geom_path_fast()`](https://ian-flores.github.io/ggfast/reference/geom_path_fast.md)
  : Fast path layer for large data
- [`geom_ribbon_fast()`](https://ian-flores.github.io/ggfast/reference/geom_ribbon_fast.md)
  : Fast ribbon layer for large data
- [`geom_area_fast()`](https://ian-flores.github.io/ggfast/reference/geom_area_fast.md)
  : Fast area layer for large data

## Points

Counts per pixel, a summary of a numeric colour, or the points
themselves.

- [`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
  : Fast scatter layer for large data

## Bins and counts

- [`geom_histogram_fast()`](https://ian-flores.github.io/ggfast/reference/geom_histogram_fast.md)
  : Fast histogram layer for large data
- [`geom_freqpoly_fast()`](https://ian-flores.github.io/ggfast/reference/geom_freqpoly_fast.md)
  : Fast frequency polygon layer for large data
- [`geom_bin_2d_fast()`](https://ian-flores.github.io/ggfast/reference/geom_bin_2d_fast.md)
  : Fast 2D bin layer for large data
- [`geom_hex_fast()`](https://ian-flores.github.io/ggfast/reference/geom_hex_fast.md)
  : Fast hexagon layer for large data
- [`geom_bar_fast()`](https://ian-flores.github.io/ggfast/reference/geom_bar_fast.md)
  : Fast bar chart layer for large data
- [`geom_count_fast()`](https://ian-flores.github.io/ggfast/reference/geom_count_fast.md)
  : Fast count layer for large data

## Densities

- [`geom_density_fast()`](https://ian-flores.github.io/ggfast/reference/geom_density_fast.md)
  : Fast density layer for large data
- [`geom_density_2d_fast()`](https://ian-flores.github.io/ggfast/reference/geom_density_2d_fast.md)
  [`geom_density_2d_filled_fast()`](https://ian-flores.github.io/ggfast/reference/geom_density_2d_fast.md)
  : Fast 2D density layers for large data

## Boxplots, violins and summaries

- [`geom_boxplot_fast()`](https://ian-flores.github.io/ggfast/reference/geom_boxplot_fast.md)
  : Fast boxplot layer for large data
- [`geom_violin_fast()`](https://ian-flores.github.io/ggfast/reference/geom_violin_fast.md)
  : Fast violin layer for large data
- [`stat_summary_fast()`](https://ian-flores.github.io/ggfast/reference/stat_summary_fast.md)
  : Fast summary layer for large data

## Small marks and bars

- [`geom_segment_fast()`](https://ian-flores.github.io/ggfast/reference/geom_segment_fast.md)
  [`geom_spoke_fast()`](https://ian-flores.github.io/ggfast/reference/geom_segment_fast.md)
  [`geom_rug_fast()`](https://ian-flores.github.io/ggfast/reference/geom_segment_fast.md)
  : Fast segment, spoke and rug layers for large data
- [`geom_rect_fast()`](https://ian-flores.github.io/ggfast/reference/geom_rect_fast.md)
  [`geom_tile_fast()`](https://ian-flores.github.io/ggfast/reference/geom_rect_fast.md)
  [`geom_col_fast()`](https://ian-flores.github.io/ggfast/reference/geom_rect_fast.md)
  : Fast rect, tile and bar layers for large data

## Everywhere at once

- [`ggfast_enable()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
  [`ggfast_disable()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
  [`ggfast_enabled()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
  : Use the fast layers for every large plot

## Data that does not fit in memory

- [`ggfast_source()`](https://ian-flores.github.io/ggfast/reference/ggfast_source.md)
  : Read plot data from DuckDB, a database or Arrow in batches

## Lower-level layers

Slower layers that the fast layers fall back to.

- [`stat_m4()`](https://ian-flores.github.io/ggfast/reference/stat_m4.md)
  : M4 reduction as a stat, after ggplot2 has trained its scales
- [`geom_point_raster()`](https://ian-flores.github.io/ggfast/reference/geom_point_raster.md)
  : Scatter binned at draw time into one count image
- [`last_draw_geometry()`](https://ian-flores.github.io/ggfast/reference/last_draw_geometry.md)
  : Pixel geometry of the last images a geom_point_fast() layer drew

## Kernels

The Rust kernels, and plain R versions for comparison.

- [`m4_indices()`](https://ian-flores.github.io/ggfast/reference/m4_indices.md)
  : M4 decimation indices (Rust)
- [`m4_reduce()`](https://ian-flores.github.io/ggfast/reference/m4_reduce.md)
  : Reduce a line to its M4 rows before plotting
- [`bin2d()`](https://ian-flores.github.io/ggfast/reference/bin2d.md) :
  2D count binning to a w x h grid (Rust)
- [`m4_indices_r()`](https://ian-flores.github.io/ggfast/reference/reference_impls.md)
  [`m4_indices_dt()`](https://ian-flores.github.io/ggfast/reference/reference_impls.md)
  [`bin2d_r()`](https://ian-flores.github.io/ggfast/reference/reference_impls.md)
  [`bin2d_findinterval()`](https://ian-flores.github.io/ggfast/reference/reference_impls.md)
  [`bin2d_dt()`](https://ian-flores.github.io/ggfast/reference/reference_impls.md)
  : Plain-R reference implementations (used in tests and benchmarks)

## Configuration

- [`ggfast_threads()`](https://ian-flores.github.io/ggfast/reference/ggfast_threads.md)
  : Number of threads used by ggfast's Rust kernels
- [`ggfast`](https://ian-flores.github.io/ggfast/reference/ggfast-package.md)
  [`ggfast-package`](https://ian-flores.github.io/ggfast/reference/ggfast-package.md)
  : ggfast: Fast 'ggplot2' Layers for Large Data
