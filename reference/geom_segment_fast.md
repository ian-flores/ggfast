# Segments, spokes and rugs drawn as one image per panel

Drop-ins for
[`geom_segment()`](https://ggplot2.tidyverse.org/reference/geom_segment.html),
[`geom_spoke()`](https://ggplot2.tidyverse.org/reference/geom_spoke.html)
and
[`geom_rug()`](https://ggplot2.tidyverse.org/reference/geom_rug.html)
that draw the same strokes faster on large data: on ragg the same
pixels, except where strokes overlap, which differ by a few levels of
255. ggplot2 builds the layer as usual (stat, position, scales, legend);
only the drawing changes. Instead of one grid segment per row, each
panel is one image in which every segment is stroked the way ragg
strokes a line (the same outline, line ends and coverage arithmetic,
clipped to the panel as ragg clips it) and composited in data order. The
cost of a row is then a few hundred nanoseconds in Rust instead of a
call into the graphics device.

## Usage

``` r
geom_segment_fast(
  mapping = NULL,
  data = NULL,
  stat = "identity",
  position = "identity",
  ...,
  arrow = NULL,
  arrow.fill = NULL,
  lineend = "butt",
  linejoin = "round",
  na.rm = FALSE,
  show.legend = NA,
  inherit.aes = TRUE
)

geom_spoke_fast(
  mapping = NULL,
  data = NULL,
  stat = "identity",
  position = "identity",
  ...,
  arrow = NULL,
  arrow.fill = NULL,
  lineend = "butt",
  linejoin = "round",
  na.rm = FALSE,
  show.legend = NA,
  inherit.aes = TRUE
)

geom_rug_fast(
  mapping = NULL,
  data = NULL,
  stat = "identity",
  position = "identity",
  ...,
  lineend = "butt",
  sides = "bl",
  outside = FALSE,
  length = grid::unit(0.03, "npc"),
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

- stat:

  The statistical transformation to use on the data for this layer. When
  using a `geom_*()` function to construct a layer, the `stat` argument
  can be used to override the default coupling between geoms and stats.
  The `stat` argument accepts the following:

  - A `Stat` ggproto subclass, for example `StatCount`.

  - A string naming the stat. To give the stat as a string, strip the
    function name of the `stat_` prefix. For example, to use
    [`stat_count()`](https://ggplot2.tidyverse.org/reference/geom_bar.html),
    give the stat as `"count"`.

  - For more information and other ways to specify the stat, see the
    [layer
    stat](https://ggplot2.tidyverse.org/reference/layer_stats.html)
    documentation.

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

- arrow:

  specification for arrow heads, as created by
  [`grid::arrow()`](https://rdrr.io/r/grid/arrow.html).

- arrow.fill:

  fill colour to use for the arrow head (if closed). `NULL` means use
  `colour` aesthetic.

- lineend:

  Line end style (round, butt, square).

- linejoin:

  Line join style (round, mitre, bevel).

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

- sides:

  A string that controls which sides of the plot the rugs appear on. It
  can be set to a string containing any of `"trbl"`, for top, right,
  bottom, and left.

- outside:

  logical that controls whether to move the rug tassels outside of the
  plot area. Default is off (FALSE). You will also need to use
  `coord_cartesian(clip = "off")`. When set to TRUE, also consider
  changing the sides argument to "tr". See examples.

- length:

  A [`grid::unit()`](https://rdrr.io/r/grid/unit.html) object that sets
  the length of the rug lines. Use scale expansion to avoid overplotting
  of data.

## Value

A ggplot2 layer.

## Same pixels as geom_segment(), except where strokes overlap

On ragg every segment covers the same pixels with the same coverage as
with the stock layer. Where segments do not overlap the pixels are the
same; where several overlap, ragg composites each segment in 8 bits and
the image composites in floating point, so overlapping anti-aliased
edges and translucent segments differ by a few levels of 255. Measured
2026-12-08 on 3,000 random segments and rugs at 500 x 350 px: at most 2
levels for segments of one opaque colour, at most 4 with `alpha = 0.5`
and three colours, at most 3 for a rug of one colour and 5 with
`alpha = 0.3`. At 1e6 and 1e7 rows (1600 x 1000 px): segments of one
colour at most 2 levels, three colours with `alpha = 0.5` at most 8
levels. Where many partly covered or translucent strokes pile up, ragg's
8-bit compositing stops short of the full colour (a pixel stays up to
about 1 / (2 \* a) levels from it, a being the stroke's coverage times
its alpha) and the image does not: a rug of 1e6 or 1e7 rows differed by
up to 21 levels in 0.09 percent of the pixels. Other devices anti-alias
in their own way, so there the image is close to, not the same as, the
stock layer's; on vector devices (pdf, svg) the layer is an image.

A rug of one colour and line width (the usual case) is drawn by grouping
the rows whose strokes have the same integer outline in AGG's subpixel
grid: each outline is rasterised once and composited as many times as
rows have it, which gives the image of drawing every row up to
floating-point rounding (within one level).

## When the ggplot2 layer draws it instead

A panel is drawn by the stock geom, with one message, when the coord is
not linear or does not clip to the panel (`clip = "off"`), with arrows,
a linetype other than solid, or a rug with `outside = TRUE`.

## See also

[`ggfast_enable()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
to use them for plain
[`geom_segment()`](https://ggplot2.tidyverse.org/reference/geom_segment.html),
[`geom_spoke()`](https://ggplot2.tidyverse.org/reference/geom_spoke.html)
and
[`geom_rug()`](https://ggplot2.tidyverse.org/reference/geom_rug.html)
layers.

## Examples

``` r
library(ggplot2)
set.seed(1)
n <- 2e4
d <- data.frame(x = rnorm(n), y = rnorm(n))
d$xend <- d$x + rnorm(n, sd = 0.1)
d$yend <- d$y + rnorm(n, sd = 0.1)

ggplot(d, aes(x, y, xend = xend, yend = yend)) +
  geom_segment_fast(alpha = 0.3)


ggplot(d, aes(x, y)) +
  geom_point_fast() +
  geom_rug_fast(alpha = 0.1)
```
