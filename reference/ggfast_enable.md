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
[`geom_bin_2d()`](https://ggplot2.tidyverse.org/reference/geom_bin_2d.html)
and
[`geom_hex()`](https://ggplot2.tidyverse.org/reference/geom_hex.html)
layers bin through
[`geom_histogram_fast()`](https://ian-flores.github.io/ggfast/reference/geom_histogram_fast.md),
[`geom_freqpoly_fast()`](https://ian-flores.github.io/ggfast/reference/geom_freqpoly_fast.md),
[`geom_bin_2d_fast()`](https://ian-flores.github.io/ggfast/reference/geom_bin_2d_fast.md)
and
[`geom_hex_fast()`](https://ian-flores.github.io/ggfast/reference/geom_hex_fast.md),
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
  bin_rows = 1e+05
)

ggfast_disable()

ggfast_enabled(
  layer = c("any", "lines", "points", "steps", "areas", "paths", "bins")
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
  [`geom_bin_2d()`](https://ggplot2.tidyverse.org/reference/geom_bin_2d.html)
  and
  [`geom_hex()`](https://ggplot2.tidyverse.org/reference/geom_hex.html)
  layers, and
  [`stat_bin()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html)
  layers drawn as lines, steps, areas or points.

- bin_rows:

  Use the fast path only for binned layers with more rows than this.

- layer:

  Which switch to report: `"any"`, `"lines"`, `"points"`, `"steps"`,
  `"areas"`, `"paths"` or `"bins"`.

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

- the positions are continuous and the coord is linear
  ([`coord_cartesian()`](https://ggplot2.tidyverse.org/reference/coord_cartesian.html),
  [`coord_flip()`](https://ggplot2.tidyverse.org/reference/coord_flip.html),
  [`coord_fixed()`](https://ggplot2.tidyverse.org/reference/coord_fixed.html));

- for points, the only mapped aesthetics are x, y, `group`, `colour`
  (discrete with at most 64 levels, or numeric), `size` and `alpha`
  (discrete or numeric), and either nothing is set, or `size`, `alpha`,
  `shape` (16, 19, 20 or `"."`) or `stroke` is set, optionally with a
  constant `colour` (`geom_point(colour = "red")` alone is not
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
  with `geom = "line"`, `"step"`, `"area"` or `"point"` (any position,
  coord and arguments). A layer with `stat = "bin"` is only ever
  switched as a binned layer, never as a line or point layer;
  [`geom_hex()`](https://ggplot2.tidyverse.org/reference/geom_hex.html)
  is switched only if the hexbin package is installed, so that a plot
  that fails without it still fails.

Whether a switched layer then uses the fast path is decided each time
the plot is built: only if the switch is still on and the layer has more
than `line_rows` (lines, steps, areas, ribbons and paths), `point_rows`
(points) or `bin_rows` (binned layers) rows. Otherwise it is drawn
exactly as ggplot2 draws it, without a message; compare
`nrow(layer_data(p))` with the rows of your data to see whether a layer
was reduced. A stacked
[`geom_area()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html)
that cannot be reduced exactly (see
[`geom_area_fast()`](https://ian-flores.github.io/ggfast/reference/geom_area_fast.md))
is also drawn as ggplot2 draws it, without a message. Everything else is
left alone.

The switches change the picture by different amounts. The line-family
swaps keep every bucket's extremes (paths: every point within 0.35 px; a
switched path is never drawn as an image, see
[`geom_path_fast()`](https://ian-flores.github.io/ggfast/reference/geom_path_fast.md)),
so the drawing looks nearly the same (see the "Not pixel-identical"
sections of each layer). The point swap depends on the layer: with
nothing set it draws counts per pixel instead of points (one raster per
panel with a "count" legend); with a numeric colour, the mean colour
value per pixel through the plot's colour scale (same colourbar); with
size, alpha, shape or stroke set or size or alpha mapped, the points
themselves as ragg draws them, each in its own colour (within a few
levels of 255 per pixel, see
[`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)).
The binned swaps draw the same bars, tiles and hexagons as ggplot2 (see
the "Same output" sections of each layer). Turn any family off with its
argument, e.g. `points = FALSE`.

The default thresholds come from the benchmarks (1600 x 1000 ragg PNG):
at 1e5 rows
[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
takes 0.22 s against 0.11 s for
[`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md),
and
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
0.51 s against 0.25 s for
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
#> ggfast is on for: geom_line(), geom_step(), geom_area(), geom_ribbon(), geom_path() above 10,000 rows, geom_point() above 10,000 rows, geom_histogram(), geom_freqpoly(), geom_bin_2d(), geom_hex() above 10,000 rows. Turn it off with ggfast_disable().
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


# Not plain (shape 21 is not drawn by the fast layer): drawn by geom_point()
ggplot(walk[1:2000, ], aes(x, y)) +
  geom_point(shape = 21)


ggfast_disable()
```
