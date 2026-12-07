# Package index

## Fast layers

Drop-in ggplot2 layers that reduce big data to what the device can show
before ggplot2 does its per-row work.

- [`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
  : Line layer that reduces the data with M4 before ggplot2 sees it
- [`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
  : Scatter layer binned to a count raster before ggplot2 sees the data

## Lower-level stats and geoms

The stat and geom building blocks behind the fast layers, usable on
their own.

- [`stat_m4()`](https://ian-flores.github.io/ggfast/reference/stat_m4.md)
  : M4 decimation stat for lines
- [`geom_point_raster()`](https://ian-flores.github.io/ggfast/reference/geom_point_raster.md)
  : Scatter drawn as one pixel-resolution density raster

## Kernels

The Rust kernels, callable directly, plus plain-R reference
implementations used in tests and benchmarks.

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

## Utilities

- [`ggfast_threads()`](https://ian-flores.github.io/ggfast/reference/ggfast_threads.md)
  : Number of threads used by ggfast's Rust kernels
- [`last_draw_geometry()`](https://ian-flores.github.io/ggfast/reference/last_draw_geometry.md)
  : Geometry of the last geom_point_fast() rasters drawn by a layer
