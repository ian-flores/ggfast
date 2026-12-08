# Package index

## Use it everywhere

Switch plain ggplot2 layers on large data to the fast layers for the
session, without editing code.

- [`ggfast_enable()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
  [`ggfast_disable()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
  [`ggfast_enabled()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
  : Use the fast layers for every large plot, without changing any code

## Lines, areas and paths

Drop-ins for the ggplot2 layer of the same name without `_fast`. They
keep the rows that give every pixel column its extremes; a dense path is
drawn as an image.

- [`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
  : Line layer that keeps each pixel column's extremes
- [`geom_step_fast()`](https://ian-flores.github.io/ggfast/reference/geom_step_fast.md)
  : Step layer that keeps each pixel column's extremes
- [`geom_ribbon_fast()`](https://ian-flores.github.io/ggfast/reference/geom_ribbon_fast.md)
  : Ribbon layer that keeps each pixel column's extremes
- [`geom_area_fast()`](https://ian-flores.github.io/ggfast/reference/geom_area_fast.md)
  : Area layer that keeps each pixel column's extremes
- [`geom_path_fast()`](https://ian-flores.github.io/ggfast/reference/geom_path_fast.md)
  : Path layer reduced to a quarter pixel, or drawn as an image

## Scatter plots

A drop-in for
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
that draws one image per panel: counts, a summary of a numeric colour,
or the points themselves.

- [`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
  : Scatter layer for big data, drawn as one image per panel
- [`last_draw_geometry()`](https://ian-flores.github.io/ggfast/reference/last_draw_geometry.md)
  : Pixel geometry of the last images a geom_point_fast() layer drew

## Histograms, 2D bins and hexagons

Drop-ins that give the same layer data as the ggplot2 layers and count
every row in Rust.

- [`geom_histogram_fast()`](https://ian-flores.github.io/ggfast/reference/geom_histogram_fast.md)
  : Histogram layer that bins in Rust
- [`geom_freqpoly_fast()`](https://ian-flores.github.io/ggfast/reference/geom_freqpoly_fast.md)
  : Frequency polygon layer that bins in Rust
- [`geom_bin_2d_fast()`](https://ian-flores.github.io/ggfast/reference/geom_bin_2d_fast.md)
  : Heatmap of 2D bin counts that bins in Rust
- [`geom_hex_fast()`](https://ian-flores.github.io/ggfast/reference/geom_hex_fast.md)
  : Hexagon heatmap that bins in Rust, without the hexbin package

## Lower-level layers

Layers that reduce later, while ggplot2 builds or draws the plot. They
are slower, and are the fallbacks of the fast layers.

- [`stat_m4()`](https://ian-flores.github.io/ggfast/reference/stat_m4.md)
  : M4 reduction as a stat, after ggplot2 has trained its scales
- [`geom_point_raster()`](https://ian-flores.github.io/ggfast/reference/geom_point_raster.md)
  : Scatter binned at draw time into one count image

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
