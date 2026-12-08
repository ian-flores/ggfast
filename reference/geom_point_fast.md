# Scatter layer for big data, drawn as one image per panel

A drop-in for
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
on large data that draws each panel as one image with a cell per device
pixel: the points themselves as ragg draws them when you set or map
their size, alpha, shape, stroke or fill, and otherwise a different,
stated picture (counts or a summary per pixel). What a cell shows
depends on the call:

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

  Grid size per panel. `"panel"` (default): the cells are the device
  pixels each panel touches (partly covered edge pixels included), so
  the image is drawn without scaling. The layer finds them at build time
  by laying out a tiny proxy of the plot off-screen on a device of the
  same kind and size (ragg: in-memory ragg; png, svg, cairo_pdf on
  cairo: the same cairo device writing to no file; Quartz: an off-screen
  Quartz device; otherwise `pdf(NULL)`), with the same theme, scales,
  coord, facets and legend (other layers included, big ones
  row-sampled). The count legend's labels depend on the counts, so it
  measures again when they change (at most three proxy layouts, ~50 ms
  each plus ~35 ms per extra facet panel). When the panel is drawn, its
  pixels are read again; if they differ from the measured ones (the plot
  drawn at another size, or text laid out differently than on the proxy)
  the panel's rows are binned again for the drawn pixels. The legend
  stays the one trained at build time: cells with more points than its
  maximum get the maximum's colour. With
  [`coord_flip()`](https://ggplot2.tidyverse.org/reference/coord_flip.html)
  the cells are the panel's device pixels as well, with the data's y
  across. On a non-linear coord
  ([`coord_transform()`](https://ggplot2.tidyverse.org/reference/coord_transform.html),
  [`coord_polar()`](https://ggplot2.tidyverse.org/reference/coord_radial.html),
  [`coord_radial()`](https://ggplot2.tidyverse.org/reference/coord_radial.html))
  each point's position goes through the coord's
  [`transform()`](https://rdrr.io/r/base/transform.html) (with the
  panel's parameters from the measurement, checked again when the panel
  is drawn) and counts in the device pixel it lands in, so a cell is a
  device pixel there too; there only `"panel"` is available (otherwise
  [`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
  draws the layer, with a message). `"estimate"` uses about 90 percent
  of the device size divided by the facet layout (no fixed cost;
  measured 1-10 percent more bins than pixels with legends or facets, so
  some bin columns are dropped when the raster is resampled). Or an
  explicit `c(w, h)` (columns and rows of the image: with
  [`coord_flip()`](https://ggplot2.tidyverse.org/reference/coord_flip.html),
  w bins the data's y). Without an open device `"panel"` bins like
  `"estimate"` at build time and bins again for the device pixels when
  drawn.

- blend:

  Colour mode only: how level colours are averaged per cell. `"linear"`
  (default) decodes sRGB to linear light, takes the count-weighted mean
  and re-encodes; `"srgb"` averages the sRGB values directly (darker,
  muddier mixtures).

- colour_fun:

  With a continuous `colour` mapping (and no size, alpha, shape or
  stroke set or mapped): the summary of the colour variable per pixel,
  `"mean"` (default), `"min"`, `"max"` or `"last"` (the last row in data
  order, what overplotting shows). See the section "Continuous colour".
  With points drawn one by one it is not used.

- parallel:

  Use the rayon kernels (binning and drawing).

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

- Nothing set and no colour mapped: the number of points in each pixel,
  through the `fill` scale, with a "count" legend.

- A discrete `colour`: per-colour counts blended in each pixel, with a
  colour legend and a "count" legend.

- A continuous `colour`: per pixel, a summary of the colour variable
  over the points in that pixel (see `colour_fun`), through the plot's
  colour scale, with the same colourbar as
  [`ggplot2::geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html).

- `size`, `alpha`, `shape` or `stroke` set as constants, or `size`,
  `alpha`, `shape`, `stroke` or `fill` mapped (with any colour:
  constant, discrete or numeric): the points themselves, each in its own
  shape, colour, fill, size and alpha, drawn as ragg draws them, with
  the same legends as
  [`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html).

Whatever cannot be drawn this way is drawn by
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
itself, with a message (see "When geom_point() draws it instead").

The layer evaluates x, y, colour and facet variables on the raw data in
Rust and hands ggplot2 a tiny layer (the rows holding the x and y
extremes, plus the values the legends need), so ggplot2's per-row work
is skipped.

Details and limits (count images):

- Use `scale_fill_*()` to colour counts (e.g.
  `scale_fill_continuous(transform = "log10")`); the legend title is
  "count".

- A discrete `colour` mapping gives per-colour counts blended into one
  raster: each cell is the count-weighted mean of the level colours from
  the user's discrete colour scale (see `blend`), with a normal discrete
  colour legend. The cell's total count is mapped to `alpha` through a
  normal continuous alpha scale, which gives a "count" legend. Unless
  the user adds an alpha scale (with `transform` and `range` arguments
  to
  [`scale_alpha_continuous()`](https://ggplot2.tidyverse.org/reference/scale_alpha.html)),
  the layer adds one named "count" with a log10 transform and range 0.3
  to 1. At most 64 levels (more: the colour is ignored with a warning).
  A constant `colour` alone does not change the count image.

- Bins: see `bins`. When measuring panels, other layers of the plot are
  included as they are if their data has at most 1e5 rows; otherwise
  with an evenly spaced 1e4-row sample plus the rows holding each
  numeric column's minimum and maximum (axis ranges are then right for
  monotone mappings; legend levels missing from the sample are not
  seen). Layers with function-valued `data` have the function applied to
  the plot data first (as ggplot2 does, so it runs once more per
  render); if it errors, that layer is left out of the measurement. If a
  skipped or sampled layer changes the panel size, the panel is binned
  again when drawn.

- Panel mode keeps the positions of the layer's two most recent builds
  for binning again at draw time; an older build that needs it is drawn
  at its measured grid, scaled to the panel.

- Sometimes no panel size is consistent with its own legend: counts at
  one size give legend labels that make the panel the other size, and
  back. The layer then uses the size whose counts lie within the range
  of the legend it was measured with and trains the legend on that whole
  range, so the legend can reach one or two counts above the largest
  count drawn.

- Windows:
  [`coord_cartesian()`](https://ggplot2.tidyverse.org/reference/coord_cartesian.html)
  limits, else scale limits, else the panel's own data range (correct
  for fixed and free facet scales). Transformed position scales are
  binned in transformed space.

- Facet variables are evaluated from the original rows (one
  representative row per panel is carried), so expressions in facets
  work.

- If ggplot2's internals differ from what ggfast relies on (checked once
  per session), the layer falls back to
  [`geom_point_raster()`](https://ian-flores.github.io/ggfast/reference/geom_point_raster.md),
  which bins at draw time more slowly and without the count legend, with
  one warning per session.

## Continuous colour

With `aes(colour = z)` and `z` numeric, each device pixel shows a
summary of `z` over the points whose position falls in that pixel,
mapped through the plot's colour scale when the panel is drawn. The
scale is the one
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
would use (the default, or the one you add), trained on the range of
`z`, so the colourbar, breaks, labels, limits, `oob`, transformations
(e.g. `scale_colour_continuous(transform = "log10")`), binned scales and
`na.value` are the same as with
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html).

`colour_fun` chooses the summary:

- `"mean"` (default): the mean of `z` in the pixel.

- `"min"`, `"max"`: the smallest or largest value.

- `"last"`: the value of the last row (in data order) in the pixel,
  which is what overplotting shows:
  [`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
  draws rows in order and the last one ends on top.

The mean is a different picture from
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)'s.
With many points per pixel,
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
shows whichever point was drawn last, which depends on the row order of
the data and hides every other value in that pixel; the mean shows all
of them and does not change when the rows are shuffled. That is usually
the more honest picture of a dense scatter. Use `"last"` to reproduce
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)'s
choice.

Summaries are taken in the colour scale's transformed space, where
ggplot2 itself works (stats see transformed values too): with a log10
colour scale the mean is the mean of `log10(z)`, i.e. the colour of the
geometric mean. Values outside the scale limits go through the scale's
`oob` first, as in
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html):
censored ones become missing.

Missing values: rows whose transformed `z` is `NA`, `NaN` or infinite do
not enter the mean, min or max. A pixel whose points are all missing
gets the scale's `na.value` (as
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
draws them); a pixel with some missing and some finite values shows the
summary of the finite ones. For `"last"`, the last row decides, missing
or not, except that when `na.value` is `NA` (missing points not drawn)
the last finite row does.

Pixels: one per device pixel, measured when the panel is drawn (`bins`
does not apply). Each point counts in exactly one pixel, the one holding
its position; the image is opaque wherever a pixel has points. A
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
point covers several pixels (about 5 px across at the default size and
72 dpi), so the fast image looks thinner: it is the image of
`geom_point(shape = ".")` at 72 dpi, which it reproduces pixel for pixel
with `colour_fun = "last"`.

## Size, alpha and shape

With `size`, `alpha`, `shape` or `stroke` set as constants, or `size`,
`alpha`, `shape`, `stroke` or `fill` mapped, every point is drawn as
ragg draws it, into one image per panel with a cell per device pixel:
shape 19 (the default) is ragg's polygon for a circle of radius
`0.375 * fontsize` (with `fontsize = size * .pt + stroke * .stroke / 2`
as in
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html),
converted at the device resolution) with as many vertices as ragg uses,
filled and then stroked with width `stroke * .stroke / 2` (each pass
composited, as ragg does); shape 16 is the same circle without the
stroke; shape 20 uses radius `0.25 * fontsize`; shape `"."` is ragg's
pixel-snapped square of 0.01 inches (at least one pixel). Anti-aliased
coverage is computed exactly per pixel, with the point centre placed in
1/32 pixel steps (1/16 above 24 px radius).

Mapped size and alpha, numeric colour: each row's value is mapped
through the plot's trained scale for that aesthetic (its `map()`, so
limits, `oob`, transformations, binned scales and `na.value` act as in
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html);
a discrete mapping uses the scale's value for each level), and the point
is drawn with its own size, alpha and colour. Rows whose size or colour
maps to `NA` are not drawn
([`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
removes them with a warning); an `NA` alpha keeps the colour's alpha.
With at most 16 distinct sizes in a panel, each size gets its own
coverage table as above; with more, every point is rasterised at its
exact centre and radius (exact area coverage, no centre steps). A
numeric colour is then drawn point by point in data order, like
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html);
`colour_fun` is not used (a value other than `"last"` gives a message).
Measured against
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
(largest channel difference inside the panel): isolated points of sizes
0.5 to 8 at 72, 150 and 300 dpi differ by at most 3 when rasterised one
by one and 13 with tables; 1e6 random points with a mapped size, a
mapped alpha, or a numeric colour with alpha or size set by at most 10
(mean 0.1 to 0.9).

Colour and alpha: as in
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html),
`alpha` replaces the colour's alpha. Points are composited in data order
with source-over, per pixel, in floating point. For one colour this is
exactly the closed form `1 - prod(1 - alpha * coverage)`
(`1 - (1 - alpha)^n` for `n` points covering a pixel). With a discrete
colour the order of the rows is kept too, so several colours in one
pixel mix as they do with
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html).
The difference from ragg is rounding: ragg rounds every pixel to 8 bits
after each point, so in dense pixels its result stops short of the exact
value, while this layer rounds once. Measured ink on one pixel (0-255):
50 points with `alpha = 0.1` give 251 in ragg, 254 here (exact 253.8);
200 points with `alpha = 0.01` give 213 in ragg, 231 here (exact 231.1).

Measured against
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
rendered by ragg at 72, 150 and 300 dpi (largest difference of any
colour channel, 0-255, over the panel's pixels): isolated points of
sizes 0.5 to 8, shapes 16, 19 and 20, with and without alpha differ by
at most 14 (at most 10 below 24 px radius), and their total ink by at
most 0.11 percent; 1e6 normally distributed points with `alpha = 0.1` by
at most 5 (mean 0.5), with three colours and `alpha = 0.2` by at most 7
(mean 0.5). Shape `"."` matches exactly. Pixels on the panel's edge can
differ more: ragg clips each point there separately, the image is
clipped once.

Other shapes (0 to 15, 17, 18, 21 to 25, by number or name), and every
point when `shape`, `stroke` or `fill` is mapped, are drawn as R's
graphics engine draws a symbol on ragg: the shape is split into the
rectangles, circles (ragg's polygons), polygons and lines R uses for it,
and each is filled and then stroked (round joins and caps, width
`stroke * .stroke / 2`), each pass composited on its own. Shapes 21 to
25 are filled with `fill`, the others with `colour`. The coverage of
every pass is computed as ragg computes it, with a port of the
Anti-Grain Geometry stroker and rasteriser ragg uses (the same algorithm
and integer arithmetic, including the clipping to the panel and ragg's
snapping of an unstroked square to whole pixels); only the compositing
differs (ragg rounds to 8 bits after every pass, the image once).
Measured against
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
on ragg at 72, 150 and 300 dpi, inside the panel: isolated points of
every shape, with and without alpha, fill and stroke, at two panel
offsets, differ by at most 2 levels; mapped shape, fill and stroke on
3000 points by at most 3, with identical legends; 1e6 points of shape 21
with `alpha = 0.2` by at most 5 (mean 0.4). Points cut by the panel's
edge differ more there: ragg lets them show up to about two pixels
outside the panel, the image stops at the panel's partly covered edge
pixels. Measured with points of size 3 centred on the edges at 72 and
150 dpi: up to 59 levels in the partly covered edge row or column and up
to 131 in the two pixels outside it; nothing differs further out. A
shape scale maps levels to its values as usual (6 at most for the
default palette); a missing shape, size or colour removes the point, as
in
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
(also when it has a fill), a missing stroke draws no border. A mapped
stroke has no scale and is used as it is, as in
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html).

On a non-linear coord
([`coord_transform()`](https://ggplot2.tidyverse.org/reference/coord_transform.html),
[`coord_polar()`](https://ggplot2.tidyverse.org/reference/coord_radial.html),
[`coord_radial()`](https://ggplot2.tidyverse.org/reference/coord_radial.html))
the rows' positions go through the coord's
[`transform()`](https://rdrr.io/r/base/transform.html) when the panel is
drawn, and the points (or the summary per pixel of a numeric colour) are
drawn at those device positions, as
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
draws them.

Positions outside the position scales' limits go through the scale's
`oob` (censored rows are dropped, as
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
drops them), infinite positions are drawn on the panel edge, missing
positions are dropped (without ggplot2's "Removed rows" warning).

## When geom_point() draws it instead

These cases are drawn by
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
itself (the full data, the same picture and speed), with a message
saying why:

- a set shape that R draws as text (a character other than `"."` and the
  shape names), or a negative or missing size or stroke;

- a mapped `size`, `alpha` or `fill` that is neither numeric nor
  discrete (e.g. dates), a mapped `stroke` that is not numeric (a
  numeric `shape` stops in ggplot2, as without ggfast);

- a colour mapping that is neither numeric nor discrete (e.g. dates);

- more than 64 colour levels with size or alpha set, more than 64 levels
  of a mapped shape or fill;

- counts on a non-linear coord with `bins` other than `"panel"`;

- a panel whose shape from the theme or a shape scale is drawn as text
  (decided when the panel is drawn).

The layer keeps the rows of its two most recent builds for drawing; an
older built plot is drawn without the layer (with a message).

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
