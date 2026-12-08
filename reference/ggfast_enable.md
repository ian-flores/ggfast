# Use ggfast for every big line and scatter plot, without changing any code

`ggfast_enable()` makes plain
[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
and
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
layers draw through
[`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
and
[`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
when their data is big, for the rest of the session. Your own code and
every package that builds plots with ggplot2 get the fast layers without
being edited. `ggfast_disable()` turns it off.

## Usage

``` r
ggfast_enable(
  lines = TRUE,
  points = TRUE,
  line_rows = 1e+05,
  point_rows = 1e+05,
  quiet = FALSE
)

ggfast_disable()

ggfast_enabled(layer = c("any", "lines", "points"))
```

## Arguments

- lines, points:

  Switch
  [`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
  and
  [`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
  layers.

- line_rows, point_rows:

  Use the fast path only for layers with more rows than this.

- quiet:

  If `FALSE` (the default), say what was switched.

- layer:

  Which switch to report: `"any"`, `"lines"` or `"points"`.

## Value

`ggfast_enable()` and `ggfast_disable()` return, invisibly, the names of
the layer functions switched on or off. `ggfast_enabled()` returns
`TRUE` or `FALSE`.

## Details

A layer is switched when it is added to a plot with `+` while the switch
is on, and only if it is plain:

- its geom is exactly `GeomLine` or `GeomPoint` (not
  [`geom_path()`](https://ggplot2.tidyverse.org/reference/geom_path.html),
  [`geom_step()`](https://ggplot2.tidyverse.org/reference/geom_path.html),
  [`geom_jitter()`](https://ggplot2.tidyverse.org/reference/geom_jitter.html)
  or another package's geom), with the identity stat and identity
  position;

- x and y are continuous and the coord is linear
  ([`coord_cartesian()`](https://ggplot2.tidyverse.org/reference/coord_cartesian.html),
  [`coord_flip()`](https://ggplot2.tidyverse.org/reference/coord_flip.html),
  [`coord_fixed()`](https://ggplot2.tidyverse.org/reference/coord_fixed.html));

- for points, nothing is set (as in `geom_point(size = 2)`) and the only
  mapped aesthetics are x, y, `group` and a discrete `colour` with at
  most 64 levels.

Whether a switched layer then uses the fast path is decided each time
the plot is built: only if the switch is still on and the layer has more
than `line_rows` (lines) or `point_rows` (points) rows. Otherwise it is
drawn exactly as ggplot2 draws it. Everything else is left alone.

The two switches change the picture by different amounts. The line swap
keeps every bucket's extremes, so the line looks nearly the same (see
"Not pixel-identical to geom_line()" in
[`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)).
The point swap draws counts per pixel instead of points: one raster per
panel with a "count" legend. Turn either off with `lines = FALSE` or
`points = FALSE`.

The default thresholds come from the benchmarks (1600 x 1000 ragg PNG):
at 1e5 rows
[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
takes 0.22 s against 0.11 s for
[`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md),
and
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
0.51 s against 0.25 s for
[`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md);
below that the time saved is small and the plain layers show the data
exactly.

## How it works and what is not covered

`ggfast_enable()` registers a method of ggplot2's
[`update_ggplot()`](https://ggplot2.tidyverse.org/reference/update_ggplot.html)
generic, the function `+` calls to add an object to a plot, for ggplot2
layers. The method wraps a plain line or point layer and hands it on to
ggplot2's own method. No function of ggplot2 is replaced.
`ggfast_disable()` removes the method again, and so does unloading
ggfast.

Not covered: layers that were added to a plot before `ggfast_enable()`
ran, and plots whose layer list is assembled without `+`.

A plot made while the switch was on can be drawn after
`ggfast_disable()`: it is then drawn as ggplot2 draws it. A plot made
while the switch was off is never switched.

The switch lasts until `ggfast_disable()` or the end of the session. To
have it on in every session, add `ggfast::ggfast_enable(quiet = TRUE)`
to your `.Rprofile`.

## Examples

``` r
library(ggplot2)
set.seed(1)
n <- 5e4
walk <- data.frame(x = seq_len(n), y = cumsum(rnorm(n)))

# Lower thresholds than the defaults, to keep the example small
ggfast_enable(line_rows = 1e4, point_rows = 1e4)
#> ggfast is on for: geom_line() above 10,000 rows, geom_point() above 10,000 rows. Turn it off with ggfast_disable().
ggfast_enabled()
#> [1] TRUE

# Drawn by geom_line_fast()
ggplot(walk, aes(x, y)) +
  geom_line()


# Drawn by geom_point_fast(): counts per pixel
ggplot(walk, aes(x, y)) +
  geom_point()


# Not plain (size is set): drawn by geom_point()
ggplot(walk[1:2000, ], aes(x, y)) +
  geom_point(size = 0.5)


ggfast_disable()
```
