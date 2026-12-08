# Area layer that keeps each pixel column's extremes

A drop-in for
[`geom_area()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html),
with its defaults
[`stat_align()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html)
and
[`position_stack()`](https://ggplot2.tidyverse.org/reference/position_stack.html),
that draws areas and stacks from a few rows per pixel. A stack is
reduced only when that gives the same stack: when its groups share their
x values. Other stacks are drawn in full, with a message. The picture
differs from
[`geom_area()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html)
only in anti-aliased edge pixels (see "Not pixel-identical to
geom_area()").

## Usage

``` r
geom_area_fast(
  mapping = NULL,
  data = NULL,
  position = "stack",
  ...,
  orientation = NA,
  outline.type = "upper",
  lineend = "butt",
  linejoin = "round",
  linemitre = 10,
  n_bins = NULL,
  multiplier = 4,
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

  Position adjustment: `"stack"` (default) or `"identity"`; others draw
  unreduced.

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

- outline.type:

  Type of the outline of the area; `"both"` draws both the upper and
  lower lines, `"upper"`/`"lower"` draws the respective lines only.
  `"full"` draws a closed polygon around the area.

- lineend:

  Line end style (round, butt, square).

- linejoin:

  Line join style (round, mitre, bevel).

- linemitre:

  Line mitre limit (number greater than 1).

- n_bins:

  Number of buckets along the area's axis (overrides `multiplier`).

- multiplier:

  Buckets per device pixel when `n_bins` is `NULL`.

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

A single area per panel (one group) is reduced like
[`geom_ribbon_fast()`](https://ian-flores.github.io/ggfast/reference/geom_ribbon_fast.md)
with `ymin = 0`: per x bucket the first, last, lowest and highest row,
which keeps every bucket's fill span and the outline exact.

Stacked areas (several groups in a panel) are reduced only where that
gives the same stack. Stacking adds the groups' values at each x, so the
boundaries between the bands are running sums over the groups, from the
bottom group up. When every group in the panel has the same x values,
each once, all y values are finite and they are either all non-negative
or all negative, the layer keeps the same x positions for every group:
per bucket the first and last x and the x positions where any of those
running sums (in the stacking order of
[`position_stack()`](https://ggplot2.tidyverse.org/reference/position_stack.html),
including `reverse = TRUE`) is lowest or highest. Every band boundary
then has the guarantee of
[`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md),
[`stat_align()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html)
has nothing to interpolate, and the rows are stacked by a vectorised
equivalent of
[`position_stack()`](https://ggplot2.tidyverse.org/reference/position_stack.html)
(ggplot2's own stacks one x position at a time, which takes seconds for
tens of thousands of positions; the equivalent is checked against it
once per session and not used if they disagree).

Otherwise the layer is drawn unreduced, exactly as
[`geom_area()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html)
draws it, with a message that says why: groups with different x values
(which
[`stat_align()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html)
would interpolate before stacking), a repeated x in a group, missing
values or both signs in a stacked panel,
[`position_fill()`](https://ggplot2.tidyverse.org/reference/position_stack.html)
or another position. Reducing groups separately and stacking afterwards
would draw a different picture, so it is never done.

`position = "identity"` reduces every group on its own (no stacking).
Groups, facets (including free scales), NA breaks (single areas),
transformed scales, coord and scale limits,
[`coord_flip()`](https://ggplot2.tidyverse.org/reference/coord_flip.html),
`orientation = "y"`, non-linear coords (the full data is drawn, with a
message), `n_bins`, `multiplier` and small data (at most `4 * n_bins`
rows, drawn as it is) work as in
[`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md).

## Not pixel-identical to geom_area()

Measured on 1600 x 1000 ragg PNGs with the default `multiplier = 4`. One
area from a 1e6-row random walk: 0.93 of pixel columns had their top and
bottom dark rows within 1 px of
[`geom_area()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html),
and no pixel differed by more than 64 of 255 grey levels. Four stacked
groups of 50,000 rows each (opaque fills, no outline): per pixel column
and band, 0.94 had the band's top and bottom rows within 1 px, again
with no pixel off by more than 64 levels. The differences are
anti-aliased edge pixels, as for
[`geom_ribbon_fast()`](https://ian-flores.github.io/ggfast/reference/geom_ribbon_fast.md).

## Examples

``` r
library(ggplot2)
set.seed(1)
n <- 5e4
load <- data.frame(
  t = rep(seq_len(n), 3),
  source = rep(c("solar", "wind", "hydro"), each = n),
  mw = abs(c(cumsum(rnorm(n)), cumsum(rnorm(n)), cumsum(rnorm(n))))
)

# One area
ggplot(load[load$source == "wind", ], aes(t, mw)) +
  geom_area_fast()


# Stacked: every source has the same t values, so the stack is reduced
ggplot(load, aes(t, mw, fill = source)) +
  geom_area_fast()
```
