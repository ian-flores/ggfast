# Changelog

## ggfast 0.1.0

First version. Fast ggplot2 layers that reduce large data, in Rust, to
what the device can show before ggplot2 processes it.

### Lines

- [`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
  keeps, per group, panel and x bucket (4 per pixel by default), the
  first, last, lowest and highest row (M4 decimation), so every line
  keeps its exact range and every bucket its extremes.
- [`geom_step_fast()`](https://ian-flores.github.io/ggfast/reference/geom_step_fast.md)
  keeps the same rows, which for a step in any `direction` give every
  bucket the same vertical span and the same entry and exit values.
- [`geom_ribbon_fast()`](https://ian-flores.github.io/ggfast/reference/geom_ribbon_fast.md)
  keeps per bucket the first and last row and the extremes of both
  `ymin` and `ymax`, so the fill span of every bucket and both outlines
  are kept.
- [`geom_area_fast()`](https://ian-flores.github.io/ggfast/reference/geom_area_fast.md)
  reduces one area like a ribbon, and a stacked area when every group in
  a panel has the same x values, finite y and one sign. It then keeps
  the same x positions for every group, chosen from the extremes of
  every band boundary, and stacks them with a vectorised equivalent of
  [`position_stack()`](https://ggplot2.tidyverse.org/reference/position_stack.html)
  that is checked against it once per session. Other stacks, and
  [`position_fill()`](https://ggplot2.tidyverse.org/reference/position_stack.html),
  are drawn in full with a message.
- [`geom_path_fast()`](https://ian-flores.github.io/ggfast/reference/geom_path_fast.md)
  keeps a row whenever the path has moved more than a quarter of a pixel
  from the last row it kept, so the drawn path stays within 0.35 px of
  the full one. A dense path, such as a random walk, is drawn as one
  image per panel instead, stroked the way ragg strokes a polyline (code
  ported from Anti-Grain Geometry; see `LICENSE.note`). With ragg the
  image is within one level of
  [`geom_path()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
  for a path of one opaque colour; new argument `raster`.
- All five handle groups, facets with free scales, NA breaks,
  transformed scales, coord and scale limits,
  [`coord_flip()`](https://ggplot2.tidyverse.org/reference/coord_flip.html)
  and orientation, draw the full data under non-linear coords, and leave
  small data as it is. Each help page gives the measured difference from
  the ggplot2 layer.

### Points

- [`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
  draws one image per panel, with one cell per device pixel:
  - with x and y only, the number of points per pixel, with a `count`
    legend;
  - with a discrete `colour` (up to 64 levels), the count-weighted mix
    of the level colours, with a colour legend and a `count` legend;
  - with a numeric `colour`, the mean of the colour variable per pixel,
    or with `colour_fun` the minimum, maximum or last row, through the
    plot’s colour scale and with
    [`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)’s
    colourbar;
  - with `size`, `alpha`, `shape` (16, 19, 20 or `"."`) or `stroke` set,
    or `size` or `alpha` mapped, the points themselves, drawn as ragg
    draws them and composited in data order, each in its own colour,
    size and alpha, with
    [`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)’s
    legends.
- For counts, `bins = "panel"` (the default) measures each panel on an
  off-screen device of the same kind as the real one, so that cells and
  device pixels line up and the image is drawn without scaling; a panel
  drawn at other pixels than measured is binned again.
  `bins = "estimate"` and `bins = c(w, h)` set the grid otherwise.
- Mapped `shape`, `stroke` or `fill`, other shapes, and aesthetics that
  are neither numeric nor discrete are drawn by
  [`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
  itself, with a message.

### Bins

- [`geom_histogram_fast()`](https://ian-flores.github.io/ggfast/reference/geom_histogram_fast.md),
  [`geom_freqpoly_fast()`](https://ian-flores.github.io/ggfast/reference/geom_freqpoly_fast.md),
  [`geom_bin_2d_fast()`](https://ian-flores.github.io/ggfast/reference/geom_bin_2d_fast.md)
  and
  [`geom_hex_fast()`](https://ian-flores.github.io/ggfast/reference/geom_hex_fast.md)
  give the same layer data as their ggplot2 counterparts and count every
  row in Rust. They compute the bins with ggplot2 4.0’s arithmetic (and
  hexbin 1.28’s for hexagons, without needing hexbin), checked against
  ggplot2’s own breaks at every build, and pass ggplot2 a few stand-in
  rows per group and panel. Sums of non-integer weights can differ in
  the last digits.

### Everywhere at once

- [`ggfast_enable()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
  switches plain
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
  layers (and
  [`stat_bin()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html),
  [`stat_bin_2d()`](https://ggplot2.tidyverse.org/reference/geom_bin_2d.html)
  and
  [`stat_bin_hex()`](https://ggplot2.tidyverse.org/reference/geom_hex.html)
  layers they cover) to the fast layers above a row threshold, for the
  session. Families switch separately (`lines`, `steps`, `areas`,
  `paths`, `points`, `bins`) with thresholds `line_rows`, `point_rows`
  and `bin_rows`.
  [`ggfast_disable()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
  turns it off and
  [`ggfast_enabled()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
  reports it. No ggplot2 function is replaced: the switch registers a
  method of ggplot2’s
  [`update_ggplot()`](https://ggplot2.tidyverse.org/reference/update_ggplot.html).

### Lower level and setup

- [`stat_m4()`](https://ian-flores.github.io/ggfast/reference/stat_m4.md)
  and
  [`geom_point_raster()`](https://ian-flores.github.io/ggfast/reference/geom_point_raster.md)
  reduce later, while ggplot2 builds or draws the plot.
  [`m4_indices()`](https://ian-flores.github.io/ggfast/reference/m4_indices.md),
  [`m4_reduce()`](https://ian-flores.github.io/ggfast/reference/m4_reduce.md)
  and
  [`bin2d()`](https://ian-flores.github.io/ggfast/reference/bin2d.md)
  expose the Rust kernels, with plain R reference versions.
- The layers rely on ggplot2 4.0 internals behind one compatibility
  file, checked once per session and by tests; if they change, the
  layers fall back to slower paths that draw the right picture, with one
  warning.
- The Rust code runs on a thread pool
  ([`ggfast_threads()`](https://ian-flores.github.io/ggfast/reference/ggfast_threads.md)),
  capped at 2 threads under CRAN-style checks. The Rust dependencies are
  vendored, so building does not download crates. Building needs `rustc`
  \>= 1.80; on Windows also Rtools and the GNU target.
