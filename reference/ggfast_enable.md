# Use the fast layers for every large plot, without changing any code

`ggfast_enable()` makes plain
[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html),
[`geom_step()`](https://ggplot2.tidyverse.org/reference/geom_path.html),
[`geom_area()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html),
[`geom_ribbon()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html),
[`geom_path()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
and
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
layers draw through
[`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md),
[`geom_step_fast()`](https://ian-flores.github.io/ggfast/reference/geom_step_fast.md),
[`geom_area_fast()`](https://ian-flores.github.io/ggfast/reference/geom_area_fast.md),
[`geom_ribbon_fast()`](https://ian-flores.github.io/ggfast/reference/geom_ribbon_fast.md),
[`geom_path_fast()`](https://ian-flores.github.io/ggfast/reference/geom_path_fast.md)
and
[`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md),
and plain
[`geom_histogram()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html),
[`geom_freqpoly()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html),
[`geom_bin_2d()`](https://ggplot2.tidyverse.org/reference/geom_bin_2d.html),
[`geom_hex()`](https://ggplot2.tidyverse.org/reference/geom_hex.html),
[`geom_bar()`](https://ggplot2.tidyverse.org/reference/geom_bar.html)
and
[`geom_count()`](https://ggplot2.tidyverse.org/reference/geom_count.html)
layers bin or count through
[`geom_histogram_fast()`](https://ian-flores.github.io/ggfast/reference/geom_histogram_fast.md),
[`geom_freqpoly_fast()`](https://ian-flores.github.io/ggfast/reference/geom_freqpoly_fast.md),
[`geom_bin_2d_fast()`](https://ian-flores.github.io/ggfast/reference/geom_bin_2d_fast.md),
[`geom_hex_fast()`](https://ian-flores.github.io/ggfast/reference/geom_hex_fast.md),
[`geom_bar_fast()`](https://ian-flores.github.io/ggfast/reference/geom_bar_fast.md)
and
[`geom_count_fast()`](https://ian-flores.github.io/ggfast/reference/geom_count_fast.md),
and plain
[`geom_density()`](https://ggplot2.tidyverse.org/reference/geom_density.html),
[`geom_density_2d()`](https://ggplot2.tidyverse.org/reference/geom_density_2d.html)
and
[`geom_density_2d_filled()`](https://ggplot2.tidyverse.org/reference/geom_density_2d.html)
layers compute through
[`geom_density_fast()`](https://ian-flores.github.io/ggfast/reference/geom_density_fast.md),
[`geom_density_2d_fast()`](https://ian-flores.github.io/ggfast/reference/geom_density_2d_fast.md)
and
[`geom_density_2d_filled_fast()`](https://ian-flores.github.io/ggfast/reference/geom_density_2d_fast.md),
plain
[`geom_boxplot()`](https://ggplot2.tidyverse.org/reference/geom_boxplot.html),
[`geom_violin()`](https://ggplot2.tidyverse.org/reference/geom_violin.html)
and
[`stat_summary()`](https://ggplot2.tidyverse.org/reference/stat_summary.html)
layers compute through
[`geom_boxplot_fast()`](https://ian-flores.github.io/ggfast/reference/geom_boxplot_fast.md),
[`geom_violin_fast()`](https://ian-flores.github.io/ggfast/reference/geom_violin_fast.md)
and
[`stat_summary_fast()`](https://ian-flores.github.io/ggfast/reference/stat_summary_fast.md),
and plain
[`geom_segment()`](https://ggplot2.tidyverse.org/reference/geom_segment.html),
[`geom_spoke()`](https://ggplot2.tidyverse.org/reference/geom_spoke.html),
[`geom_rug()`](https://ggplot2.tidyverse.org/reference/geom_rug.html),
[`geom_rect()`](https://ggplot2.tidyverse.org/reference/geom_tile.html),
[`geom_tile()`](https://ggplot2.tidyverse.org/reference/geom_tile.html)
and
[`geom_col()`](https://ggplot2.tidyverse.org/reference/geom_bar.html)
layers draw as
[`geom_segment_fast()`](https://ian-flores.github.io/ggfast/reference/geom_segment_fast.md),
[`geom_spoke_fast()`](https://ian-flores.github.io/ggfast/reference/geom_segment_fast.md),
[`geom_rug_fast()`](https://ian-flores.github.io/ggfast/reference/geom_segment_fast.md),
[`geom_rect_fast()`](https://ian-flores.github.io/ggfast/reference/geom_rect_fast.md),
[`geom_tile_fast()`](https://ian-flores.github.io/ggfast/reference/geom_rect_fast.md)
and
[`geom_col_fast()`](https://ian-flores.github.io/ggfast/reference/geom_rect_fast.md),
when their data is big, for the rest of the session. Your own code and
every package that builds plots with ggplot2 get the fast layers without
being edited. `ggfast_disable()` turns it off.

## Usage

``` r
ggfast_enable(
  lines = TRUE,
  points = TRUE,
  line_rows = 1e+05,
  point_rows = 1e+05,
  quiet = FALSE,
  steps = lines,
  areas = lines,
  paths = lines,
  bins = TRUE,
  bin_rows = 1e+05,
  density = TRUE,
  density_rows = 1e+05,
  summaries = TRUE,
  summary_rows = 1e+05,
  raster = getOption("ggfast.raster", raster_default()),
  marks = TRUE,
  mark_rows = 1e+05
)

ggfast_disable()

ggfast_enabled(
  layer = c("any", "lines", "points", "steps", "areas", "paths", "bins", "density",
    "summaries", "marks")
)
```

## Arguments

- lines, points:

  Switch
  [`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
  and
  [`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
  layers.

- line_rows:

  Use the fast path only for line, step, area, ribbon and path layers
  with more rows than this.

- point_rows:

  Use the fast path only for point layers with more rows than this.

- quiet:

  If `FALSE` (the default), say what was switched.

- steps, areas, paths:

  Switch
  [`geom_step()`](https://ggplot2.tidyverse.org/reference/geom_path.html),
  [`geom_area()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html)
  together with
  [`geom_ribbon()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html),
  and
  [`geom_path()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
  layers. They follow `lines` unless given, so
  `ggfast_enable(lines = FALSE)` leaves the whole line family alone.

- bins:

  Switch
  [`geom_histogram()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html),
  [`geom_freqpoly()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html),
  [`geom_bin_2d()`](https://ggplot2.tidyverse.org/reference/geom_bin_2d.html),
  [`geom_hex()`](https://ggplot2.tidyverse.org/reference/geom_hex.html),
  [`geom_bar()`](https://ggplot2.tidyverse.org/reference/geom_bar.html)
  and
  [`geom_count()`](https://ggplot2.tidyverse.org/reference/geom_count.html)
  layers, and
  [`stat_bin()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html)
  layers drawn as lines, steps, areas or points.

- bin_rows:

  Use the fast path only for binned and count layers with more rows than
  this.

- density:

  Switch
  [`geom_density()`](https://ggplot2.tidyverse.org/reference/geom_density.html),
  [`geom_density_2d()`](https://ggplot2.tidyverse.org/reference/geom_density_2d.html)
  and
  [`geom_density_2d_filled()`](https://ggplot2.tidyverse.org/reference/geom_density_2d.html)
  layers, and other layers with their stats.

- density_rows:

  Use the fast path only for density layers with more rows than this.

- summaries:

  Switch
  [`geom_boxplot()`](https://ggplot2.tidyverse.org/reference/geom_boxplot.html)
  and
  [`geom_violin()`](https://ggplot2.tidyverse.org/reference/geom_violin.html)
  layers, and
  [`stat_summary()`](https://ggplot2.tidyverse.org/reference/stat_summary.html)
  layers with a summary computed in Rust.

- summary_rows:

  Use the fast path only for boxplot, violin and summary layers with
  more rows than this.

- raster:

  How switched
  [`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html),
  [`geom_step()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
  and
  [`geom_path()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
  layers are drawn, as the argument of the same name of
  [`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md),
  [`geom_step_fast()`](https://ian-flores.github.io/ggfast/reference/geom_step_fast.md)
  and
  [`geom_path_fast()`](https://ian-flores.github.io/ggfast/reference/geom_path_fast.md):
  `NA` draws a noisy line or a dense path as an image, `TRUE` always
  when supported, `FALSE` never (the reduced rows are drawn). Defaults
  to the option `ggfast.raster` (`NA` when it is not set), read when
  `ggfast_enable()` is called.

- marks:

  Switch
  [`geom_segment()`](https://ggplot2.tidyverse.org/reference/geom_segment.html),
  [`geom_spoke()`](https://ggplot2.tidyverse.org/reference/geom_spoke.html),
  [`geom_rug()`](https://ggplot2.tidyverse.org/reference/geom_rug.html),
  [`geom_rect()`](https://ggplot2.tidyverse.org/reference/geom_tile.html),
  [`geom_tile()`](https://ggplot2.tidyverse.org/reference/geom_tile.html),
  [`geom_col()`](https://ggplot2.tidyverse.org/reference/geom_bar.html)
  and `geom_bar(stat = "identity")` layers.

- mark_rows:

  Use the fast path only for small-mark layers with more rows than this.

- layer:

  Which switch to report: `"any"`, `"lines"`, `"points"`, `"steps"`,
  `"areas"`, `"paths"`, `"bins"`, `"density"`, `"summaries"` or
  `"marks"`.

## Value

`ggfast_enable()` and `ggfast_disable()` return, invisibly, the names of
the layer functions switched on or off. `ggfast_enabled()` returns
`TRUE` or `FALSE`.

## Details

A layer is switched when it is added to a plot with `+` while the switch
is on, and only if it is plain:

- its geom is exactly `GeomLine`, `GeomStep`, `GeomPath`, `GeomRibbon`,
  `GeomArea` or `GeomPoint` (not
  [`geom_jitter()`](https://ggplot2.tidyverse.org/reference/geom_jitter.html),
  [`geom_density()`](https://ggplot2.tidyverse.org/reference/geom_density.html)
  or another package's geom);

- its stat is the geom's default and its position is identity, except
  that
  [`geom_area()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html)
  keeps its defaults
  [`stat_align()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html)
  and
  [`position_stack()`](https://ggplot2.tidyverse.org/reference/position_stack.html)
  (or uses
  [`position_identity()`](https://ggplot2.tidyverse.org/reference/position_identity.html));

- the positions are continuous and, except for points, the coord is
  linear
  ([`coord_cartesian()`](https://ggplot2.tidyverse.org/reference/coord_cartesian.html),
  [`coord_flip()`](https://ggplot2.tidyverse.org/reference/coord_flip.html),
  [`coord_fixed()`](https://ggplot2.tidyverse.org/reference/coord_fixed.html));
  points are switched on any coord (on a non-linear one, such as
  [`coord_transform()`](https://ggplot2.tidyverse.org/reference/coord_transform.html),
  [`coord_polar()`](https://ggplot2.tidyverse.org/reference/coord_radial.html)
  or
  [`coord_radial()`](https://ggplot2.tidyverse.org/reference/coord_radial.html),
  the fast layer works on the positions after the coord's transform);

- for points, the only mapped aesthetics are x, y, `group`, `colour`
  (discrete with at most 64 levels, or numeric), `size`, `alpha` and
  `fill` (discrete or numeric), `shape` (discrete) and `stroke`
  (numeric), and either nothing is set, or `size`, `alpha`, `shape` (0
  to 25 or `"."`) or `stroke` is set, optionally with a constant
  `colour` and `fill` (`geom_point(colour = "red")` alone is not
  switched);

- for binned layers, the geom and stat are those of
  [`geom_histogram()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html),
  [`geom_freqpoly()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html),
  [`geom_bin_2d()`](https://ggplot2.tidyverse.org/reference/geom_bin_2d.html)
  or
  [`geom_hex()`](https://ggplot2.tidyverse.org/reference/geom_hex.html),
  or of
  [`stat_bin()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html),
  [`stat_bin_2d()`](https://ggplot2.tidyverse.org/reference/geom_bin_2d.html)
  or
  [`stat_bin_hex()`](https://ggplot2.tidyverse.org/reference/geom_hex.html)
  with their default geoms, or of
  [`stat_bin()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html)
  with `geom = "line"`, `"step"`, `"area"` or `"point"`, and for count
  layers those of
  [`geom_bar()`](https://ggplot2.tidyverse.org/reference/geom_bar.html)
  /
  [`stat_count()`](https://ggplot2.tidyverse.org/reference/geom_bar.html)
  and
  [`geom_count()`](https://ggplot2.tidyverse.org/reference/geom_count.html)
  /
  [`stat_sum()`](https://ggplot2.tidyverse.org/reference/geom_count.html)
  (any position, coord and arguments). A layer with `stat = "bin"` or
  `stat = "sum"` is only ever switched as a binned or count layer, never
  as a line or point layer;
  [`geom_hex()`](https://ggplot2.tidyverse.org/reference/geom_hex.html)
  is switched only if the hexbin package is installed, so that a plot
  that fails without it still fails;

- for density layers, the stat is that of
  [`geom_density()`](https://ggplot2.tidyverse.org/reference/geom_density.html)
  (drawn as a density, area, line, path, step or points, e.g.
  [`stat_density()`](https://ggplot2.tidyverse.org/reference/geom_density.html)
  or `geom_line(stat = "density")`),
  [`geom_density_2d()`](https://ggplot2.tidyverse.org/reference/geom_density_2d.html)
  or
  [`geom_density_2d_filled()`](https://ggplot2.tidyverse.org/reference/geom_density_2d.html)
  (drawn with their default geoms, or as tiles, raster or points), with
  any position, coord and arguments. A layer with a density stat is
  never switched as a line, area or point layer; the 2D layers are
  switched only if MASS is installed;

- for summary layers, the geom and stat are those of
  [`geom_boxplot()`](https://ggplot2.tidyverse.org/reference/geom_boxplot.html)
  /
  [`stat_boxplot()`](https://ggplot2.tidyverse.org/reference/geom_boxplot.html)
  or
  [`geom_violin()`](https://ggplot2.tidyverse.org/reference/geom_violin.html)
  /
  [`stat_ydensity()`](https://ggplot2.tidyverse.org/reference/geom_violin.html),
  or the stat is
  [`stat_summary()`](https://ggplot2.tidyverse.org/reference/stat_summary.html)
  (any geom) with a summary
  [`stat_summary_fast()`](https://ian-flores.github.io/ggfast/reference/stat_summary_fast.md)
  computes in Rust (e.g. the default
  [`mean_se()`](https://ggplot2.tidyverse.org/reference/mean_se.html),
  or `fun = median`);
  [`stat_summary()`](https://ggplot2.tidyverse.org/reference/stat_summary.html)
  with your own function is left alone. These are never switched as line
  or point layers;

- for small marks, the geom is exactly `GeomSegment`, `GeomSpoke`,
  `GeomRug`, `GeomRect`, `GeomTile`, `GeomCol` or `GeomBar` and the stat
  is identity (any position, coord and arguments; stacked bars are also
  stacked by
  [`geom_col_fast()`](https://ian-flores.github.io/ggfast/reference/geom_rect_fast.md)'s
  vectorised stack).

Whether a switched layer then uses the fast path is decided each time
the plot is built: only if the switch is still on and the layer has more
than `line_rows` (lines, steps, areas, ribbons and paths), `point_rows`
(points), `bin_rows` (binned and count layers), `density_rows` (density
layers), `summary_rows` (boxplots, violins and summaries) or `mark_rows`
(small marks) rows. Otherwise it is drawn exactly as ggplot2 draws it,
without a message; compare `nrow(layer_data(p))` with the rows of your
data to see whether a layer was reduced. A stacked
[`geom_area()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html)
that cannot be reduced exactly (see
[`geom_area_fast()`](https://ian-flores.github.io/ggfast/reference/geom_area_fast.md))
is also drawn as ggplot2 draws it, without a message. Everything else is
left alone.

The switches change the picture by different amounts. The line-family
swaps keep every bucket's extremes (paths: every point within 0.35 px),
so the drawing looks nearly the same (see the "Not pixel-identical"
sections of each layer). Switched lines, steps and paths are drawn as an
image under the same conditions as
[`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md),
[`geom_step_fast()`](https://ian-flores.github.io/ggfast/reference/geom_step_fast.md)
and
[`geom_path_fast()`](https://ian-flores.github.io/ggfast/reference/geom_path_fast.md)
(a noisy line or a dense path; `raster = FALSE` draws their reduced rows
instead), which on ragg gives the same pixels as the stock layer for one
opaque colour. The point swap depends on the layer: with nothing set it
draws counts per pixel instead of points (one raster per panel with a
"count" legend); with a numeric colour, the mean colour value per pixel
through the plot's colour scale (same colourbar); with size, alpha,
shape or stroke set or size, alpha, shape, stroke or fill mapped, the
points themselves as ragg draws them, each in its own colour (within a
few levels of 255 per pixel, see
[`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)).
The binned and count swaps draw the same bars, tiles, hexagons and
points as ggplot2 (see the "Same output" sections of each layer); the
density swaps the same curves and contours up to rounding (within 1e-9
of each column's largest value, see
[`geom_density_fast()`](https://ian-flores.github.io/ggfast/reference/geom_density_fast.md));
the summary swaps the same boxes, violins and summaries (means and sums
to about 1e-12; violins as the density layers); the small-mark swaps
draw each segment, rug and rect as ragg draws it, into one image per
panel (the same pixels where marks do not overlap, see
[`geom_segment_fast()`](https://ian-flores.github.io/ggfast/reference/geom_segment_fast.md)
and
[`geom_rect_fast()`](https://ian-flores.github.io/ggfast/reference/geom_rect_fast.md));
a panel the image cannot draw is drawn by the stock geom. Turn any
family off with its argument, e.g. `points = FALSE`.

The default thresholds come from the benchmarks (1600 x 1000 ragg PNG):
at 1e5 rows
[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
takes 0.21 s against 0.10 s for
[`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md),
and
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
0.49 s against 0.30 s for
[`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md);
below that the time saved is small and the plain layers show the data
exactly.

## How it works and what is not covered

`ggfast_enable()` registers a method of ggplot2's
[`update_ggplot()`](https://ggplot2.tidyverse.org/reference/update_ggplot.html)
generic, the function `+` calls to add an object to a plot, for ggplot2
layers. The method wraps a plain layer and hands it on to ggplot2's own
method. No function of ggplot2 is replaced. `ggfast_disable()` removes
the method again, and so does unloading ggfast.

Not covered: layers that were added to a plot before `ggfast_enable()`
ran, and plots whose layer list is assembled without `+`.

A plot made while the switch was on can be drawn after
`ggfast_disable()`: it is then drawn as ggplot2 draws it. A plot made
while the switch was off is never switched.

The switch lasts until `ggfast_disable()` or the end of the session. To
have it on in every session, add `ggfast::ggfast_enable(quiet = TRUE)`
to your `.Rprofile`.

## Examples

``` r
library(ggplot2)
set.seed(1)
n <- 5e4
walk <- data.frame(x = seq_len(n), y = cumsum(rnorm(n)))

# Lower thresholds than the defaults, to keep the example small
ggfast_enable(line_rows = 1e4, point_rows = 1e4, bin_rows = 1e4)
#> ggfast is on for: geom_line(), geom_step(), geom_area(), geom_ribbon(), geom_path() above 10,000 rows, geom_point() above 10,000 rows, geom_histogram(), geom_freqpoly(), geom_bin_2d(), geom_hex(), geom_bar(), geom_count() above 10,000 rows, geom_density(), geom_density_2d(), geom_density_2d_filled() above 100,000 rows, geom_boxplot(), geom_violin(), stat_summary() above 100,000 rows, geom_segment(), geom_spoke(), geom_rug(), geom_rect(), geom_tile(), geom_col() above 100,000 rows. Turn it off with ggfast_disable().
ggfast_enabled()
#> [1] TRUE

# Drawn by geom_line_fast()
ggplot(walk, aes(x, y)) +
  geom_line()


# Drawn by geom_point_fast(): counts per pixel
ggplot(walk, aes(x, y)) +
  geom_point()


# Drawn by geom_area_fast()
ggplot(walk, aes(x, abs(y))) +
  geom_area()


# Binned by geom_histogram_fast(): the same bars
ggplot(walk, aes(y)) +
  geom_histogram(bins = 40)


# Alpha set: drawn by geom_point_fast(), the points themselves
ggplot(walk, aes(x, y)) +
  geom_point(alpha = 0.1)


# Not plain (text shapes are not drawn by the fast layer): drawn by
# geom_point()
ggplot(walk[1:2000, ], aes(x, y)) +
  geom_point(shape = "a")


ggfast_disable()
```
