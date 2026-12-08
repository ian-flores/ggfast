# ggfast 0.1.0

First version. Fast ggplot2 layers that reduce large data, in Rust,
to what the device can show before ggplot2 processes it.

## Lines

* `geom_line_fast()` keeps, per group, panel and x bucket (4 per pixel by
  default), the first, last, lowest and highest row (M4 decimation), so
  every line keeps its exact range and every bucket its extremes.
* `geom_step_fast()` keeps the same rows, which for a step in any
  `direction` give every bucket the same vertical span and the same entry
  and exit values.
* `geom_ribbon_fast()` keeps per bucket the first and last row and the
  extremes of both `ymin` and `ymax`, so the fill span of every bucket and
  both outlines are kept.
* `geom_area_fast()` reduces one area like a ribbon, and a stacked area
  when every group in a panel has the same x values, finite y and one
  sign. It then keeps the same x positions for every group, chosen from the
  extremes of every band boundary, and stacks them with a vectorised
  equivalent of `position_stack()` that is checked against it once per
  session. Other stacks, and `position_fill()`, are drawn in full with a
  message.
* `geom_path_fast()` keeps a row whenever the path has moved more than a
  quarter of a pixel from the last row it kept, so the drawn path stays
  within 0.35 px of the full one. A dense path, such as a random walk, is
  drawn as one image per panel instead, stroked the way ragg strokes a
  polyline (code ported from Anti-Grain Geometry; see `LICENSE.note`).
  With ragg the image is within one level of `geom_path()` for a path of
  one opaque colour; new argument `raster`.
* `geom_line_fast()` and `geom_step_fast()` draw a noisy line or step (one
  whose rows travel up and down within a pixel column far more than its M4
  rows do) as an image of all its rows with the same stroking code, rows
  sorted as `geom_line()` sorts them and stair corners made as
  `stairstep()` makes them. With ragg the image is within one level of
  `geom_line()` / `geom_step()` for one opaque colour, where the M4 rows
  differ by up to 255 levels; smooth lines keep their M4 rows. New
  argument `raster`.
* All five handle groups, facets with free scales, NA breaks, transformed
  scales, coord and scale limits, `coord_flip()` and orientation, draw the
  full data under non-linear coords, and leave small data as it is. Each
  help page gives the measured difference from the ggplot2 layer.

## Points

* `geom_point_fast()` draws one image per panel, with one cell per device
  pixel:
  * with x and y only, the number of points per pixel, with a `count`
    legend;
  * with a discrete `colour` (up to 64 levels), the count-weighted mix of
    the level colours, with a colour legend and a `count` legend;
  * with a numeric `colour`, the mean of the colour variable per pixel, or
    with `colour_fun` the minimum, maximum or last row, through the plot's
    colour scale and with `geom_point()`'s colourbar;
  * with `size`, `alpha`, `shape` (0 to 25 or `"."`) or `stroke` set, or
    `size`, `alpha`, `shape`, `stroke` or `fill` mapped, the points
    themselves, drawn as ragg draws them and composited in data order,
    each in its own shape, colour, fill, size and alpha, with
    `geom_point()`'s legends. Shapes other than 16, 19, 20 and `"."` are
    filled and stroked primitive by primitive with the Anti-Grain Geometry
    port of `geom_path_fast()`, within 2 levels of ragg inside the panel.
* For counts, `bins = "panel"` (the default) measures each panel on an
  off-screen device of the same kind as the real one, so that cells and
  device pixels line up and the image is drawn without scaling; a panel
  drawn at other pixels than measured is binned again. `bins = "estimate"`
  and `bins = c(w, h)` set the grid otherwise.
* On `coord_flip()` the count cells are the device pixels too. On
  non-linear coords (`coord_transform()`, `coord_polar()`,
  `coord_radial()`) every mode works on the positions after the coord's
  `transform()`: counts land in the device pixel each point is drawn in
  (with `bins = "panel"`), points are drawn where `geom_point()` draws
  them.
* Shapes drawn as text, a discrete `stroke`, and aesthetics that are
  neither numeric nor discrete are drawn by `geom_point()` itself, with a
  message.

## Bins

* `geom_histogram_fast()`, `geom_freqpoly_fast()`, `geom_bin_2d_fast()`
  and `geom_hex_fast()` give the same layer data as their ggplot2
  counterparts and count every row in Rust. They compute the bins with
  ggplot2 4.0's arithmetic (and hexbin 1.28's for hexagons, without
  needing hexbin), checked against ggplot2's own breaks at every build,
  and pass ggplot2 a few stand-in rows per group and panel. Sums of
  non-integer weights can differ in the last digits.
* `geom_bar_fast()` and `geom_count_fast()` give the same layer data as
  `geom_bar()` and `geom_count()`: they count the rows per position, group
  and panel in Rust and pass ggplot2 one row per bar or location, whose
  counts `stat_count()` / `stat_sum()` then sum. About 12 to 16 times
  faster at 10 million rows in the benchmarks.
* Binned layers with a constant mapped aesthetic such as
  `aes(group = 1)` no longer fail while setting up the layer.

## Densities

* `geom_density_fast()` gives `geom_density()`'s layer data up to
  rounding (within 1e-9 of each column's largest value; about 1e-14
  measured): it runs `stats::density()`'s steps with the passes over all
  rows (bandwidth, weight sums, linear binning) in Rust and the FFT,
  interpolation and `bounds` reflection in R, for every kernel, bandwidth
  rule, weights, positions and orientation.
* `geom_density_2d_fast()` and `geom_density_2d_filled_fast()` compute
  `MASS::kde2d()`'s exact kernel sums in Rust without its n x 100
  matrices, and leave the contours to ggplot2's own code.
* `ggfast_enable()` switches these layers, and `stat_density()` layers
  drawn as areas, lines or points, with new arguments `density` and
  `density_rows`.

## Summaries

* `geom_boxplot_fast()`, `geom_violin_fast()` and `stat_summary_fast()`
  pass ggplot2 a few stand-in rows per group and panel and compute what
  the stock stat needs from all rows in Rust, in one pass over all groups:
  the quantiles (by selection), outliers, whisker ends and counts of each
  box; each violin's values, whose density is computed by the code of
  `geom_density_fast()`; the named summaries of `stat_summary()`.
* Boxplots, quantiles, medians, minima and maxima are identical to
  ggplot2's. Means, sums and variances use compensated summation and
  agree with R to about 1e-12 relative (1 unit in the last place in the
  benchmarks); violins use the density layers' code and match to within
  1e-9 of each column's largest value. Weighted boxplots and violins, `quantile.type` other than 7 and
  summaries with your own functions are computed by ggplot2's own code.
* 3.6 to 6.8 times faster at 10 million rows in the benchmarks; at 1
  million rows 1.3 to 3.3 times. `ggfast_enable()` switches `geom_boxplot()`,
  `geom_violin()` and `stat_summary()` layers with a supported summary
  (new arguments `summaries` and `summary_rows`).

## Small marks

* `geom_segment_fast()`, `geom_spoke_fast()`, `geom_rug_fast()`,
  `geom_rect_fast()`, `geom_tile_fast()` and `geom_col_fast()` keep
  ggplot2's build and draw each panel as one image, every mark stroked or
  filled as ragg does it (AGG cells for strokes; ragg's rounding of rect
  corners to whole pixels). On ragg, opaque rects, tiles and bars give the
  same PNG; overlapping strokes and translucent rects differ by a few
  levels. Arrows, dashed lines, rect borders, `outside` rugs, non-linear
  coords and `clip = "off"` are drawn by the stock geom, with a message.
* `geom_col_fast()` stacks with a vectorised `position_stack()` /
  `position_fill()`, checked against ggplot2's once per session.
* About 4x faster than the stock layers for segments and rugs at 1e6 and
  1e7 rows, 2 to 3x for rects, 14x for stacked bars at 1e6; tiles gain
  1.5x, as ggplot2's build is most of their time.

## Everywhere at once

* `ggfast_enable()` switches plain `geom_line()`, `geom_step()`,
  `geom_area()`, `geom_ribbon()`, `geom_path()`, `geom_point()`,
  `geom_histogram()`, `geom_freqpoly()`, `geom_bin_2d()`, `geom_hex()`,
  `geom_bar()` and `geom_count()` layers (and `stat_bin()`, `stat_bin_2d()` and `stat_bin_hex()` layers
  they cover) to the fast layers above a row threshold, for the session.
  Families switch separately (`lines`, `steps`, `areas`, `paths`,
  `points`, `bins`) with thresholds `line_rows`, `point_rows` and
  `bin_rows`. `ggfast_disable()` turns it off and `ggfast_enabled()`
  reports it. No ggplot2 function is replaced: the switch registers a
  method of ggplot2's `update_ggplot()`. Switched lines, steps and paths
  are drawn as images under the same conditions as the fast layers.
* `ggfast_enable(marks = TRUE, mark_rows = 1e5)` also switches plain
  `geom_segment()`, `geom_spoke()`, `geom_rug()`, `geom_rect()`,
  `geom_tile()`, `geom_col()` and `geom_bar(stat = "identity")` layers.

## Data sources

* `ggfast_source()` wraps a lazy dbplyr table (DuckDB or another DBI
  backend), an Arrow Table, Dataset, RecordBatchReader or query, or the
  path of a Parquet or CSV file, as plot or layer data. The fast layers
  also take a lazy table or Arrow object as `data` directly. Only the
  columns the aesthetics and facets use are read.
* The count image of `geom_point_fast()` (no colour or a discrete one),
  the binned and count layers and the M4 rows of `geom_line_fast()` and
  `geom_step_fast()` with `raster = FALSE` read the source in batches and
  merge the batches' results, so their memory use does not grow with the
  number of rows. Groups, facets and discrete colours work, and the layer
  data, legends and pictures equal those of the plot of the collected
  data. Other layers and modes read the columns they need into a data
  frame, with a message.
* ggplot2's own layers cannot read a `ggfast_source()` and say so.

## Lower level and setup

* `stat_m4()` and `geom_point_raster()` reduce later, while ggplot2 builds
  or draws the plot. `m4_indices()`, `m4_reduce()` and `bin2d()` expose the
  Rust kernels, with plain R reference versions.
* The layers rely on ggplot2 4.0 internals behind one compatibility file,
  checked once per session and by tests; if they change, the layers fall
  back to slower paths that draw the right picture, with one warning.
* The Rust code runs on a thread pool (`ggfast_threads()`), capped at 2
  threads under CRAN-style checks. The Rust dependencies are vendored, so
  building does not download crates. Building needs `rustc` >= 1.80; on
  Windows also Rtools and the GNU target.
