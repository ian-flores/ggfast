# Rects, tiles and bars drawn as one image per panel

Drop-ins for
[`geom_rect()`](https://ggplot2.tidyverse.org/reference/geom_tile.html),
[`geom_tile()`](https://ggplot2.tidyverse.org/reference/geom_tile.html)
and
[`geom_col()`](https://ggplot2.tidyverse.org/reference/geom_bar.html)
that draw the same rects faster on large data: on ragg the same pixels
for opaque fills. ggplot2 builds the layer as usual; only the drawing
changes: each panel is one image in which every rect is filled the way
ragg fills a rect without a border, in data order. `geom_col_fast()`
also stacks the bars
([`position_stack()`](https://ggplot2.tidyverse.org/reference/position_stack.html),
[`position_fill()`](https://ggplot2.tidyverse.org/reference/position_stack.html))
with a vectorised version of ggplot2's stack, which otherwise makes one
R call per x position.

## Usage

``` r
geom_rect_fast(
  mapping = NULL,
  data = NULL,
  stat = "identity",
  position = "identity",
  ...,
  lineend = "butt",
  linejoin = "mitre",
  na.rm = FALSE,
  show.legend = NA,
  inherit.aes = TRUE
)

geom_tile_fast(
  mapping = NULL,
  data = NULL,
  stat = "identity",
  position = "identity",
  ...,
  lineend = "butt",
  linejoin = "mitre",
  na.rm = FALSE,
  show.legend = NA,
  inherit.aes = TRUE
)

geom_col_fast(
  mapping = NULL,
  data = NULL,
  stat = "identity",
  position = "stack",
  ...,
  just = 0.5,
  lineend = "butt",
  linejoin = "mitre",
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

- just:

  Adjustment for column placement. Set to `0.5` by default, meaning that
  columns will be centered about axis breaks. Set to `0` or `1` to place
  columns to the left/right of axis breaks. Note that this argument may
  have unintended behaviour when used with alternative positions, e.g.
  [`position_dodge()`](https://ggplot2.tidyverse.org/reference/position_dodge.html).

## Value

A ggplot2 layer.

## Same pixels as geom_rect()

ragg rounds the corners of a rect without a border to whole device
pixels (its `snap_rect` option, on by default), so such a rect covers
whole pixels, except where the panel edge cuts it. The image applies the
same rounding and the same clipping, so on ragg it has the stock layer's
pixels: every opaque fill exactly, and translucent fills exactly where
they do not overlap. Where translucent rects overlap, or cut by the
panel edge, ragg composites in 8 bits and the image in floating point:
measured 2026-12-08 at most 3 levels of 255 (300 random rects with
`alpha = 0.4`), and 1 level for translucent tiles on the panel edge.
Measured the same day at 500 x 350 px and three panel offsets: identical
PNGs for
[`geom_tile()`](https://ggplot2.tidyverse.org/reference/geom_tile.html)
and stacked
[`geom_col()`](https://ggplot2.tidyverse.org/reference/geom_bar.html)
with opaque fills. A rect narrower than half a pixel can vanish in both.
Other devices do not round, so there the image is close to, not the same
as, the stock layer's; on vector devices (pdf, svg) the layer is an
image.

The stack of `geom_col_fast()` gives the stock stack's numbers (checked
once per session against
[`position_stack()`](https://ggplot2.tidyverse.org/reference/position_stack.html)
and
[`position_fill()`](https://ggplot2.tidyverse.org/reference/position_stack.html)
on a probe; if they differ the stock position is used). It adds the
heights in the same order; on x86, R's own
[`cumsum()`](https://rdrr.io/r/base/cumsum.html) adds in extended
precision, so there the heights can differ in the last bits. Dodged bars
use the stock position.

## When the ggplot2 layer draws it instead

A panel is drawn by the stock geom, with one message, when a rect has a
visible border (`colour` set or mapped, with a line width above 0), the
fill is a pattern or gradient, or the coord is not linear or does not
clip to the panel.

## See also

[`ggfast_enable()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
to use them for plain
[`geom_rect()`](https://ggplot2.tidyverse.org/reference/geom_tile.html),
[`geom_tile()`](https://ggplot2.tidyverse.org/reference/geom_tile.html),
[`geom_col()`](https://ggplot2.tidyverse.org/reference/geom_bar.html)
and `geom_bar(stat = "identity")` layers.

## Examples

``` r
library(ggplot2)
set.seed(1)
grid <- expand.grid(x = 1:300, y = 1:200)
grid$z <- sin(grid$x / 20) + cos(grid$y / 15) + rnorm(nrow(grid), sd = 0.2)
ggplot(grid, aes(x, y, fill = z)) +
  geom_tile_fast()


sales <- data.frame(day = rep(1:2000, 3), store = rep(c("a", "b", "c"), each = 2000),
                    amount = rexp(6000))
ggplot(sales, aes(day, amount, fill = store)) +
  geom_col_fast()
```
