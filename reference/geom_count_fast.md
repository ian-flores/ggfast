# Counts of overlapping points that counts in Rust

A drop-in for
[`geom_count()`](https://ggplot2.tidyverse.org/reference/geom_count.html):
the same points, sized by the number of rows at each x, y location,
computed faster on large data. The layer counts the rows per location,
group and panel in Rust and hands ggplot2 one row per distinct location,
group and panel;
[`stat_sum()`](https://ggplot2.tidyverse.org/reference/geom_count.html)
then sums the counts those rows carry (as
[`geom_bar_fast()`](https://ian-flores.github.io/ggfast/reference/geom_bar_fast.md)
does for
[`stat_count()`](https://ggplot2.tidyverse.org/reference/geom_bar.html)).

## Usage

``` r
geom_count_fast(
  mapping = NULL,
  data = NULL,
  stat = "sum",
  position = "identity",
  ...,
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

  The statistical transformation. Only the default, `"sum"`, is counted
  by `ggfast`; with any other stat the layer is
  [`ggplot2::geom_count()`](https://ggplot2.tidyverse.org/reference/geom_count.html)'s,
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

## Value

A ggplot2 layer.

## Same output as geom_count()

The layer data equals that of
[`geom_count()`](https://ggplot2.tidyverse.org/reference/geom_count.html)
with the same arguments: `n` and `prop` (also with
`aes(size = after_stat(prop), group = ...)`), with weights, discrete or
continuous x and y (also on transformed scales), discrete colour or
other aesthetics, facets with fixed or free scales, and the same
"Removed n rows" warnings. Unweighted counts and counts with integer
weights are exact; sums of double weights can differ from ggplot2's in
the last bits. The cases that are not reduced are those listed for
[`geom_bar_fast()`](https://ian-flores.github.io/ggfast/reference/geom_bar_fast.md).

The gain is large when many rows share a location (discrete or rounded
data, which is what
[`geom_count()`](https://ggplot2.tidyverse.org/reference/geom_count.html)
is for); with mostly distinct locations there is little to gain, as
ggplot2 still gets one row per location.

## Examples

``` r
library(ggplot2)
set.seed(1)
n <- 2e5
d <- data.frame(x = rpois(n, 4), y = rpois(n, 2))
ggplot(d, aes(x, y)) +
  geom_count_fast()


# Same layer data as geom_count()
p <- ggplot(d, aes(x, y)) + geom_count()
q <- ggplot(d, aes(x, y)) + geom_count_fast()
identical(layer_data(p), layer_data(q))
#> [1] TRUE
```
