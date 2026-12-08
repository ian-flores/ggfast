# Ribbon layer that keeps each pixel column's extremes

A drop-in for
[`geom_ribbon()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html)
that draws a band from a few rows per pixel: per group and x bucket it
keeps the first and last row and the rows holding the lowest and highest
`ymin` and the lowest and highest `ymax` (up to six rows per bucket),
and draws them with
[`geom_ribbon()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html).
Every bucket has the same fill span as the full data; the picture
differs only in anti-aliased edge pixels (see "Not pixel-identical to
geom_ribbon()").

## Usage

``` r
geom_ribbon_fast(
  mapping = NULL,
  data = NULL,
  position = "identity",
  ...,
  orientation = NA,
  lineend = "butt",
  linejoin = "round",
  linemitre = 10,
  outline.type = "both",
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

- outline.type:

  Type of the outline of the area; `"both"` draws both the upper and
  lower lines, `"upper"`/`"lower"` draws the respective lines only.
  `"full"` draws a closed polygon around the area.

- n_bins:

  Number of buckets along the ribbon's axis (overrides `multiplier`).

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

Why these rows: the filled region of a ribbon in a pixel column is one
unbroken span, from the lowest `ymin` to the highest `ymax` it reaches
in that column, and the first and last rows join each bucket to the next
with the same segment as the full data. Keeping the extremes of both
bounds gives every bucket exactly the same fill span and both outlines
(see `outline.type`) the same guarantee as
[`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
gives a line. A bound that is set to a constant (e.g. `ymin = 0`) needs
no extremes.

Groups follow ggplot2: the `group` aesthetic if mapped, otherwise every
discrete mapped aesthetic, within each facet panel. Rows with a missing
`ymin` or `ymax` break the ribbon as in
[`geom_ribbon()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html):
each run of them keeps its first and last row, so ggplot2's "Removed n
rows" warning counts only those. Infinite bounds are kept like any other
value (drawn at the panel edge). `orientation = "y"` (or mapping `xmin`
/ `xmax` instead of `ymin` / `ymax`) buckets along y. Facets with free
scales, transformed scales, coord and scale limits,
[`coord_flip()`](https://ggplot2.tidyverse.org/reference/coord_flip.html),
non-linear coords (the full data is drawn, with a message), `n_bins`,
`multiplier` and small data (at most `4 * n_bins` rows, drawn as it is)
work as in
[`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md).

## Not pixel-identical to geom_ribbon()

Measured on a 1e6-row band around a random walk drawn to a 1600 x 1000
ragg PNG with the default `multiplier = 4`: no pixel of the fill
differed from
[`geom_ribbon()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html)
by more than 64 of 255 grey levels (with
[`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md),
0.5 percent of pixels do), and the mean difference over dark pixels was
1.2. The differences are in anti-aliased edge pixels, whose shade
depends on the shape of a bound inside the pixel column, which the
reduction keeps only at its extremes; on a thin spike that can move the
row where the edge turns dark by up to 5 px (0.74 of pixel columns had
their top and bottom dark rows within 1 px). Drawn as outlines only, the
bounds behave like
[`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
(0.57 of columns within 1 px).

## Examples

``` r
library(ggplot2)
set.seed(1)
n <- 1e5
band <- data.frame(t = seq_len(n), mid = cumsum(rnorm(n)))
band$spread <- 5 + abs(cumsum(rnorm(n, sd = 0.05)))
ggplot(band, aes(t, ymin = mid - spread, ymax = mid + spread)) +
  geom_ribbon_fast(alpha = 0.6) +
  geom_line_fast(aes(y = mid))
```
