# Package index

## Lines and paths

Drop-ins for the ggplot2 layers of the same name without `_fast`. A
noisy line or dense path is drawn as an exact image; otherwise the layer
keeps the rows that give every pixel column its extremes.

- [`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
  : Line layer drawn as an exact image, or from each pixel column's
  extremes
- [`geom_step_fast()`](https://ian-flores.github.io/ggfast/reference/geom_step_fast.md)
  : Step layer drawn as an exact image, or from each pixel column's
  extremes
- [`geom_path_fast()`](https://ian-flores.github.io/ggfast/reference/geom_path_fast.md)
  : Path layer reduced to a quarter pixel, or drawn as an image
- [`geom_ribbon_fast()`](https://ian-flores.github.io/ggfast/reference/geom_ribbon_fast.md)
  : Ribbon layer that keeps each pixel column's extremes
- [`geom_area_fast()`](https://ian-flores.github.io/ggfast/reference/geom_area_fast.md)
  : Area layer that keeps each pixel column's extremes

## Points

A drop-in for
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
that draws one image per panel: counts per pixel, a summary of a numeric
colour, or the points themselves.

- [`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
  : Scatter layer for big data, drawn as one image per panel

## Bins and counts

The same layer data as the ggplot2 layers; every row is counted in Rust.

- [`geom_histogram_fast()`](https://ian-flores.github.io/ggfast/reference/geom_histogram_fast.md)
  : Histogram layer that bins in Rust
- [`geom_freqpoly_fast()`](https://ian-flores.github.io/ggfast/reference/geom_freqpoly_fast.md)
  : Frequency polygon layer that bins in Rust
- [`geom_bin_2d_fast()`](https://ian-flores.github.io/ggfast/reference/geom_bin_2d_fast.md)
  : Heatmap of 2D bin counts that bins in Rust
- [`geom_hex_fast()`](https://ian-flores.github.io/ggfast/reference/geom_hex_fast.md)
  : Hexagon heatmap that bins in Rust, without the hexbin package
- [`geom_bar_fast()`](https://ian-flores.github.io/ggfast/reference/geom_bar_fast.md)
  : Bar chart of counts that counts in Rust
- [`geom_count_fast()`](https://ian-flores.github.io/ggfast/reference/geom_count_fast.md)
  : Counts of overlapping points that counts in Rust

## Densities

The same layer data as the ggplot2 layers, to rounding; the passes over
every row run in Rust.

- [`geom_density_fast()`](https://ian-flores.github.io/ggfast/reference/geom_density_fast.md)
  : Smoothed density layer that bins in Rust
- [`geom_density_2d_fast()`](https://ian-flores.github.io/ggfast/reference/geom_density_2d_fast.md)
  [`geom_density_2d_filled_fast()`](https://ian-flores.github.io/ggfast/reference/geom_density_2d_fast.md)
  : 2D density contours with the kernel sums in Rust

## Boxplots, violins and summaries

The same layer data as the ggplot2 layers; each group is summarised from
every row in Rust.

- [`geom_boxplot_fast()`](https://ian-flores.github.io/ggfast/reference/geom_boxplot_fast.md)
  : Boxplots whose statistics are computed in Rust
- [`geom_violin_fast()`](https://ian-flores.github.io/ggfast/reference/geom_violin_fast.md)
  : Violins whose densities are computed in Rust
- [`stat_summary_fast()`](https://ian-flores.github.io/ggfast/reference/stat_summary_fast.md)
  : Summaries of y at each x, computed in Rust

## Small marks and bars

ggplot2 builds the layer as usual; each panel is drawn as one image,
every mark as ragg draws it.

- [`geom_segment_fast()`](https://ian-flores.github.io/ggfast/reference/geom_segment_fast.md)
  [`geom_spoke_fast()`](https://ian-flores.github.io/ggfast/reference/geom_segment_fast.md)
  [`geom_rug_fast()`](https://ian-flores.github.io/ggfast/reference/geom_segment_fast.md)
  : Segments, spokes and rugs drawn as one image per panel
- [`geom_rect_fast()`](https://ian-flores.github.io/ggfast/reference/geom_rect_fast.md)
  [`geom_tile_fast()`](https://ian-flores.github.io/ggfast/reference/geom_rect_fast.md)
  [`geom_col_fast()`](https://ian-flores.github.io/ggfast/reference/geom_rect_fast.md)
  : Rects, tiles and bars drawn as one image per panel

## Everywhere at once

Switch plain ggplot2 layers on large data to the fast layers for the
session, without editing code.

- [`ggfast_enable()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
  [`ggfast_disable()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
  [`ggfast_enabled()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
  : Use the fast layers for every large plot, without changing any code

## Data that does not fit in memory

Read DuckDB, database, Arrow and Parquet data in batches instead of as a
data frame.

- [`ggfast_source()`](https://ian-flores.github.io/ggfast/reference/ggfast_source.md)
  : Read plot data from DuckDB, a database or Arrow in batches

## Lower-level layers

Layers that reduce later, while ggplot2 builds or draws the plot. They
are slower, and are the fallbacks of the fast layers.

- [`stat_m4()`](https://ian-flores.github.io/ggfast/reference/stat_m4.md)
  : M4 reduction as a stat, after ggplot2 has trained its scales
- [`geom_point_raster()`](https://ian-flores.github.io/ggfast/reference/geom_point_raster.md)
  : Scatter binned at draw time into one count image
- [`last_draw_geometry()`](https://ian-flores.github.io/ggfast/reference/last_draw_geometry.md)
  : Pixel geometry of the last images a geom_point_fast() layer drew

## Kernels

The Rust reduction kernels, callable directly, and plain R versions of
the same computations.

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
