# Package index

## Use it everywhere

Switch plain
[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html),
[`geom_step()`](https://ggplot2.tidyverse.org/reference/geom_path.html),
[`geom_area()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html),
[`geom_ribbon()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html),
[`geom_path()`](https://ggplot2.tidyverse.org/reference/geom_path.html),
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html),
[`geom_histogram()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html),
[`geom_freqpoly()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html),
[`geom_bin_2d()`](https://ggplot2.tidyverse.org/reference/geom_bin_2d.html)
and
[`geom_hex()`](https://ggplot2.tidyverse.org/reference/geom_hex.html)
layers to the fast layers, without editing code.

- [`ggfast_enable()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
  [`ggfast_disable()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
  [`ggfast_enabled()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
  : Use ggfast for every big line, area, scatter and binned plot,
  without changing any code

## Fast layers

Use these in place of the ggplot2 layer of the same name without
`_fast`. They reduce the data to what the device can show before ggplot2
sees it.

- [`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
  : Line layer that reduces the data with M4 before ggplot2 sees it
- [`geom_step_fast()`](https://ian-flores.github.io/ggfast/reference/geom_step_fast.md)
  : Step layer that reduces the data before ggplot2 sees it
- [`geom_area_fast()`](https://ian-flores.github.io/ggfast/reference/geom_area_fast.md)
  : Area layer that reduces the data before ggplot2 sees it
- [`geom_ribbon_fast()`](https://ian-flores.github.io/ggfast/reference/geom_ribbon_fast.md)
  : Ribbon layer that reduces the data before ggplot2 sees it
- [`geom_path_fast()`](https://ian-flores.github.io/ggfast/reference/geom_path_fast.md)
  : Path layer that reduces the data before ggplot2 sees it
- [`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
  : Scatter layer for big data, drawn as one image per panel

## Fast binned layers

Use these in place of the ggplot2 layer of the same name without
`_fast`. They give the same layer data; the counting runs in Rust and
ggplot2 processes a few rows per group instead of every row.

- [`geom_histogram_fast()`](https://ian-flores.github.io/ggfast/reference/geom_histogram_fast.md)
  : Histogram layer that bins in Rust
- [`geom_freqpoly_fast()`](https://ian-flores.github.io/ggfast/reference/geom_freqpoly_fast.md)
  : Frequency polygon layer that bins in Rust
- [`geom_bin_2d_fast()`](https://ian-flores.github.io/ggfast/reference/geom_bin_2d_fast.md)
  : Heatmap of 2D bin counts that bins in Rust
- [`geom_hex_fast()`](https://ian-flores.github.io/ggfast/reference/geom_hex_fast.md)
  : Hexagon heatmap that bins in Rust, without the hexbin package

## Lower-level stats and geoms

Simpler building blocks that reduce the data later, while ggplot2 builds
or draws the plot.

- [`stat_m4()`](https://ian-flores.github.io/ggfast/reference/stat_m4.md)
  : M4 decimation stat for lines
- [`geom_point_raster()`](https://ian-flores.github.io/ggfast/reference/geom_point_raster.md)
  : Scatter drawn as one pixel-resolution density raster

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
- [`last_draw_geometry()`](https://ian-flores.github.io/ggfast/reference/last_draw_geometry.md)
  : Geometry of the last geom_point_fast() rasters drawn by a layer
- [`ggfast`](https://ian-flores.github.io/ggfast/reference/ggfast-package.md)
  [`ggfast-package`](https://ian-flores.github.io/ggfast/reference/ggfast-package.md)
  : ggfast: Fast 'ggplot2' Layers for Large Data
