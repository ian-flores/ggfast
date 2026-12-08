# Changelog

## ggfast 0.1.0

First version. Fast ggplot2 layers for large data: the per-row work is
done in Rust, by reducing the rows, counting or summarising them, or
drawing them into one image per panel, before ggplot2 processes the
layer. The benchmarks article gives the timings.

### Lines and paths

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
  a panel has the same x values, finite y and one sign, keeping the same
  x positions for every group and stacking them with a vectorised
  [`position_stack()`](https://ggplot2.tidyverse.org/reference/position_stack.html)
  checked against ggplot2’s once per session. Other stacks, and
  [`position_fill()`](https://ggplot2.tidyverse.org/reference/position_stack.html),
  are drawn in full with a message.
- [`geom_path_fast()`](https://ian-flores.github.io/ggfast/reference/geom_path_fast.md)
  keeps a row whenever the path has moved more than a quarter of a pixel
  from the last row it kept, so the drawn path stays within 0.35 px of
  the full one.
- A noisy line or step, and a dense path such as a random walk, are
  drawn as one image per panel instead, stroked from every row as ragg
  strokes a polyline (code ported from Anti-Grain Geometry; see
  `LICENSE.note`). With ragg the image is within one level of
  [`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html),
  [`geom_step()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
  or
  [`geom_path()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
  for one opaque colour, where the reduced rows of a noisy line differ
  by up to 255 levels; it is slower than the reduced rows. The argument
  `raster` chooses (`NA`: noisy lines and dense paths as images; `TRUE`:
  always; `FALSE`: never), with its default from the option
  `ggfast.raster`. Ribbons and areas are always reduced rows.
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
    stroked primitive by primitive with the Anti-Grain Geometry port,
    within 2 levels of ragg inside the panel.
- For counts, `bins = "panel"` (the default) measures each panel on an
  off-screen device of the same kind as the real one, so that cells and
  device pixels line up; a panel drawn at other pixels than measured is
  binned again. `bins = "estimate"` and `bins = c(w, h)` set the grid
  otherwise.
- On
  [`coord_flip()`](https://ggplot2.tidyverse.org/reference/coord_flip.html)
  the count cells are the device pixels too. On non-linear coords
  ([`coord_transform()`](https://ggplot2.tidyverse.org/reference/coord_transform.html),
  [`coord_polar()`](https://ggplot2.tidyverse.org/reference/coord_radial.html),
  [`coord_radial()`](https://ggplot2.tidyverse.org/reference/coord_radial.html))
  every mode works on the positions after the coord’s
  [`transform()`](https://rdrr.io/r/base/transform.html).
- Shapes drawn as text, a mapped `stroke` that is not numeric, and
  aesthetics that are neither numeric nor discrete are drawn by
  [`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
  itself, with a message.

### Bins and counts

- [`geom_histogram_fast()`](https://ian-flores.github.io/ggfast/reference/geom_histogram_fast.md),
  [`geom_freqpoly_fast()`](https://ian-flores.github.io/ggfast/reference/geom_freqpoly_fast.md),
  [`geom_bin_2d_fast()`](https://ian-flores.github.io/ggfast/reference/geom_bin_2d_fast.md)
  and
  [`geom_hex_fast()`](https://ian-flores.github.io/ggfast/reference/geom_hex_fast.md)
  give the same layer data as their ggplot2 counterparts and count every
  row in Rust. They compute the bins with ggplot2 4.0’s arithmetic (and
  hexbin 1.28’s for hexagons, without needing hexbin), checked against
  ggplot2’s own breaks at every build, and pass ggplot2 a few stand-in
  rows per group and panel.
- [`geom_bar_fast()`](https://ian-flores.github.io/ggfast/reference/geom_bar_fast.md)
  and
  [`geom_count_fast()`](https://ian-flores.github.io/ggfast/reference/geom_count_fast.md)
  give the same layer data as
  [`geom_bar()`](https://ggplot2.tidyverse.org/reference/geom_bar.html)
  and
  [`geom_count()`](https://ggplot2.tidyverse.org/reference/geom_count.html):
  they count the rows per position, group and panel in Rust and pass
  ggplot2 one row per bar or location.
- Sums of non-integer weights can differ from ggplot2’s in the last
  digits; counts and integer weights are exact.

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
  agree with R to about 1e-12 relative; violins match to within 1e-9 of
  each column’s largest value. Weighted boxplots and violins,
  `quantile.type` other than 7 and summaries with your own functions are
  computed by ggplot2’s own code.

### Small marks and bars

- [`geom_segment_fast()`](https://ian-flores.github.io/ggfast/reference/geom_segment_fast.md),
  [`geom_spoke_fast()`](https://ian-flores.github.io/ggfast/reference/geom_segment_fast.md),
  [`geom_rug_fast()`](https://ian-flores.github.io/ggfast/reference/geom_segment_fast.md),
  [`geom_rect_fast()`](https://ian-flores.github.io/ggfast/reference/geom_rect_fast.md),
  [`geom_tile_fast()`](https://ian-flores.github.io/ggfast/reference/geom_rect_fast.md)
  and
  [`geom_col_fast()`](https://ian-flores.github.io/ggfast/reference/geom_rect_fast.md)
  keep ggplot2’s build and draw each panel as one image, every mark
  stroked or filled as ragg does it. On ragg, opaque rects, tiles and
  bars give the same PNG; overlapping strokes and translucent rects
  differ by a few levels. Arrows, dashed lines, rect borders, `outside`
  rugs, non-linear coords and `clip = "off"` are drawn by the stock
  geom, with a message.
- [`geom_col_fast()`](https://ian-flores.github.io/ggfast/reference/geom_rect_fast.md)
  stacks with a vectorised
  [`position_stack()`](https://ggplot2.tidyverse.org/reference/position_stack.html)
  /
  [`position_fill()`](https://ggplot2.tidyverse.org/reference/position_stack.html),
  checked against ggplot2’s once per session.

### Everywhere at once

- [`ggfast_enable()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
  switches plain ggplot2 layers of every family above to the fast layers
  when they have more than a threshold of rows, for the session: lines,
  steps, areas, ribbons and paths; points; histograms, frequency
  polygons, 2D bins, hexagons, bars and counts (and the
  [`stat_bin()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html),
  [`stat_bin_2d()`](https://ggplot2.tidyverse.org/reference/geom_bin_2d.html),
  [`stat_bin_hex()`](https://ggplot2.tidyverse.org/reference/geom_hex.html),
  [`stat_count()`](https://ggplot2.tidyverse.org/reference/geom_bar.html)
  and
  [`stat_sum()`](https://ggplot2.tidyverse.org/reference/geom_count.html)
  layers they cover); densities; boxplots, violins and
  [`stat_summary()`](https://ggplot2.tidyverse.org/reference/stat_summary.html)
  layers with a supported summary; segments, spokes, rugs, rects, tiles,
  columns and `geom_bar(stat = "identity")`.
- Families switch separately (`lines`, `steps`, `areas`, `paths`,
  `points`, `bins`, `density`, `summaries`, `marks`) with thresholds
  `line_rows`, `point_rows`, `bin_rows`, `density_rows`, `summary_rows`
  and `mark_rows`; `raster` sets how switched lines and paths are drawn.
  [`ggfast_disable()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
  turns it off and
  [`ggfast_enabled()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
  reports it.
- No ggplot2 function is replaced: the switch registers a method of
  ggplot2’s
  [`update_ggplot()`](https://ggplot2.tidyverse.org/reference/update_ggplot.html).

### Data sources

- [`ggfast_source()`](https://ian-flores.github.io/ggfast/reference/ggfast_source.md)
  wraps a lazy dbplyr table (DuckDB or another DBI backend), an Arrow
  Table, Dataset, RecordBatchReader or query, or the path of a Parquet
  or CSV file, as plot or layer data. The fast layers also take a lazy
  table or Arrow object as `data` directly. Only the columns the
  aesthetics and facets use are read.
- The count image of
  [`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
  (no colour or a discrete one), the binned and count layers and
  [`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
  and
  [`geom_step_fast()`](https://ian-flores.github.io/ggfast/reference/geom_step_fast.md)
  with `raster = FALSE` read the source in batches and merge the
  batches’ results, so their memory use does not grow with the number of
  rows; the layer data, legends and pictures equal those of the plot of
  the collected data. Other layers and modes read the columns they need
  into a data frame, with a message. Reading in batches takes longer
  than `collect()`.
- ggplot2’s own layers cannot read a
  [`ggfast_source()`](https://ian-flores.github.io/ggfast/reference/ggfast_source.md)
  and say so.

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
