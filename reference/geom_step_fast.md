# Step layer drawn as an exact image, or from each pixel column's extremes

A drop-in for
[`geom_step()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
that draws the same step function faster on large data: a noisy step,
one that goes up and down many times within a pixel column, as an image
of the full step, which on ragg has the same pixels as
[`geom_step()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
(see "Raster mode"); a smooth step from a few rows per pixel, which
differs only in anti-aliased pixels (see "Not pixel-identical to
geom_step()"). Those are the rows
[`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
keeps (per group and x bucket, the first and last row and the rows with
the lowest and highest y), drawn with
[`geom_step()`](https://ggplot2.tidyverse.org/reference/geom_path.html);
every bucket spans exactly the same values as the full step.

## Usage

``` r
geom_step_fast(
  mapping = NULL,
  data = NULL,
  position = "identity",
  ...,
  orientation = NA,
  lineend = "butt",
  linejoin = "round",
  linemitre = 10,
  arrow = NULL,
  arrow.fill = NULL,
  direction = "hv",
  n_bins = NULL,
  multiplier = 4,
  raster = getOption("ggfast.raster", raster_default()),
  na.rm = FALSE,
  show.legend = NA,
  inherit.aes = TRUE
)
```

## Arguments

- mapping:

  Set of aesthetic mappings created by
  [`aes()`](https://ggplot2.tidyverse.org/reference/aes.html). If
  specified and `inherit.aes = TRUE` (the default), it is combined with
  the default mapping at the top level of the plot. You must supply
  `mapping` if there is no plot mapping.

- data:

  The data to be displayed in this layer. There are three options:

  If `NULL`, the default, the data is inherited from the plot data as
  specified in the call to
  [`ggplot()`](https://ggplot2.tidyverse.org/reference/ggplot.html).

  A `data.frame`, or other object, will override the plot data. All
  objects will be fortified to produce a data frame. See
  [`fortify()`](https://ggplot2.tidyverse.org/reference/fortify.html)
  for which variables will be created.

  A `function` will be called with a single argument, the plot data. The
  return value must be a `data.frame`, and will be used as the layer
  data. A `function` can be created from a `formula` (e.g.
  `~ head(.x, 10)`).

- position:

  A position adjustment to use on the data for this layer. This can be
  used in various ways, including to prevent overplotting and improving
  the display. The `position` argument accepts the following:

  - The result of calling a position function, such as
    [`position_jitter()`](https://ggplot2.tidyverse.org/reference/position_jitter.html).
    This method allows for passing extra arguments to the position.

  - A string naming the position adjustment. To give the position as a
    string, strip the function name of the `position_` prefix. For
    example, to use
    [`position_jitter()`](https://ggplot2.tidyverse.org/reference/position_jitter.html),
    give the position as `"jitter"`.

  - For more information and other ways to specify the position, see the
    [layer
    position](https://ggplot2.tidyverse.org/reference/layer_positions.html)
    documentation.

- ...:

  Other arguments passed on to
  [`layer()`](https://ggplot2.tidyverse.org/reference/layer.html)'s
  `params` argument. These arguments broadly fall into one of 4
  categories below. Notably, further arguments to the `position`
  argument, or aesthetics that are required can *not* be passed through
  `...`. Unknown arguments that are not part of the 4 categories below
  are ignored.

  - Static aesthetics that are not mapped to a scale, but are at a fixed
    value and apply to the layer as a whole. For example,
    `colour = "red"` or `linewidth = 3`. The geom's documentation has an
    **Aesthetics** section that lists the available options. The
    'required' aesthetics cannot be passed on to the `params`. Please
    note that while passing unmapped aesthetics as vectors is
    technically possible, the order and required length is not
    guaranteed to be parallel to the input data.

  - When constructing a layer using a `stat_*()` function, the `...`
    argument can be used to pass on parameters to the `geom` part of the
    layer. An example of this is
    `stat_density(geom = "area", outline.type = "both")`. The geom's
    documentation lists which parameters it can accept.

  - Inversely, when constructing a layer using a `geom_*()` function,
    the `...` argument can be used to pass on parameters to the `stat`
    part of the layer. An example of this is
    `geom_area(stat = "density", adjust = 0.5)`. The stat's
    documentation lists which parameters it can accept.

  - The `key_glyph` argument of
    [`layer()`](https://ggplot2.tidyverse.org/reference/layer.html) may
    also be passed on through `...`. This can be one of the functions
    described as [key
    glyphs](https://ggplot2.tidyverse.org/reference/draw_key.html), to
    change the display of the layer in the legend.

- orientation:

  The orientation of the layer. The default (`NA`) automatically
  determines the orientation from the aesthetic mapping. In the rare
  event that this fails it can be given explicitly by setting
  `orientation` to either `"x"` or `"y"`. See the *Orientation* section
  for more detail.

- lineend:

  Line end style (round, butt, square).

- linejoin:

  Line join style (round, mitre, bevel).

- linemitre:

  Line mitre limit (number greater than 1).

- arrow:

  Arrow specification, as created by
  [`grid::arrow()`](https://rdrr.io/r/grid/arrow.html).

- arrow.fill:

  fill colour to use for the arrow head (if closed). `NULL` means use
  `colour` aesthetic.

- direction:

  direction of stairs: 'vh' for vertical then horizontal, 'hv' for
  horizontal then vertical, or 'mid' for step half-way between adjacent
  x-values.

- n_bins:

  Number of buckets along the step's axis (overrides `multiplier`).

- multiplier:

  Buckets per device pixel when `n_bins` is `NULL`.

- raster:

  `NA` (default) draws a noisy step as an image (see "Raster mode"),
  `TRUE` always when supported, `FALSE` never (the M4 rows are drawn).
  The default comes from the option `ggfast.raster` (`NA` when it is not
  set), as for
  [`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md).

- na.rm:

  If `FALSE`, the default, missing values are removed with a warning. If
  `TRUE`, missing values are silently removed.

- show.legend:

  logical. Should this layer be included in the legends? `NA`, the
  default, includes if any aesthetics are mapped. `FALSE` never
  includes, and `TRUE` always includes. It can also be a named logical
  vector to finely select the aesthetics to display. To include legend
  keys for all levels, even when no data exists, use `TRUE`. If `NA`,
  all levels are shown in legend, but unobserved levels are omitted.

- inherit.aes:

  If `FALSE`, overrides the default aesthetics, rather than combining
  with them. This is most useful for helper functions that define both
  data and aesthetics and shouldn't inherit behaviour from the default
  plot specification, e.g.
  [`annotation_borders()`](https://ggplot2.tidyverse.org/reference/annotation_borders.html).

## Details

Why the M4 rows are the right rows for a step: in a pixel column, a step
covers one unbroken vertical span, from the lowest to the highest of the
values it takes there, including the value it holds when it enters the
column and the one it carries out of it. With the default
`direction = "hv"` the value entering a bucket is the last row of the
bucket before, and the value leaving it is the bucket's last row; with
`"vh"` these are the bucket's first row and the first row of the next
bucket; with `"mid"` the jumps sit halfway between neighbouring rows,
and the rows on either side of each bucket edge are kept, so those
midpoints do not move. All of those rows are kept, and so is every
bucket's lowest and highest row. So per bucket the reduced step spans
exactly the same values and joins its neighbours at the same x and
height. Only inside a bucket (a quarter of a pixel wide by default) does
it hold its values over different stretches.

Groups, facets (including free scales), NA breaks, transformed scales,
coord and scale limits,
[`coord_flip()`](https://ggplot2.tidyverse.org/reference/coord_flip.html),
`orientation = "y"`, non-linear coords (the full data is drawn, with a
message), `n_bins`, `multiplier` and small data (at most `4 * n_bins`
rows, drawn as it is) work as in
[`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md).

## Raster mode

As for
[`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md),
with the same rule for when it is used, the same requirements and the
same fallbacks: the full step is drawn as one image per panel. The stair
vertices are made while the image is drawn, as `stairstep()` makes them
(rows sorted by x within each group, `"hv"`, `"vh"` or `"mid"`; with
`orientation = "y"` sorted by y), so no rows are added in R. Rows with a
missing x or y before the first or after the last complete row of a
group, in data order, are dropped first, as
[`geom_step()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
drops them. Measured on a random walk of 1e6 and 1e7 rows drawn to 1600
x 1000 ragg PNGs at 72 and 144 dpi: at most 0.002 percent of the pixels
differed from
[`geom_step()`](https://ggplot2.tidyverse.org/reference/geom_path.html),
by one level, all from pixels covered exactly half (see
[`geom_path_fast()`](https://ian-flores.github.io/ggfast/reference/geom_path_fast.md));
the M4 rows alone differed in 0.5 to 1.7 percent of the pixels, by up to
255 levels (file `line_dense_*.csv` in the benchmark results).

## Not pixel-identical to geom_step()

This section is about the M4 rows (`raster = FALSE`, or a smooth step).
The same as for
[`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md),
and for the same reason: anti-aliased strokes. Measured on a 1e6-row
random walk drawn to a 1600 x 1000 ragg PNG with the default
`multiplier = 4`: the share of pixel columns whose top and bottom ink
rows match
[`geom_step()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
within 1 px was 0.63 (`"hv"`), 0.62 (`"vh"`) and 0.62 (`"mid"`), against
0.61 for
[`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
on the same data; the mean grayscale difference over ink pixels was 22
(0-255). In dense, noisy stretches the full step draws hundreds of
overlapping strokes per pixel column and the reduced one a few, so the
reduced step is slightly lighter there; with the default `raster = NA`
such a step is drawn as an image instead.

## Examples

``` r
library(ggplot2)
set.seed(1)
n <- 1e5
counts <- data.frame(t = seq_len(n), level = cumsum(sample(c(-1, 1), n, TRUE)))
ggplot(counts, aes(t, level)) +
  geom_step_fast()


# Vertical first, then horizontal
ggplot(counts, aes(t, level)) +
  geom_step_fast(direction = "vh")
```
