# Summaries of y at each x, computed in Rust

A drop-in for
[`stat_summary()`](https://ggplot2.tidyverse.org/reference/stat_summary.html)
for the summaries used on large data: `fun.data = mean_se` (the
default), `mean_sdl`, `mean_cl_normal` and `median_hilow`, and `fun`,
`fun.min` and `fun.max` given as `mean`, `median`, `min`, `max`, `sum`
or `length` (the functions themselves or their names). These are
computed from all rows in Rust, in one parallel pass over all groups;
before ggplot2 processes the data, the layer replaces it with one row
per group, x value and panel. See the [internals
article](https://ian-flores.github.io/ggfast/articles/internals.html#boxplots-violins-and-summaries).

## Usage

``` r
stat_summary_fast(
  mapping = NULL,
  data = NULL,
  geom = "pointrange",
  position = "identity",
  ...,
  fun.data = NULL,
  fun = NULL,
  fun.max = NULL,
  fun.min = NULL,
  fun.args = list(),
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

- geom:

  The geometric object to use to display the data for this layer. When
  using a `stat_*()` function to construct a layer, the `geom` argument
  can be used to override the default coupling between stats and geoms.
  The `geom` argument accepts the following:

  - A `Geom` ggproto subclass, for example `GeomPoint`.

  - A string naming the geom. To give the geom as a string, strip the
    function name of the `geom_` prefix. For example, to use
    [`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html),
    give the geom as `"point"`.

  - For more information and other ways to specify the geom, see the
    [layer
    geom](https://ggplot2.tidyverse.org/reference/layer_geoms.html)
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

- fun.data:

  A function that is given the complete data and should return a data
  frame with variables `ymin`, `y`, and `ymax`.

- fun.min, fun, fun.max:

  Alternatively, supply three individual functions that are each passed
  a vector of values and should return a single number.

- fun.args:

  Optional additional arguments passed on to the functions.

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

## Same output as stat_summary()

The layer data equals that of
[`stat_summary()`](https://ggplot2.tidyverse.org/reference/stat_summary.html)
with the same arguments, with discrete or continuous x, orientation,
groups, facets with fixed or free scales, transformed scales, `fun.args`
(`mult` and `conf.int`, as the summary functions take them) and the same
"Removed n rows" warnings. Minima, maxima, medians, quantiles
(`median_hilow`) and counts are identical: they are selected values, and
the median of an even number of values is
[`mean()`](https://rdrr.io/r/base/mean.html) of the same two values.
Means, sums, variances and what is computed from them are sums of
doubles: the layer adds them with compensated (Neumaier) summation,
accurate to a few units in the last place whatever the number of rows,
and computes the mean as [`mean()`](https://rdrr.io/r/base/mean.html)
does (the sum divided by n, then the mean of the residuals added). R
adds in extended precision on x86 and in double precision elsewhere, so
its own error grows with the number of rows; the two agree to about
1e-12 relative on the data in the tests and the benchmarks (see
`vignette("benchmarks", package = "ggfast")`), not to the last bit.

Any other summary (your own function, a formula, other `fun.args`) is
computed by
[`stat_summary()`](https://ggplot2.tidyverse.org/reference/stat_summary.html)
itself on the full data, without a message: the layer then gains
nothing. `mean_sdl`, `mean_cl_normal` and `median_hilow` call the Hmisc
package in ggplot2; without Hmisc installed they are left to
[`stat_summary()`](https://ggplot2.tidyverse.org/reference/stat_summary.html)
too. A weight, a continuous aesthetic other than x and y, or position
scale limits also leave the layer to
[`stat_summary()`](https://ggplot2.tidyverse.org/reference/stat_summary.html),
with one message.

## Examples

``` r
library(ggplot2)
set.seed(1)
n <- 2e5
d <- data.frame(
  hour = sample(0:23, n, TRUE),
  line = sample(c("A", "B"), n, TRUE)
)
d$wait <- rgamma(n, shape = 2 + (d$line == "B"), rate = 1 + sin(d$hour / 4))

# Mean and standard error per hour and line
ggplot(d, aes(hour, wait, colour = line)) +
  stat_summary_fast()
#> No summary function supplied, defaulting to `mean_se()`


# Median with the range, drawn as a line and a ribbon
ggplot(d, aes(hour, wait, colour = line, fill = line)) +
  stat_summary_fast(fun = median, fun.min = min, fun.max = max,
                    geom = "ribbon", alpha = 0.2, colour = NA) +
  stat_summary_fast(fun = median, geom = "line")


# Same layer data as stat_summary() (means to about 1e-12)
p <- ggplot(d, aes(hour, wait)) + stat_summary(fun = median)
q <- ggplot(d, aes(hour, wait)) + stat_summary_fast(fun = median)
identical(layer_data(p), layer_data(q))
#> [1] TRUE
```
