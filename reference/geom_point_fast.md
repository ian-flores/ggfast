# Scatter layer binned to a count raster before ggplot2 sees the data

Evaluates x, y and facet variables on the raw data, bins each panel in
Rust, and hands ggplot2 a tiny layer: per panel, one row per distinct
count value (so the `fill` scale trains on the counts and builds an
exact count -\> colour table) plus the rows holding the x / y extremes
(so the position scales train on the data range). The count grids are
stashed on the layer and drawn as one raster per panel.

## Usage

``` r
geom_point_fast(
  mapping = NULL,
  data = NULL,
  ...,
  bins = "panel",
  blend = c("linear", "srgb"),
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

  Grid size per panel. `"panel"` (default) measures the real panel size
  by laying out a tiny proxy of the plot off-screen (same theme, scales,
  coord, facets and legend; other layers included, big ones row-sampled)
  and bins over each panel's full range at one bin per device pixel
  (measured within 0.3 percent of the pixel size; costs ~50 ms per
  render plus ~35 ms per extra facet panel). When drawing to a ragg
  device the proxy uses an in-memory ragg device, so text is measured
  with the same fonts; on other devices it uses `pdf(NULL)` and its
  Helvetica metrics, which can put the panel a few pixels off (up to ~2
  percent of its width with long legend labels) when the device's sans
  font is wider or narrower, e.g. DejaVu Sans on Linux. `"estimate"`
  uses about 90 percent of the device size divided by the facet layout
  (no fixed cost; measured 1-10 percent more bins than pixels with
  legends or facets, so some bin columns are dropped when the raster is
  resampled). Or an explicit `c(w, h)`. Without an open device `"panel"`
  behaves like `"estimate"`.

- blend:

  Colour mode only: how level colours are averaged per cell. `"linear"`
  (default) decodes sRGB to linear light, takes the count-weighted mean
  and re-encodes; `"srgb"` averages the sRGB values directly (darker,
  muddier mixtures).

- parallel:

  Use the rayon kernel for binning.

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

Details and limits:

- Use `scale_fill_*()` to colour counts (e.g.
  `scale_fill_viridis_c(trans = "log10")`); the legend title is "count".

- A discrete `colour` mapping gives per-colour counts blended into one
  raster: each cell is the count-weighted mean of the level colours from
  the user's discrete colour scale (see `blend`), with a normal discrete
  colour legend. The cell's total count is mapped to `alpha` through a
  normal continuous alpha scale, which gives a "count" legend. Unless
  the user adds an alpha scale (with `transform` and `range` arguments
  to
  [`scale_alpha_continuous()`](https://ggplot2.tidyverse.org/reference/scale_alpha.html)),
  the layer adds one named "count" with a log10 transform and range 0.3
  to 1. At most 64 levels. Continuous colour, size, alpha, shape and
  fill mappings are ignored with a warning.

- Bins: see `bins`. When measuring panels, other layers of the plot are
  included as they are if their data has at most 1e5 rows; otherwise
  with an evenly spaced 1e4-row sample plus the rows holding each
  numeric column's minimum and maximum (axis ranges are then right for
  monotone mappings; legend levels missing from the sample are not
  seen). Layers with function-valued `data` have the function applied to
  the plot data first (as ggplot2 does, so it runs once more per
  render); if it errors, that layer is left out of the measurement. If a
  skipped or sampled layer changes the panel size, the grid is off by
  that many pixels.

- Windows:
  [`coord_cartesian()`](https://ggplot2.tidyverse.org/reference/coord_cartesian.html)
  limits, else scale limits, else the panel's own data range (correct
  for fixed and free facet scales). Transformed position scales are
  binned in transformed space.

- Facet variables are evaluated from the original rows (one
  representative row per panel is carried), so expressions in facets
  work.

- If ggplot2's internals do not match what this layer relies on, it
  falls back to binning at draw time with
  [`geom_point_raster()`](https://ian-flores.github.io/ggfast/reference/geom_point_raster.md)
  (no count legend), with one warning per session.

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
```
