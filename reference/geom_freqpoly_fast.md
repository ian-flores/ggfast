# Frequency polygon layer that bins in Rust

A drop-in for
[`geom_freqpoly()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html):
the same lines, computed faster on large data.
[`geom_freqpoly()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html)
is
[`stat_bin()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html)
with `pad = TRUE` drawn with
[`geom_path()`](https://ggplot2.tidyverse.org/reference/geom_path.html);
this layer bins with the same fast stat and the same data reduction as
[`geom_histogram_fast()`](https://ian-flores.github.io/ggfast/reference/geom_histogram_fast.md),
and draws with
[`geom_path()`](https://ggplot2.tidyverse.org/reference/geom_path.html).

## Usage

``` r
geom_freqpoly_fast(
  mapping = NULL,
  data = NULL,
  stat = "bin",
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

  The statistical transformation. Only the default, `"bin"`, is binned
  by `ggfast`; with any other stat the layer is
  [`ggplot2::geom_freqpoly()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html)'s,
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

## Same output as geom_freqpoly()

The layer data equals that of
[`geom_freqpoly()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html)
with the same arguments, in the same cases and with the same exceptions
as listed for
[`geom_histogram_fast()`](https://ian-flores.github.io/ggfast/reference/geom_histogram_fast.md)
(sums of non-integer weights can differ in the last bits). With a `stat`
other than `"bin"` there is nothing to bin, and the layer is
[`geom_freqpoly()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html)'s,
with a message.

[`stat_bin()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html)
with `geom = "line"`, `"step"`, `"area"` or `"point"` uses the same
stat;
[`ggfast_enable()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
switches those layers too.

## Examples

``` r
library(ggplot2)
set.seed(1)
n <- 1e5
d <- data.frame(
  x = c(rnorm(n), rnorm(n, 3)),
  g = rep(c("a", "b"), each = n)
)
ggplot(d, aes(x, colour = g)) +
  geom_freqpoly_fast(binwidth = 0.2)


# Same layer data as geom_freqpoly()
p <- ggplot(d, aes(x, colour = g)) + geom_freqpoly(bins = 60)
q <- ggplot(d, aes(x, colour = g)) + geom_freqpoly_fast(bins = 60)
identical(layer_data(p), layer_data(q))
#> [1] TRUE
```
