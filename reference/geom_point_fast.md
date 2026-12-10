# Fast scatter layer for large data

A drop-in for
[`ggplot2::geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
that draws each panel as one image with a cell per device pixel. What a
pixel shows depends on what you map and set:

## Usage

``` r
geom_point_fast(
  mapping = NULL,
  data = NULL,
  ...,
  bins = "panel",
  blend = c("linear", "srgb"),
  colour_fun = c("mean", "min", "max", "last"),
  parallel = TRUE,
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

- bins:

  Grid size per panel. `"panel"` (the default) gives one cell per device
  pixel; to find the pixels it lays out a small copy of the plot
  off-screen first. `"estimate"` guesses the grid from the device size
  and skips that step. `c(w, h)` sets it yourself. On non-linear coords
  only `"panel"` works.

- blend:

  How a discrete colour's levels are mixed in a pixel. `"linear"` (the
  default) mixes in linear light; `"srgb"` averages the stored values,
  which gives darker mixtures.

- colour_fun:

  With a numeric `colour` mapping, the summary per pixel: `"mean"` (the
  default), `"min"`, `"max"` or `"last"` (the last row in data order, as
  overplotting shows it). It is taken on the colour scale's transformed
  values. Not used when the points themselves are drawn.

- parallel:

  Use several threads for binning and drawing.

- show.legend:

  logical. Should this layer be included in the legends? `NA`, the
  default, includes if any aesthetics are mapped. `FALSE` never
  includes, and `TRUE` always includes. It can also be a named logical
  vector to finely select the aesthetics to display. To include legend
  keys for all levels, even when no data exists, use `TRUE`. If `NA`,
  all levels are shown in legend, but unobserved levels are omitted.

- inherit.aes:

  If `FALSE`, the layer does not combine its mapping with the plot's
  default aesthetics (as in ggplot2 layers).

## Details

- With only x and y, the number of points in it, through the `fill`
  scale, with a `count` legend. Add a fill scale to change the colours,
  for example `scale_fill_continuous(transform = "log10")`.

- With a discrete `colour`, the mix of its points' colours, weighted by
  how many there are of each, with a colour legend and a `count` legend
  for opacity. Up to 64 levels; with more, the colour is ignored with a
  warning.

- With a numeric `colour`, the mean of that variable over its points
  (see `colour_fun`), with the colourbar
  [`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
  would draw.
  [`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
  shows whichever point was drawn last instead; `colour_fun = "last"`
  gives you that.

- With `size`, `alpha`, `shape` or `stroke` set, or `size`, `alpha`,
  `shape`, `stroke` or `fill` mapped, the points themselves, drawn as
  ragg draws them, with
  [`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)'s
  legends. Where many translucent points pile up the result can differ
  from ragg by a few levels of 255.

Counts and summaries put each point in the one pixel that holds its
centre, so they look finer than
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)'s
discs.

[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
draws the layer itself, with a message, for:

- a shape R draws as text, such as `shape = "a"`;

- a mapped `size`, `alpha`, `fill` or `colour` that is neither numeric
  nor discrete (dates, for example), or a mapped `stroke` that is not
  numeric;

- more than 64 colour levels with size or alpha set, or more than 64
  levels of a mapped shape or fill;

- counts on a non-linear coord with `bins` other than `"panel"`.

If a future ggplot2 changes the internals this layer relies on, it falls
back to
[`geom_point_raster()`](https://ian-flores.github.io/ggfast/reference/geom_point_raster.md),
with one warning per session. The layer keeps the data of its two most
recent builds, so printing an older built plot drops the layer, with a
message.

## Examples

``` r
library(ggplot2)
set.seed(1)
n <- 1e5
k <- sample(3, n, replace = TRUE)
pts <- data.frame(
  x = rnorm(n, c(0, 3, 1)[k], c(1, 0.6, 0.4)[k]),
  y = rnorm(n, c(0, 2, -2)[k], c(1, 0.6, 0.4)[k]),
  cluster = factor(c("a", "b", "c")[k])
)

# Each pixel is coloured by the number of points in it
ggplot(pts, aes(x, y)) +
  geom_point_fast()


# Counts are a normal fill scale
ggplot(pts, aes(x, y)) +
  geom_point_fast() +
  scale_fill_continuous(transform = "log10")


# A discrete colour blends the groups' colours in each pixel
ggplot(pts, aes(x, y, colour = cluster)) +
  geom_point_fast()


# Facets get one count image per panel
ggplot(pts, aes(x, y)) +
  geom_point_fast() +
  facet_wrap(~cluster)


# A fixed, coarse grid instead of one bin per pixel
ggplot(pts, aes(x, y)) +
  geom_point_fast(bins = c(40, 30))


# A continuous colour: the mean of z over the points in each pixel
pts$z <- pts$x * pts$y
ggplot(pts, aes(x, y, colour = z)) +
  geom_point_fast()


# The last row in each pixel, as overplotting shows it, on a log scale
pts$w <- exp(pts$y)
ggplot(pts, aes(x, y, colour = w)) +
  geom_point_fast(colour_fun = "last") +
  scale_colour_continuous(transform = "log10")


# Size and alpha set: the points themselves, drawn as ragg draws them
ggplot(pts, aes(x, y)) +
  geom_point_fast(size = 0.8, alpha = 0.05)


# With a discrete colour, mixed in data order like geom_point()
ggplot(pts, aes(x, y, colour = cluster)) +
  geom_point_fast(size = 2, alpha = 0.1)


# Mapped size with a numeric colour: each point in its own size and colour
ggplot(pts[1:2e4, ], aes(x, y, size = abs(z), colour = z)) +
  geom_point_fast(alpha = 0.3)
```
