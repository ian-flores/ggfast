# Line layer that keeps each pixel column's extremes

A drop-in for
[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
that draws a line from a few rows per pixel: per group, panel and x
bucket (4 per pixel by default) it keeps the first, last, lowest and
highest row (M4 decimation), so the picture is close to
[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html)'s
but not identical (see "Not pixel-identical to geom_line()"). A noisy
line, one whose rows go up and down many times within a pixel column, is
drawn as one image per panel instead, stroked from every row the way
ragg strokes a polyline; on ragg that image has the same pixels as
[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
(see "Raster mode").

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

  Number of x buckets (overrides `multiplier`).

- multiplier:

  Buckets per device pixel when `n_bins` is `NULL`.

- raster:

  `NA` (default) draws a noisy line as an image (see "Raster mode"),
  `TRUE` always when supported, `FALSE` never (the M4 rows are drawn).
  The default comes from the option `ggfast.raster` (`NA` when it is not
  set), so `options(ggfast.raster = FALSE)` gives the M4 rows for the
  session;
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

The reduction runs in Rust before ggplot2 trains scales or maps
positions: the layer evaluates the x, y, grouping and facet variables on
the raw data and keeps only the selected rows; every other column flows
through ggplot2 unchanged.

Details and limits:

- Groups follow ggplot2's rule: every discrete mapped aesthetic plus
  `group`, crossed with the facet variables. Continuous aesthetics (e.g.
  `colour = y`) do not split groups; their values come from the retained
  rows, so colour along a line is sampled at the kept points.

- x need not be sorted (a sort permutation is computed in Rust when any
  group is unsorted).

- Non-finite x rows are all passed through, so ggplot2 removes NA x with
  its usual "Removed n rows" warning and draws Inf x at the panel edge.

- Non-finite y: each run of one kind (NA/NaN, +Inf, -Inf) keeps its
  first and last row. NA therefore breaks the line and Inf runs are
  drawn along the panel edge, as with
  [`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html);
  an NA inside an Inf run still breaks it.

- Buckets are equal-width in the position scale's transformed space
  (e.g. log10 for a log10 x scale), over the coord limits if set, else
  scale limits if set, else the data range. With free facet scales along
  the line's axis each panel is bucketed over its own range.

- `orientation = "y"` buckets along y and keeps x extremes. With
  [`coord_flip()`](https://ggplot2.tidyverse.org/reference/coord_flip.html)
  (or orientation "y") the bucket count is based on the device height
  instead of its width.

- Non-linear coords
  ([`coord_polar()`](https://ggplot2.tidyverse.org/reference/coord_radial.html),
  [`coord_transform()`](https://ggplot2.tidyverse.org/reference/coord_transform.html),
  ...): the full data is drawn (correct, but no faster), with a message
  once per session.

- `n_bins` defaults to the device size in pixels along the line's axis
  times `multiplier` (2000 px if no device is open). Data with at most
  `4 * n_bins` rows (16 per pixel by default) is drawn as it is.

- If ggplot2's internals differ from what ggfast relies on (checked once
  per session), the layer falls back to `geom_line(stat = "m4")`, which
  draws the same picture more slowly, with one warning per session.

## Raster mode

With `raster = NA` (the default) a line is drawn as an image when the
layer reduces it (more than `4 * n_bins` rows) and it is noisy: per
group, rows sorted along the line, the sum of the vertical steps between
consecutive rows (its vertical travel) exceeds that of its M4 rows by
more than 0.05 device pixels per pixel column. A smooth line travels
between its bucket extremes only, so its excess is zero and it keeps its
M4 rows, which draw nearly the same picture (below); a random walk of
1e6 rows on a 1600 px wide device has an excess of about 400 px. Even
noise of 0.003 px per row adds up over the hundreds of rows in a pixel
column, and the M4 picture then differs visibly (measured mean
difference over ink pixels 17 of 255). `raster = TRUE` always draws the
image (when supported), `raster = FALSE` never.

The image is drawn when the panel is drawn, at the device's resolution:
every row of each group, sorted as
[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
sorts them (by x, or by y with `orientation = "y"`; ties in data order),
split at missing values, stroked as ragg strokes a polyline (the same
outline, round joins and caps, and coverage arithmetic) and clipped to
the panel as ragg clips it. ggplot2 gets a few rows (one per group and
two per panel) for the scales and the legend, and gives the same
"Removed n rows" warning as for
[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html).
It needs what the raster mode of
[`geom_path_fast()`](https://ian-flores.github.io/ggfast/reference/geom_path_fast.md)
needs: a solid linetype, round joins, no arrow, the identity position,
`colour`, `alpha` and `linewidth` constant within each group, and a
coord that clips to the panel; otherwise the M4 rows are drawn, with a
message. With ragg the image has the same pixels as
[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
for a line of one opaque colour, except that a pixel covered exactly
half by black ink is one level off in red; where groups of different
colours, or with `alpha` below 1, overlap, the colours are composited in
floating point rather than in 8 bits per group (within 3 levels). Other
devices draw lines with their own anti-aliasing, so there the image is
close to, not the same as,
[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html);
on vector devices (pdf, svg) the line is an image.

Measured on 1600 x 1000 ragg PNGs at 72 and 144 dpi and two panel
offsets (file `line_dense_*.csv` in the benchmark results): for a random
walk of 1e6 and 1e7 rows, at most 0.002 percent of the pixels differed
from
[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html),
by one level; the M4 rows differed in 0.5 to 1.6 percent of the pixels,
by up to 249 levels. The image strokes every row, so it is slower than
the M4 rows: 0.96 s against 0.26 s at 1e7 rows
([`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html):
14.6 s), 0.25 s against 0.15 s at 1e6 (1.4 s). A smooth line keeps its
M4 rows; checking whether it is noisy costs a pass over the rows (0.24 s
against 0.22 s at 1e7). Unsorted x costs a sort: 2.6 s at 1e7 shuffled
rows.

## Not pixel-identical to geom_line()

This section is about the M4 rows (`raster = FALSE`, or a smooth line).
What is guaranteed: per group and x bucket, the rows holding the first,
last, minimum-y and maximum-y values are kept, so every group's x and y
ranges and every bucket's extremes are exact.

What is not: the rendered image. M4's pixel-exactness argument assumes
aliased 1-pixel lines. ggplot2 draws anti-aliased strokes about 1 px
wide (default `linewidth`), and the ink in one pixel column also comes
from strokes of points near the neighbouring columns' edges and from the
coverage accumulated by hundreds of overlapping segments; M4 drops those
points. The decimated line is therefore slightly thinner and lighter in
dense, noisy stretches, which is why `raster = NA` draws noisy lines as
an image. On a smooth line (a sine wave of 1e6 or 1e7 rows) 0.16 percent
of the pixels differed from
[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html),
by at most 2 levels.

Measured on a 1e6-point random walk drawn to a 1600 x 1000 ragg PNG with
the default linewidth (file `visual_m4.csv` in the benchmark results).
"Within 1 px" is the share of pixel columns (as a fraction) whose top
and bottom ink rows match the full render within 1 px; MAD is the mean
absolute grayscale difference (0-255) over ink pixels:

|             |            |             |           |
|-------------|------------|-------------|-----------|
| multiplier  | rows drawn | within 1 px | MAD (ink) |
| 1           | 7782       | 0.42        | 41.9      |
| 2           | 15395      | 0.53        | 29.7      |
| 4 (default) | 30306      | 0.61        | 21.5      |

These were measured with `raster = FALSE`. Bucket alignment to pixel
columns does not change them; only many more buckets do (multiplier 64:
0.94 within 1 px, 400k rows). Raise `multiplier` (or set `n_bins`) to
trade speed for fidelity, or keep the default `raster = NA`, which draws
such a line as an image.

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


# The random walk is noisy within each pixel column, so it was drawn as
# an image; a smooth line is drawn from its M4 rows
p <- ggplot(walk, aes(x, y)) + geom_line_fast()
p

p@layers[[1]]$last_reduction$mode
#> [1] "raster"

# The M4 rows only, with more buckets per pixel: closer to geom_line()
ggplot(walk, aes(x, y)) +
  geom_line_fast(raster = FALSE, multiplier = 16)
```
