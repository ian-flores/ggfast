# Fast line layer for large data

A drop-in for
[`ggplot2::geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html).
A noisy line, one that goes up and down many times within a pixel
column, is drawn as one image per panel from every row; on ragg it has
the same pixels as
[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html).
A smooth line is drawn from the first, last, lowest and highest row of
each x bucket (four buckets per pixel by default). That keeps every
peak, but anti-aliased edge pixels can differ slightly from
[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html).

## Usage

``` r
geom_line_fast(
  mapping = NULL,
  data = NULL,
  position = "identity",
  ...,
  n_bins = NULL,
  multiplier = 4,
  raster = getOption("ggfast.raster", raster_default()),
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

- n_bins:

  Number of x buckets. Overrides `multiplier`.

- multiplier:

  Buckets per device pixel when `n_bins` is `NULL`. More buckets bring
  the reduced rows closer to
  [`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
  and cost time.

- raster:

  `NA` (the default) draws a noisy line as an image and a smooth one
  from its reduced rows. `TRUE` always draws the image when it can,
  `FALSE` never does. The default comes from the option `ggfast.raster`,
  so `options(ggfast.raster = FALSE)` changes it for the session;
  [`ggfast_enable()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
  has the same argument.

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

  If `FALSE`, the layer does not combine its mapping with the plot's
  default aesthetics (as in ggplot2 layers).

## Details

Groups, facets, free scales, transformed scales, `orientation` and
[`coord_flip()`](https://ggplot2.tidyverse.org/reference/coord_flip.html)
work as in
[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html).
Small data, up to 16 rows per pixel, is drawn as it is. x does not need
to be sorted.

These cases are drawn another way, with a message:

- On a non-linear coord such as
  [`coord_polar()`](https://ggplot2.tidyverse.org/reference/coord_radial.html),
  every row is drawn, as
  [`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
  would.

- A dashed line, an arrow, a join other than round, or a colour, alpha
  or width that changes along a group can't be drawn as an image, so the
  reduced rows are drawn.

- If a future ggplot2 changes the internals this layer relies on, it
  falls back to `geom_line(stat = "m4")`, with one warning per session.

The exact rules are in the [internals
article](https://ian-flores.github.io/ggfast/articles/internals.html).

## Examples

``` r
library(ggplot2)
set.seed(1)
n <- 1e5
walk <- data.frame(x = seq_len(n), y = cumsum(rnorm(n)))
ggplot(walk, aes(x, y)) +
  geom_line_fast()


# One reduced line per group
walks <- data.frame(
  x = rep(seq_len(n), 2),
  y = c(cumsum(rnorm(n)), cumsum(rnorm(n))),
  series = rep(c("a", "b"), each = n)
)
ggplot(walks, aes(x, y, colour = series)) +
  geom_line_fast()


# A random walk is noisy, so it was drawn as an image
p <- ggplot(walk, aes(x, y)) + geom_line_fast()
p

p@layers[[1]]$last_reduction$mode
#> [1] "raster"

# Reduced rows only, with more buckets per pixel
ggplot(walk, aes(x, y)) +
  geom_line_fast(raster = FALSE, multiplier = 16)
```
