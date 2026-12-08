# 2D density contours with the kernel sums in Rust

Drop-ins for
[`geom_density_2d()`](https://ggplot2.tidyverse.org/reference/geom_density_2d.html)
and
[`geom_density_2d_filled()`](https://ggplot2.tidyverse.org/reference/geom_density_2d.html):
the same contour lines and bands, computed faster on large data.
[`stat_density_2d()`](https://ggplot2.tidyverse.org/reference/geom_density_2d.html)
evaluates [`MASS::kde2d()`](https://rdrr.io/pkg/MASS/man/kde2d.html),
the exact Gaussian product kernel of every row at every point of an `n`
x `n` grid (no binning), and draws contours of that grid with ggplot2's
contour code. These layers compute the same kernel sums in Rust, in
parallel, without the two `n` x rows matrices kde2d allocates (at 1e7
rows those take 16 GB), and hand the grid to ggplot2's own contour code,
so `bins`, `binwidth`, `breaks`, `contour_var` and `contour = FALSE`
behave as in the stock layers. As the binned layers do, they replace the
data ggplot2 processes with a few rows per group and panel. The
bandwidth follows ggplot2
([`MASS::bandwidth.nrd()`](https://rdrr.io/pkg/MASS/man/bandwidth.nrd.html)
per axis, times `adjust`, unless `h` is given).

## Usage

``` r
geom_density_2d_fast(
  mapping = NULL,
  data = NULL,
  stat = "density_2d",
  position = "identity",
  ...,
  contour_var = "density",
  lineend = "butt",
  linejoin = "round",
  linemitre = 10,
  na.rm = FALSE,
  show.legend = NA,
  inherit.aes = TRUE
)

geom_density_2d_filled_fast(
  mapping = NULL,
  data = NULL,
  stat = "density_2d_filled",
  position = "identity",
  ...,
  contour_var = "density",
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

  The statistical transformation. Only the default is computed by
  `ggfast`; with any other stat the layer is ggplot2's, with a message.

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

  Arguments passed on to
  [`geom_contour`](https://ggplot2.tidyverse.org/reference/geom_contour.html)

  `binwidth`

  :   The width of the contour bins. Overridden by `bins`.

  `bins`

  :   Number of contour bins. Overridden by `breaks`.

  `breaks`

  :   One of:

      - Numeric vector to set the contour breaks

      - A function that takes the range of the data and binwidth as
        input and returns breaks as output. A function can be created
        from a formula (e.g. ~ fullseq(.x, .y)).

      Overrides `binwidth` and `bins`. By default, this is a vector of
      length ten with [`pretty()`](https://rdrr.io/r/base/pretty.html)
      breaks.

- contour_var:

  Character string identifying the variable to contour by. Can be one of
  `"density"`, `"ndensity"`, or `"count"`. See the section on computed
  variables for details.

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

## Same output as geom_density_2d(), to 1e-9

The density grid (with `contour = FALSE`) equals that of the stock layer
up to floating-point rounding: every numeric column within 1e-9 times
its largest absolute value (the differences measured are about 1e-14),
with groups, facets, `h`, `adjust`, `n` and transformed scales. The
contours are computed from that grid by ggplot2, so their coordinates
agree to the same order. A grid value that lies within rounding of a
contour level could, in principle, put a contour vertex on the other
side of the level than in the stock layer; with real data this is not
expected to occur.

The cases that are not reduced are those listed for
[`geom_density_fast()`](https://ian-flores.github.io/ggfast/reference/geom_density_fast.md);
groups with fewer than two rows, invalid `h`, `n` or `adjust` go to
ggplot2's own code. `MASS` must be installed, as for the stock layers.

## Examples

``` r
library(ggplot2)
set.seed(1)
n <- 1e5
d <- data.frame(x = rnorm(n), y = rnorm(n))
d$y <- d$y + d$x^2 / 2
ggplot(d, aes(x, y)) +
  geom_density_2d_fast()


ggplot(d, aes(x, y)) +
  geom_density_2d_filled_fast(bins = 6)
```
