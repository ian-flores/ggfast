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
- [`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
  and
  [`geom_step_fast()`](https://ian-flores.github.io/ggfast/reference/geom_step_fast.md)
  draw a noisy line or step (one whose rows travel up and down within a
  pixel column far more than its M4 rows do) as an image of all its rows
  with the same stroking code, rows sorted as
  [`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
  sorts them and stair corners made as `stairstep()` makes them. With
  ragg the image is within one level of
  [`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
  /
  [`geom_step()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
  for one opaque colour, where the M4 rows differ by up to 255 levels;
  smooth lines keep their M4 rows. New argument `raster`.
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
  - with `size`, `alpha`, `shape` (0 to 25 or `"."`) or `stroke` set, or
    `size`, `alpha`, `shape`, `stroke` or `fill` mapped, the points
    themselves, drawn as ragg draws them and composited in data order,
    each in its own shape, colour, fill, size and alpha, with
    [`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)’s
    legends. Shapes other than 16, 19, 20 and `"."` are filled and
    stroked primitive by primitive with the Anti-Grain Geometry port of
    [`geom_path_fast()`](https://ian-flores.github.io/ggfast/reference/geom_path_fast.md),
    within 2 levels of ragg inside the panel.
- For counts, `bins = "panel"` (the default) measures each panel on an
  off-screen device of the same kind as the real one, so that cells and
  device pixels line up and the image is drawn without scaling; a panel
  drawn at other pixels than measured is binned again.
  `bins = "estimate"` and `bins = c(w, h)` set the grid otherwise.
- On
  [`coord_flip()`](https://ggplot2.tidyverse.org/reference/coord_flip.html)
  the count cells are the device pixels too. On non-linear coords
  ([`coord_transform()`](https://ggplot2.tidyverse.org/reference/coord_transform.html),
  [`coord_polar()`](https://ggplot2.tidyverse.org/reference/coord_radial.html),
  [`coord_radial()`](https://ggplot2.tidyverse.org/reference/coord_radial.html))
  every mode works on the positions after the coord’s
  [`transform()`](https://rdrr.io/r/base/transform.html): counts land in
  the device pixel each point is drawn in (with `bins = "panel"`),
  points are drawn where
  [`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
  draws them.
- Shapes drawn as text, a discrete `stroke`, and aesthetics that are
  neither numeric nor discrete are drawn by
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
- [`geom_bar_fast()`](https://ian-flores.github.io/ggfast/reference/geom_bar_fast.md)
  and
  [`geom_count_fast()`](https://ian-flores.github.io/ggfast/reference/geom_count_fast.md)
  give the same layer data as
  [`geom_bar()`](https://ggplot2.tidyverse.org/reference/geom_bar.html)
  and
  [`geom_count()`](https://ggplot2.tidyverse.org/reference/geom_count.html):
  they count the rows per position, group and panel in Rust and pass
  ggplot2 one row per bar or location, whose counts
  [`stat_count()`](https://ggplot2.tidyverse.org/reference/geom_bar.html)
  /
  [`stat_sum()`](https://ggplot2.tidyverse.org/reference/geom_count.html)
  then sum. About 12 to 16 times faster at 10 million rows in the
  benchmarks.
- Binned layers with a constant mapped aesthetic such as
  `aes(group = 1)` no longer fail while setting up the layer.

### Densities

- [`geom_density_fast()`](https://ian-flores.github.io/ggfast/reference/geom_density_fast.md)
  gives
  [`geom_density()`](https://ggplot2.tidyverse.org/reference/geom_density.html)’s
  layer data up to rounding (within 1e-9 of each column’s largest value;
  about 1e-14 measured): it runs
  [`stats::density()`](https://rdrr.io/r/stats/density.html)’s steps
  with the passes over all rows (bandwidth, weight sums, linear binning)
  in Rust and the FFT, interpolation and `bounds` reflection in R, for
  every kernel, bandwidth rule, weights, positions and orientation.
- [`geom_density_2d_fast()`](https://ian-flores.github.io/ggfast/reference/geom_density_2d_fast.md)
  and
  [`geom_density_2d_filled_fast()`](https://ian-flores.github.io/ggfast/reference/geom_density_2d_fast.md)
  compute [`MASS::kde2d()`](https://rdrr.io/pkg/MASS/man/kde2d.html)’s
  exact kernel sums in Rust without its n x 100 matrices, and leave the
  contours to ggplot2’s own code.
- [`ggfast_enable()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
  switches these layers, and
  [`stat_density()`](https://ggplot2.tidyverse.org/reference/geom_density.html)
  layers drawn as areas, lines or points, with new arguments `density`
  and `density_rows`.

### Summaries

- [`geom_boxplot_fast()`](https://ian-flores.github.io/ggfast/reference/geom_boxplot_fast.md),
  [`geom_violin_fast()`](https://ian-flores.github.io/ggfast/reference/geom_violin_fast.md)
  and
  [`stat_summary_fast()`](https://ian-flores.github.io/ggfast/reference/stat_summary_fast.md)
  pass ggplot2 a few stand-in rows per group and panel and compute what
  the stock stat needs from all rows in Rust, in one pass over all
  groups: the quantiles (by selection), outliers, whisker ends and
  counts of each box; each violin’s values, whose density is computed by
  the code of
  [`geom_density_fast()`](https://ian-flores.github.io/ggfast/reference/geom_density_fast.md);
  the named summaries of
  [`stat_summary()`](https://ggplot2.tidyverse.org/reference/stat_summary.html).
- Boxplots, quantiles, medians, minima and maxima are identical to
  ggplot2’s. Means, sums and variances use compensated summation and
  agree with R to about 1e-12 relative (1 unit in the last place in the
  benchmarks); violins use the density layers’ code and match to within
  1e-9 of each column’s largest value. Weighted boxplots and violins,
  `quantile.type` other than 7 and summaries with your own functions are
  computed by ggplot2’s own code.
- 3.6 to 6.8 times faster at 10 million rows in the benchmarks; at 1
  million rows 1.3 to 3.3 times.
  [`ggfast_enable()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
  switches
  [`geom_boxplot()`](https://ggplot2.tidyverse.org/reference/geom_boxplot.html),
  [`geom_violin()`](https://ggplot2.tidyverse.org/reference/geom_violin.html)
  and
  [`stat_summary()`](https://ggplot2.tidyverse.org/reference/stat_summary.html)
  layers with a supported summary (new arguments `summaries` and
  `summary_rows`).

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
  [`geom_bin_2d()`](https://ggplot2.tidyverse.org/reference/geom_bin_2d.html),
  [`geom_hex()`](https://ggplot2.tidyverse.org/reference/geom_hex.html),
  [`geom_bar()`](https://ggplot2.tidyverse.org/reference/geom_bar.html)
  and
  [`geom_count()`](https://ggplot2.tidyverse.org/reference/geom_count.html)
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
  Switched lines, steps and paths are drawn as images under the same
  conditions as the fast layers.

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
