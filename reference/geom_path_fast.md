# Path layer reduced to a quarter pixel, or drawn as an image

A drop-in for
[`geom_path()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
that draws the same path faster on large data: a dense path, such as a
random walk, as one image per panel, stroked the way ragg strokes a
polyline, which on ragg has the same pixels as
[`geom_path()`](https://ggplot2.tidyverse.org/reference/geom_path.html);
any other path from a row each time it has moved a quarter of a pixel,
which stays within 0.35 px of the full path. Rows are drawn in data
order and x need not be monotone, so the reduction works in the plane,
not on x buckets.

## Usage

``` r
geom_path_fast(
  mapping = NULL,
  data = NULL,
  position = "identity",
  ...,
  lineend = "butt",
  linejoin = "round",
  linemitre = 10,
  arrow = NULL,
  arrow.fill = NULL,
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

- n_bins:

  Number of tolerance units across the x and y windows (one number for
  both, or two); overrides `multiplier`.

- multiplier:

  Tolerance units per device pixel when `n_bins` is `NULL`.

- raster:

  `NA` (default) draws a dense path as an image (see Details), `TRUE`
  always when supported, `FALSE` never (the reduced rows are drawn). The
  default comes from the option `ggfast.raster` (`NA` when it is not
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

The tolerance is a unit of `1 / multiplier` device pixels (a quarter of
a pixel by default), measured in the scales' transformed space. Within
each group the path is walked in data order. The layer keeps the first
row, then every row that is more than one unit away (in x or in y) from
the last row it kept, and the last row before every break and at the
end. This is radial-distance simplification with a square neighbourhood.

Guarantee: every point of the reduced path is within `sqrt(2)` units of
the full path and vice versa, i.e. at most `sqrt(2) / multiplier` device
pixels (0.35 px by default). Each dropped stretch stays within one unit
of the kept row it started from, and the reduced segment that replaces
it starts at that row and ends where the full path leaves the square.
The unit is based on the device size, so the panel's own margins, facets
and axis expansion only make it smaller.

How much the data shrinks depends on the path: about `multiplier` rows
per pixel of path length are kept, so a densely sampled track (many rows
per pixel of length) shrinks a lot, while a path whose consecutive rows
are a pixel or more apart (e.g. a long random walk) keeps nearly every
row.

Such dense paths are drawn as one image per panel instead ("raster
mode"): when the reduction would keep more than one row per 16 device
pixels and more than one row in 16 (or always with `raster = TRUE`),
every row is kept in the layer and the path is drawn when the panel is
drawn, at the device's resolution, the way ragg draws a polyline: the
same stroke outline (AGG's round joins and caps) and the same coverage
arithmetic, clipped to the panel as ragg clips it. ggplot2 gets a few
rows (one per group and two per panel) for the scales and the legend.
With ragg the image is the same as
[`geom_path()`](https://ggplot2.tidyverse.org/reference/geom_path.html)'s,
pixel for pixel, for paths of one opaque colour (except the alpha 128
case below); where pieces of a path (split by `NA`) or groups overlap
with `alpha` below 1 or in different colours, the colours are composited
in floating point rather than in 8 bits per piece, within 3 levels of
255; a pixel covered exactly half by black ink is stored with red 1, as
R cannot store black at alpha 128 in an image. Other devices draw lines
with their own anti-aliasing, so there the image is close to, not the
same as,
[`geom_path()`](https://ggplot2.tidyverse.org/reference/geom_path.html);
on vector devices (pdf, svg) the layer is an image. Raster mode needs a
solid linetype, round joins (the default), no arrow, the identity
position and `colour`, `alpha` and `linewidth` constant within each
group (as
[`geom_path()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
then draws each group as one polyline); otherwise, and when the coord
does not clip to the panel, the reduced rows are drawn, with a message.
[`geom_path()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
layers switched by
[`ggfast_enable()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
use raster mode under the same conditions. The stroking code is a port
to Rust of parts of Anti-Grain Geometry 2.4 (see the LICENSE.note file);
[`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
and
[`geom_step_fast()`](https://ian-flores.github.io/ggfast/reference/geom_step_fast.md)
use it too.

Groups follow ggplot2 (the `group` aesthetic if mapped, otherwise every
discrete mapped aesthetic, within each facet panel); rows of a group
need not be contiguous. A run of rows with a missing x or y breaks the
path as in
[`geom_path()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
and keeps its first and last row; rows with an infinite coordinate are
all kept. Facets with free scales use each panel's own range.
Transformed scales, coord and scale limits,
[`coord_flip()`](https://ggplot2.tidyverse.org/reference/coord_flip.html),
non-linear coords (the full data is drawn, with a message) and small
data (at most `4 * n_bins` rows, drawn as it is) work as in
[`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md).
Arrows are drawn at the same ends.

## Not pixel-identical to geom_path()

This section is about the reduced rows; raster mode is described above
(measured on a 1e6-row random walk at 1600 x 1000 px: 0.005 percent of
the pixels differed, by one level, all from the alpha 128 case).
Measured on a 1e6-row spiral drawn to a 1600 x 1000 ragg PNG with the
default `multiplier = 4`. The layer kept 3.9 percent of the rows. With a
smooth spiral the two images were nearly identical (mean grayscale
difference over ink pixels 0.1 of 255, no pixel off by more than 64
levels). With small random jitter on every row (about 0.04 px) the full
path zigzags hundreds of times per pixel and its strokes pile up into a
solid band, while the reduced path is a single anti-aliased line, so it
is lighter (mean difference over ink pixels 104); in both cases every
ink pixel of either image was within 1 px of ink in the other.

## Examples

``` r
library(ggplot2)
set.seed(1)
n <- 1e5
s <- seq(0, 6 * pi, length.out = n)
track <- data.frame(
  lon = sin(s) * (1 + s / 20),
  lat = cos(1.5 * s) * (1 + s / 30)
)
ggplot(track, aes(lon, lat)) +
  geom_path_fast()


# How many rows were drawn
p <- ggplot(track, aes(lon, lat)) + geom_path_fast()
invisible(ggplot_build(p))
p@layers[[1]]$last_reduction$n_out
#> [1] 3

# A random walk: nearly every row is a quarter pixel or more from the
# last, so the path is drawn as an image
walk <- data.frame(x = cumsum(rnorm(n)), y = cumsum(rnorm(n)))
p <- ggplot(walk, aes(x, y)) + geom_path_fast()
p

p@layers[[1]]$last_reduction$mode
#> [1] "raster"
```
