# Boxplots whose statistics are computed in Rust

A drop-in for
[`geom_boxplot()`](https://ggplot2.tidyverse.org/reference/geom_boxplot.html):
the same boxes, whiskers, outliers and notches, computed faster on large
data. Before ggplot2 processes the data, the layer replaces it with a
few rows per group and panel that give the scales the same ranges and
levels; the quantiles, outliers and counts of every group are computed
from all rows in Rust, in parallel across groups, and
[`stat_boxplot()`](https://ggplot2.tidyverse.org/reference/geom_boxplot.html)'s
own code builds the rest of each box. See the [internals
article](https://ian-flores.github.io/ggfast/articles/internals.html#boxplots-violins-and-summaries).

## Usage

``` r
geom_boxplot_fast(
  mapping = NULL,
  data = NULL,
  stat = "boxplot",
  position = "dodge2",
  ...,
  outliers = TRUE,
  outlier.colour = NULL,
  outlier.color = NULL,
  outlier.fill = NULL,
  outlier.shape = NULL,
  outlier.size = NULL,
  outlier.stroke = 0.5,
  outlier.alpha = NULL,
  whisker.colour = NULL,
  whisker.color = NULL,
  whisker.linetype = NULL,
  whisker.linewidth = NULL,
  staple.colour = NULL,
  staple.color = NULL,
  staple.linetype = NULL,
  staple.linewidth = NULL,
  median.colour = NULL,
  median.color = NULL,
  median.linetype = NULL,
  median.linewidth = NULL,
  box.colour = NULL,
  box.color = NULL,
  box.linetype = NULL,
  box.linewidth = NULL,
  notch = FALSE,
  notchwidth = 0.5,
  staplewidth = 0,
  varwidth = FALSE,
  na.rm = FALSE,
  orientation = NA,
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

  The statistical transformation. Only the default, `"boxplot"`, is
  computed by `ggfast`; with any other stat the layer is
  [`ggplot2::geom_boxplot()`](https://ggplot2.tidyverse.org/reference/geom_boxplot.html)'s,
  with a message.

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

- outliers:

  Whether to display (`TRUE`) or discard (`FALSE`) outliers from the
  plot. Hiding or discarding outliers can be useful when, for example,
  raw data points need to be displayed on top of the boxplot. By
  discarding outliers, the axis limits will adapt to the box and
  whiskers only, not the full data range. If outliers need to be hidden
  and the axes needs to show the full data range, please use
  `outlier.shape = NA` instead.

- outlier.colour, outlier.color, outlier.fill, outlier.shape,
  outlier.size, outlier.stroke, outlier.alpha:

  Default aesthetics for outliers. Set to `NULL` to inherit from the
  data's aesthetics.

- whisker.colour, whisker.color, whisker.linetype, whisker.linewidth:

  Default aesthetics for the whiskers. Set to `NULL` to inherit from the
  data's aesthetics.

- staple.colour, staple.color, staple.linetype, staple.linewidth:

  Default aesthetics for the staples. Set to `NULL` to inherit from the
  data's aesthetics. Note that staples don't appear unless the
  `staplewidth` argument is set to a non-zero size.

- median.colour, median.color, median.linetype, median.linewidth:

  Default aesthetics for the median line. Set to `NULL` to inherit from
  the data's aesthetics.

- box.colour, box.color, box.linetype, box.linewidth:

  Default aesthetics for the boxes. Set to `NULL` to inherit from the
  data's aesthetics.

- notch:

  If `FALSE` (default) make a standard box plot. If `TRUE`, make a
  notched box plot. Notches are used to compare groups; if the notches
  of two boxes do not overlap, this suggests that the medians are
  significantly different.

- notchwidth:

  For a notched box plot, width of the notch relative to the body
  (defaults to `notchwidth = 0.5`).

- staplewidth:

  The relative width of staples to the width of the box. Staples mark
  the ends of the whiskers with a line.

- varwidth:

  If `FALSE` (default) make a standard box plot. If `TRUE`, boxes are
  drawn with widths proportional to the square-roots of the number of
  observations in the groups (possibly weighted, using the `weight`
  aesthetic).

- na.rm:

  If `FALSE`, the default, missing values are removed with a warning. If
  `TRUE`, missing values are silently removed.

- orientation:

  The orientation of the layer. The default (`NA`) automatically
  determines the orientation from the aesthetic mapping. In the rare
  event that this fails it can be given explicitly by setting
  `orientation` to either `"x"` or `"y"`. See the *Orientation* section
  for more detail.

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

## Value

A ggplot2 layer.

## Same output as geom_boxplot()

The layer data
([`layer_data()`](https://ggplot2.tidyverse.org/reference/ggplot_build.html))
equals that of
[`geom_boxplot()`](https://ggplot2.tidyverse.org/reference/geom_boxplot.html)
with the same arguments: the five statistics, every outlier (in data
order, as ggplot2 returns them), notches, `width`, `varwidth`, `coef`,
orientation (`aes(value, group)` gives horizontal boxes, as with
[`geom_boxplot()`](https://ggplot2.tidyverse.org/reference/geom_boxplot.html)),
discrete or continuous positions (a continuous x needs `aes(group = )`,
e.g. `cut_width(x, 1)`), positions `"dodge2"` and `"dodge"` with fill
groups, facets with fixed or free scales, transformed scales (e.g.
[`scale_y_log10()`](https://ggplot2.tidyverse.org/reference/scale_continuous.html)),
and the same "Removed n rows" warnings. The quantiles are R's
`quantile(type = 7)`: selected order statistics combined with the same
arithmetic, so they are identical, not approximately equal.

What is computed by ggplot2's own code instead, with one message:
weighted boxplots (`aes(weight = )`, which ggplot2 computes with the
quantreg package), `quantile.type` other than 7, and layers the
reduction cannot model exactly (position scale limits, a scale
`na.value`, a binned position scale, a continuous aesthetic other than
x, y and group, a position of another class).
[`stage()`](https://ggplot2.tidyverse.org/reference/aes_eval.html) and
other stats are left to ggplot2 without a message.

The outliers are data the geom draws: a layer with many outliers (heavy
tails, many rows) still draws each one, as
[`geom_boxplot()`](https://ggplot2.tidyverse.org/reference/geom_boxplot.html)
does; use `outliers = FALSE` to leave them out of the drawing.

## Examples

``` r
library(ggplot2)
set.seed(1)
n <- 2e5
d <- data.frame(
  site = sample(c("north", "south", "east", "west"), n, TRUE),
  year = sample(c("2023", "2024"), n, TRUE)
)
d$value <- rlnorm(n, meanlog = as.integer(factor(d$site)) / 4)
ggplot(d, aes(site, value)) +
  geom_boxplot_fast()


# Dodged by a fill group, as with geom_boxplot()
ggplot(d, aes(site, value, fill = year)) +
  geom_boxplot_fast(outlier.alpha = 0.2) +
  scale_y_log10()


# Same layer data as geom_boxplot()
p <- ggplot(d, aes(site, value)) + geom_boxplot()
q <- ggplot(d, aes(site, value)) + geom_boxplot_fast()
identical(layer_data(p), layer_data(q))
#> [1] TRUE
```
