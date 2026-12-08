# Changelog

## ggfast 0.1.0

- [`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
  draws two more kinds of scatter plot, each into one image per panel
  with a cell per device pixel, measured when the panel is drawn:

  - A numeric `colour` mapping: per pixel, the mean (or, with the new
    argument `colour_fun`, the minimum, maximum or last row) of the
    colour variable over the points in the pixel, through the plot’s
    colour scale, so the colourbar, limits, `oob`, transformations and
    `na.value` are those of
    [`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html).
    Summaries are taken in the scale’s transformed space; missing values
    do not enter them. With `colour_fun = "last"` the image is pixel for
    pixel that of `geom_point(shape = ".")` at 72 dpi.
  - `size`, `alpha`, `shape` (16, 19, 20 or `"."`) or `stroke` set as
    constants, with a constant or discrete colour: the points
    themselves, drawn as ragg draws them (its polygon for the circle,
    fill and stroke composited separately) and composited in data order
    in floating point. Measured against
    [`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
    no pixel inside the panel differs by more than 14 of 255 levels;
    ragg’s 8-bit rounding after every point is the main difference in
    dense translucent regions.

  At 10 million rows they drew 85 to 112 times faster than
  [`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html).
  Mapped `shape`, `stroke` or `fill`, other shapes, and colours that are
  neither numeric nor discrete are now drawn by
  [`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
  itself, with a message (mapped size, alpha and shape were ignored with
  a warning before).

- [`ggfast_enable()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
  also switches
  [`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
  layers with a numeric `colour` mapping, or with `size`, `alpha`,
  `shape` (16, 19, 20, `"."`) or `stroke` set, to these modes.

- [`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
  draws a mapped `size` or `alpha` (numeric or discrete), and a numeric
  `colour` together with a set or mapped `size` or `alpha`, as points:
  every row is mapped through the plot’s trained scale and drawn in its
  own colour, size and alpha in data order, as
  [`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
  draws it, with the same legends. With at most 16 distinct sizes in a
  panel each size gets a footprint table; with more, every point is
  rasterised at its exact centre and radius. Measured against
  [`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
  at 1 million rows: at most 10 of 255 levels in any pixel inside the
  panel, 9 to 16 times faster. `colour_fun` other than `"last"` is not
  used then (with a message).
  [`ggfast_enable()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
  switches these
  [`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
  layers too.

- [`geom_freqpoly_fast()`](https://ian-flores.github.io/ggfast/reference/geom_freqpoly_fast.md):
  a drop-in for
  [`geom_freqpoly()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html)
  that bins with the fast histogram stat and gives the same layer data.
  At 10 million rows in three groups it drew about 9 times faster than
  [`geom_freqpoly()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html).

- `ggfast_enable(bins = TRUE)` also switches
  [`geom_freqpoly()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html)
  and
  [`stat_bin()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html)
  layers drawn as lines, steps, areas or points (`geom = "line"`,
  `"step"`, `"area"`, `"point"`). A layer with `stat = "bin"` is only
  switched as a binned layer, never as a line or point layer.

- Three binned layers that give the same layer data as their ggplot2
  counterparts and count in Rust:
  [`geom_histogram_fast()`](https://ian-flores.github.io/ggfast/reference/geom_histogram_fast.md),
  [`geom_bin_2d_fast()`](https://ian-flores.github.io/ggfast/reference/geom_bin_2d_fast.md)
  and
  [`geom_hex_fast()`](https://ian-flores.github.io/ggfast/reference/geom_hex_fast.md)
  (which does not need the hexbin package). They compute the bins with
  the same arithmetic as ggplot2 4.0 (and hexbin 1.28 for hexagons),
  checked against ggplot2’s own breaks at every build, and pass ggplot2
  a few stand-in rows per group and panel instead of every row. Bins
  arguments, weights, groups, positions, facets with free scales,
  transformed scales, Date and date-time positions and ggplot2’s
  warnings all match; sums of non-integer weights can differ in the last
  digits. With scale limits, function-valued arguments and a few other
  cases the data is not reduced (still exact, counted in Rust); groups
  with infinite or (2D, hexagons) missing weights are binned by
  ggplot2’s code with a message. At 10 million rows they drew 9 to 14
  times faster than ggplot2.

- [`ggfast_enable()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
  also switches plain
  [`geom_histogram()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html),
  [`geom_bin_2d()`](https://ggplot2.tidyverse.org/reference/geom_bin_2d.html)
  and
  [`geom_hex()`](https://ggplot2.tidyverse.org/reference/geom_hex.html)
  layers (and
  [`stat_bin()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html),
  [`stat_bin_2d()`](https://ggplot2.tidyverse.org/reference/geom_bin_2d.html)
  and
  [`stat_bin_hex()`](https://ggplot2.tidyverse.org/reference/geom_hex.html)
  with their default geoms;
  [`geom_hex()`](https://ggplot2.tidyverse.org/reference/geom_hex.html)
  only when hexbin is installed), with new arguments `bins` and
  `bin_rows` (default 100,000 rows);
  [`ggfast_enabled()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
  accepts `"bins"`.

- First version. Two ggplot2 layers that reduce big data in Rust before
  ggplot2’s own per-row work:
  [`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
  (M4 decimation per group and panel) and
  [`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
  (one count raster per panel, with a count legend, discrete colour
  blending and exact per-panel pixel grids).

- Four more line-family layers that reduce the data before ggplot2 sees
  it, each a drop-in for its ggplot2 counterpart:

  - [`geom_step_fast()`](https://ian-flores.github.io/ggfast/reference/geom_step_fast.md)
    keeps the M4 rows, which for a step (any `direction`) are the rows
    that give every bucket the same vertical span and the same entry and
    exit values.
  - [`geom_ribbon_fast()`](https://ian-flores.github.io/ggfast/reference/geom_ribbon_fast.md)
    keeps per bucket the first and last row and the extremes of both
    `ymin` and `ymax` (new Rust kernel), so the fill span of every
    bucket and both outlines are kept.
  - [`geom_area_fast()`](https://ian-flores.github.io/ggfast/reference/geom_area_fast.md)
    reduces one area like a ribbon, and stacked areas when every group
    in a panel has the same x values, finite y and one sign: it then
    keeps the same x positions for every group, chosen from the extremes
    of every band boundary (new Rust kernel), and stacks them with a
    vectorised equivalent of
    [`position_stack()`](https://ggplot2.tidyverse.org/reference/position_stack.html)
    that is checked against it once per session. Other stacks (and
    [`position_fill()`](https://ggplot2.tidyverse.org/reference/position_stack.html))
    are drawn unreduced with a message saying why.
  - [`geom_path_fast()`](https://ian-flores.github.io/ggfast/reference/geom_path_fast.md)
    keeps a row whenever the path has moved more than `1 / multiplier`
    pixels (in x or y) from the last row it kept (new Rust kernel), so
    the drawn path stays within 0.35 px of the full one by default; rows
    stay in data order, and groups, NA breaks and facets are kept.
  - [`geom_path_fast()`](https://ian-flores.github.io/ggfast/reference/geom_path_fast.md)
    draws a dense path (one where the reduction would keep more than one
    row per 16 device pixels and more than one row in 16, such as a
    random walk) as one image per panel, stroked at draw time the way
    ragg strokes a polyline (AGG’s stroke outline and cell coverage,
    ported to Rust, clipped to the panel as ragg clips it). With ragg
    the image matches
    [`geom_path()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
    pixel for pixel for one opaque colour, and within 3 levels where
    translucent or differently coloured pieces overlap. A 10-million-row
    random walk now takes about 1.2 s instead of 6.2 s (14.3 s with
    [`geom_path()`](https://ggplot2.tidyverse.org/reference/geom_path.html)).
    New argument `raster` (`NA`, `TRUE`, `FALSE`). Dashed lines, arrows,
    non-round joins and colours that change within a group keep the
    reduced rows, with a message. All four handle groups, facets with
    free scales, NA breaks, transformed scales, coord and scale limits,
    [`coord_flip()`](https://ggplot2.tidyverse.org/reference/coord_flip.html)
    and orientation as
    [`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
    does, draw unreduced under non-linear coords, and leave small data
    as it is. Their help pages give the measured difference from the
    ggplot2 layer.

- [`ggfast_enable()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
  also switches plain
  [`geom_step()`](https://ggplot2.tidyverse.org/reference/geom_path.html),
  [`geom_area()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html),
  [`geom_ribbon()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html)
  and
  [`geom_path()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
  layers. New arguments `steps`, `areas` (areas and ribbons) and `paths`
  follow `lines` unless given; `line_rows` is the threshold for the
  whole line family. Existing calls keep working;
  [`ggfast_enable()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
  with no arguments now switches the new families too, and
  [`ggfast_enabled()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
  accepts `"steps"`, `"areas"` and `"paths"`.

- [`ggfast_enable()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
  and
  [`ggfast_disable()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
  switch plain
  [`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
  and
  [`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
  layers with more than 100,000 rows to
  [`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
  and
  [`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
  for the session, so existing code needs no edits.
  [`ggfast_enabled()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
  reports the state. Lines and points switch separately (`lines`,
  `points`) with their own row thresholds. The switch registers a method
  of ggplot2’s
  [`update_ggplot()`](https://ggplot2.tidyverse.org/reference/update_ggplot.html)
  for layers and removes it again; no ggplot2 function is replaced.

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

- `geom_point_fast(bins = "panel")` measures the panel on an in-memory
  ragg device when the plot is drawn to a ragg device, so legend and
  axis text use the device’s own fonts. Previously it always used
  `pdf(NULL)` (Helvetica metrics), and on Linux systems whose sans font
  is DejaVu Sans a long legend label left the panel about 2 percent
  narrower than the bin grid.

- `geom_point_fast(bins = "panel")` count images now have one cell per
  device pixel exactly, aligned with the pixels, so they are drawn
  without scaling (before, the grid was 0.1 to 1.6 percent off the
  panel’s pixel size, more with long legend labels off ragg, and the
  image was stretched). The panel is measured on an off-screen device of
  the same kind as the real one (cairo and Quartz devices too, not only
  ragg), the count legend is measured again when its labels change, and
  when the panel is drawn at other pixels than measured (a resized
  device, text laid out differently) its rows are binned again for the
  drawn pixels. The legend then stays the one from the build. Costs one
  more proxy layout (about 50 ms) when the legend’s labels change.

- Windows: link `synchronization` and `dbghelp`, which the Rust standard
  library needs in recent rustc releases (installation with rustc
  1.100.1 failed with undefined references to `WaitOnAddress` and
  `WakeByAddressSingle`).
