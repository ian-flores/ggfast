# Smoothed density layer that bins in Rust

A drop-in for
[`geom_density()`](https://ggplot2.tidyverse.org/reference/geom_density.html):
the same curves, computed faster on large data.
[`stat_density()`](https://ggplot2.tidyverse.org/reference/geom_density.html)
calls [`stats::density()`](https://rdrr.io/r/stats/density.html), which
bins the data linearly onto a grid of 512 or more points and convolves
the grid with the kernel by FFT. This layer runs the same steps: the
passes over all rows (the bandwidth rule's variance and quartiles, the
weight sums and the linear binning) in Rust, in parallel, and the
convolution, interpolation and reflection at `bounds` with R's and
ggplot2's own code. As the binned layers do, it replaces the data
ggplot2 processes with a few rows per group and panel, so the scales are
trained to the same range. See the [internals
article](https://ian-flores.github.io/ggfast/articles/internals.html#densities).

## Usage

``` r
geom_density_fast(
  mapping = NULL,
  data = NULL,
  stat = "density",
  position = "identity",
  ...,
  outline.type = "upper",
  lineend = "butt",
  linejoin = "round",
  linemitre = 10,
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

  The statistical transformation. Only the default, `"density"`, is
  computed by `ggfast`; with any other stat the layer is
  [`ggplot2::geom_density()`](https://ggplot2.tidyverse.org/reference/geom_density.html)'s,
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

## Same output as geom_density(), to 1e-9

The layer data
([`layer_data()`](https://ggplot2.tidyverse.org/reference/ggplot_build.html))
equals that of
[`geom_density()`](https://ggplot2.tidyverse.org/reference/geom_density.html)
with the same arguments, up to floating-point rounding: every numeric
column is within 1e-9 times the largest absolute value of that column
(the tests check this; the differences measured are about 1e-14), and
every other column is identical. This holds for every `kernel`, `bw`
(`"nrd0"`, `"nrd"`, `"ucv"`, `"bcv"`, `"SJ"`, `"SJ-ste"`, `"SJ-dpi"` or
a number), `adjust`, `n`, `trim` and `bounds`, with weights, groups,
fill or colour by a discrete variable,
[`position_stack()`](https://ggplot2.tidyverse.org/reference/position_stack.html),
[`position_fill()`](https://ggplot2.tidyverse.org/reference/position_stack.html)
and
[`position_identity()`](https://ggplot2.tidyverse.org/reference/position_identity.html),
facets, `orientation = "y"`, transformed scales, Date and date-time x,
and the same "Removed n rows" and bounds warnings. The differences come
from the order in which sums are added: Rust adds per thread chunk, R in
row order (in extended precision on x86), and the FFT spreads such
last-bit differences over the grid.

What changes the method, not the result:

- `bw = "ucv"`, `"bcv"` or `"SJ*"` run R's own selectors
  ([`stats::bw.ucv()`](https://rdrr.io/r/stats/bandwidth.html) etc.) on
  a copy of the group's values; they cost what they cost in
  [`geom_density()`](https://ggplot2.tidyverse.org/reference/geom_density.html).

- Scale limits, a scale `na.value`, a binned position scale, an
  aesthetic computed with
  [`stage()`](https://ggplot2.tidyverse.org/reference/aes_eval.html), a
  continuous aesthetic other than x / y / weight / group (e.g.
  `colour = z`), weights that are not all finite, or an x that is not a
  number, Date or date-time: the data is not reduced, ggplot2 processes
  every row and only the sums run in Rust.

- Groups with fewer than two values (inside `bounds`), negative or
  missing weights, or arguments that
  [`stats::density()`](https://rdrr.io/r/stats/density.html) rejects are
  handed to ggplot2's own code, which gives its own result, warning or
  error.

## Examples

``` r
library(ggplot2)
set.seed(1)
n <- 1e5
d <- data.frame(
  x = c(rnorm(n), rnorm(n, 3)),
  g = rep(c("a", "b"), each = n)
)
ggplot(d, aes(x)) +
  geom_density_fast()


# Groups, stacked as with geom_density(position = "stack")
ggplot(d, aes(x, fill = g)) +
  geom_density_fast(position = "stack", alpha = 0.8)


# Same layer data as geom_density(), up to rounding
p <- ggplot(d, aes(x, colour = g)) + geom_density(bounds = c(-1, Inf))
q <- ggplot(d, aes(x, colour = g)) + geom_density_fast(bounds = c(-1, Inf))
all.equal(layer_data(p), layer_data(q), tolerance = 1e-9)
#> Warning: Some data points are outside of `bounds`. Removing them.
#> Warning: Some data points are outside of `bounds`. Removing them.
#> Warning: Some data points are outside of `bounds`. Removing them.
#> Warning: Some data points are outside of `bounds`. Removing them.
#> [1] TRUE
```
