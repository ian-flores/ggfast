# Changelog

## ggfast 0.1.0

- First version. Two ggplot2 layers that reduce big data in Rust before
  ggplot2’s own per-row work:
  [`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
  (M4 decimation per group and panel) and
  [`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
  (one count raster per panel, with a count legend, discrete colour
  blending and exact per-panel pixel grids).
- Relies on ggplot2 4.0 internals behind a compat layer with canary
  tests; falls back to slower but correct paths with one warning if they
  change.
- Rust kernels are vendored for offline builds and run in a thread pool
  capped at 2 threads under CRAN-style check settings
  ([`ggfast_threads()`](https://ian-flores.github.io/ggfast/reference/ggfast_threads.md)).
- [`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
  computes colour level ids for character columns in Rust (one pass,
  hashing R’s cached strings), with output identical to the previous
  path; mixed-encoding strings and more than 64 levels still use it.
