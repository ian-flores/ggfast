# Getting started with ggfast

`ggfast` has a fast layer for each of ggplot2’s line-like layers and for
scatter plots:
[`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md),
[`geom_step_fast()`](https://ian-flores.github.io/ggfast/reference/geom_step_fast.md),
[`geom_area_fast()`](https://ian-flores.github.io/ggfast/reference/geom_area_fast.md),
[`geom_ribbon_fast()`](https://ian-flores.github.io/ggfast/reference/geom_ribbon_fast.md),
[`geom_path_fast()`](https://ian-flores.github.io/ggfast/reference/geom_path_fast.md)
and
[`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md).
You use them in place of the ggplot2 layer of the same name without
`_fast`. Before ggplot2 does any work, they cut the data down to what
the plot can show at the size it is drawn. Three more,
[`geom_histogram_fast()`](https://ian-flores.github.io/ggfast/reference/geom_histogram_fast.md),
[`geom_bin_2d_fast()`](https://ian-flores.github.io/ggfast/reference/geom_bin_2d_fast.md)
and
[`geom_hex_fast()`](https://ian-flores.github.io/ggfast/reference/geom_hex_fast.md),
draw exactly what their ggplot2 counterparts draw and only count faster.
This vignette shows them on a million rows, so that it builds quickly.
The benchmarks on the [package
website](https://ian-flores.github.io/ggfast/) go up to 100 million.

``` r

library(ggplot2)
library(ggfast)
```

## Lines

A random walk with a million steps:

``` r

set.seed(1)
n <- 1e6
walk <- data.frame(x = seq_len(n), y = cumsum(rnorm(n)))

p <- ggplot(walk, aes(x, y)) +
  geom_line_fast()
p
```

![](ggfast_files/figure-html/line-1.png)

ggplot2 only sees a small part of the million rows:

``` r

nrow(layer_data(p))
#> [1] 20691
```

For each of a few buckets per pixel along the x axis,
[`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
keeps the first, last, lowest and highest row of the line. That is
enough to draw the same outline, peaks and all.

Lines are grouped the way ggplot2 groups them, so a discrete `colour`
gives one reduced line per level:

``` r

walks <- data.frame(
  x = rep(seq_len(n), 3),
  y = c(cumsum(rnorm(n)), cumsum(rnorm(n)), cumsum(rnorm(n))),
  series = rep(c("a", "b", "c"), each = n)
)

ggplot(walks, aes(x, y, colour = series)) +
  geom_line_fast()
```

![](ggfast_files/figure-html/lines-1.png)

### `multiplier`

The number of buckets is the device width in pixels times `multiplier`,
which is 4 by default. The reduced line is not pixel-identical to
[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html):
where the line is dense and noisy, it comes out slightly thinner and
lighter. A larger `multiplier` keeps more rows and gets closer, at some
cost in speed:

``` r

ggplot(walk, aes(x, y)) +
  geom_line_fast(multiplier = 16)
```

Use
[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
when the picture has to match it exactly.

## Steps, areas, ribbons and paths

[`geom_step_fast()`](https://ian-flores.github.io/ggfast/reference/geom_step_fast.md)
keeps the same rows as
[`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md).
For a step those rows are exactly what each bucket needs: its lowest and
highest value, the value the step carries in from the left and the one
it carries out, so the reduced step covers the same span in every
bucket:

``` r

ggplot(walk, aes(x, y)) +
  geom_step_fast()
```

![](ggfast_files/figure-html/step-1.png)

[`geom_ribbon_fast()`](https://ian-flores.github.io/ggfast/reference/geom_ribbon_fast.md)
keeps, per bucket, the first and last row and the rows with the lowest
and highest `ymin` and `ymax`, so the filled band spans the same range
in every bucket and both edges keep their peaks:

``` r

walk$lo <- walk$y - 20 - abs(cumsum(rnorm(n, sd = 0.3)))
walk$hi <- walk$y + 20
ggplot(walk, aes(x, ymin = lo, ymax = hi)) +
  geom_ribbon_fast(alpha = 0.5) +
  geom_line_fast(aes(y = y))
```

![](ggfast_files/figure-html/ribbon-1.png)

[`geom_area_fast()`](https://ian-flores.github.io/ggfast/reference/geom_area_fast.md)
works the same way for one area. A stacked area is reduced too, as long
as every group has the same x values, as in a table of several series
over one time axis. The layer then keeps the same x positions for every
group, chosen so that every boundary between the bands keeps its peaks:

``` r

walks$y <- abs(walks$y)
ggplot(walks, aes(x, y, fill = series)) +
  geom_area_fast()
```

![](ggfast_files/figure-html/stack-1.png)

When the groups have different x values, ggplot2 interpolates them
before stacking, and a stack reduced group by group would come out
different. Then, and in the other cases listed in
[`?geom_area_fast`](https://ian-flores.github.io/ggfast/reference/geom_area_fast.md),
the layer draws the full data, as
[`geom_area()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html)
does, and says why in a message.

[`geom_path_fast()`](https://ian-flores.github.io/ggfast/reference/geom_path_fast.md)
connects rows in data order, so x buckets do not apply. It keeps a row
whenever the path has moved more than a quarter of a pixel from the last
row it kept, which keeps every point of the drawn path within 0.35
pixels of the full one:

``` r

s <- seq(0, 6 * pi, length.out = n)
spiral <- data.frame(x = sin(s) * (1 + s / 20), y = cos(1.5 * s) * (1 + s / 30))
p <- ggplot(spiral, aes(x, y)) +
  geom_path_fast()
p
```

![](ggfast_files/figure-html/path-1.png)

``` r

nrow(layer_data(p))
#> [1] 31679
```

A path gains most when it is sampled finely, with many rows per pixel of
its length. A path whose rows are a pixel or more apart, like a long
random walk in two dimensions, keeps nearly every row.

## Scatter plots

A million points in three overlapping clusters:

``` r

k <- sample(3, n, replace = TRUE)
pts <- data.frame(
  x = rnorm(n, c(0, 3, 1)[k], c(1, 0.6, 0.4)[k]),
  y = rnorm(n, c(0, 2, -2)[k], c(1, 0.6, 0.4)[k]),
  cluster = factor(c("a", "b", "c")[k])
)
```

With
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html),
the points pile on top of each other and the plot is a solid blob. You
can see where the data is, but not where most of it is:

``` r

ggplot(pts, aes(x, y)) +
  geom_point()
```

![A scatter plot of a million points with geom_point(). The three
clusters merge into one solid shape and their density is not
visible.](ggfast_files/figure-html/overplot-1.png)

[`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
counts the points that fall in each pixel and colours the pixel by its
count. The legend shows the counts:

``` r

ggplot(pts, aes(x, y)) +
  geom_point_fast()
```

![The same million points with geom_point_fast(). Each pixel is coloured
by how many points fall in it, so the three clusters and their dense
centres are visible, with a count
legend.](ggfast_files/figure-html/fast-1.png)

The counts are a normal `fill` scale, so any `scale_fill_*()` works. A
log scale helps when a few pixels hold most of the points:

``` r

ggplot(pts, aes(x, y)) +
  geom_point_fast() +
  scale_fill_gradientn(
    colours = c("#eadbbd", "#d4a03c", "#bf5a36", "#5a2a1c"),
    transform = "log10"
  )
```

![](ggfast_files/figure-html/fast-log-1.png)

## Colour

Map `colour` to a discrete variable and each pixel takes the mix of its
groups’ colours, weighted by how many points of each it holds. The
colour legend works as usual, and a second legend, `count`, shows how
pixel opacity follows the number of points:

``` r

ggplot(pts, aes(x, y, colour = cluster)) +
  geom_point_fast()
```

![](ggfast_files/figure-html/colour-1.png)

The colours come from your discrete colour scale, so
[`scale_colour_manual()`](https://ggplot2.tidyverse.org/reference/scale_manual.html)
and the like work. The opacity scale is log10 from 0.3 to 1 unless you
add your own:

``` r

ggplot(pts, aes(x, y, colour = cluster)) +
  geom_point_fast() +
  scale_alpha_continuous(range = c(0.1, 1), transform = "sqrt")
```

Up to 64 colour levels are supported.

## Continuous colour

Map `colour` to a numeric variable and each pixel shows the mean of that
variable over the points in it, through your colour scale. The colourbar
is the one
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
would draw:

``` r

pts$xy <- (pts$x - 1) * pts$y
ggplot(pts, aes(x, y, colour = xy)) +
  geom_point_fast()
```

![The million points coloured by the product of x and y. Each pixel
shows the mean of that product over its points, with a
colourbar.](ggfast_files/figure-html/colour-continuous-1.png)

This is not the picture
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
gives. There, many points share a pixel and the one drawn last covers
the rest, so the colour you see depends on the order of the rows. The
mean uses every point and does not change when the rows are shuffled.
`colour_fun = "min"`, `"max"` or `"last"` show the other summaries;
`"last"` is the overplotting picture. Summaries are taken on the scale’s
transformed values (on a log scale, the mean of the logs), missing
values are left out of them, and a pixel holding only missing values
gets the scale’s `na.value`. Each point counts in the one pixel holding
its position, so the image is finer than
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)’s
discs.

## Size and alpha

Set `size`, `alpha`, `shape` or `stroke` and the layer draws the points
themselves, as ragg would, but in one pass in Rust:

``` r

ggplot(pts, aes(x, y)) +
  geom_point_fast(size = 0.5, alpha = 0.05)
```

![The million points drawn as small translucent dots. Dense centres
become dark, single points stay faint, as with geom_point(alpha =
0.05).](ggfast_files/figure-html/size-alpha-1.png)

Points are composited in the order of the rows, so with a discrete
colour the groups overlap as they do with
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html):

``` r

ggplot(pts[1:20000, ], aes(x, y, colour = cluster)) +
  geom_point_fast(size = 2, alpha = 0.3)
```

![](ggfast_files/figure-html/size-alpha-colour-1.png)

Mapped `size` and `alpha` work too, and so does a numeric colour with
`size` or `alpha` set: each point is drawn in its own colour, size and
alpha, as
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
draws it, and the legends are those of
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html):

``` r

ggplot(pts[1:20000, ], aes(x, y, colour = x * y, size = abs(y))) +
  geom_point_fast(alpha = 0.3)
```

![](ggfast_files/figure-html/size-mapped-1.png)

Against
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
drawn by ragg, no pixel inside the panel differed by more than 14 of 255
levels in the tests. Shapes 16, 19 (the default), 20 and `"."` are drawn
this way. Mapped `shape`, `stroke` or `fill` and other shapes are drawn
by
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
itself, with a message saying so.

## Facets

Both layers work per panel, with fixed or free scales:

``` r

ggplot(pts, aes(x, y)) +
  geom_point_fast() +
  facet_wrap(~cluster)
```

![](ggfast_files/figure-html/facets-1.png)

## Bins

By default (`bins = "panel"`)
[`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
measures each panel at the size it will be drawn, legends and facet
strips included, and uses one bin per pixel. You can also give the grid
size yourself. A coarse grid shows the bins:

``` r

ggplot(pts, aes(x, y)) +
  geom_point_fast(bins = c(60, 40))
```

![](ggfast_files/figure-html/bins-1.png)

`bins = "estimate"` skips the measurement and guesses the panel size
from the device size. It saves a few tens of milliseconds per plot, but
the grid may not line up with the pixels exactly.

## Histograms, 2D bins and hexagons

[`geom_histogram_fast()`](https://ian-flores.github.io/ggfast/reference/geom_histogram_fast.md),
[`geom_bin_2d_fast()`](https://ian-flores.github.io/ggfast/reference/geom_bin_2d_fast.md)
and
[`geom_hex_fast()`](https://ian-flores.github.io/ggfast/reference/geom_hex_fast.md)
do not change the picture at all: their layer data is the same as that
of
[`geom_histogram()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html),
[`geom_bin_2d()`](https://ggplot2.tidyverse.org/reference/geom_bin_2d.html)
and
[`geom_hex()`](https://ggplot2.tidyverse.org/reference/geom_hex.html)
with the same arguments. They compute the bins with the same arithmetic
as ggplot2 and count the rows in Rust, and they hand ggplot2 only a few
rows per group and panel instead of every row:

``` r

ggplot(pts, aes(x, fill = cluster)) +
  geom_histogram_fast(binwidth = 0.1, boundary = 0)
```

![A histogram of the x values of the million points, stacked by cluster
in three colours.](ggfast_files/figure-html/hist-1.png)

``` r

p <- ggplot(pts, aes(x, fill = cluster)) + geom_histogram(binwidth = 0.1, boundary = 0)
q <- ggplot(pts, aes(x, fill = cluster)) + geom_histogram_fast(binwidth = 0.1, boundary = 0)
identical(layer_data(p), layer_data(q))
#> [1] TRUE
```

[`geom_freqpoly_fast()`](https://ian-flores.github.io/ggfast/reference/geom_freqpoly_fast.md)
bins the same way and draws the counts as lines, as
[`geom_freqpoly()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html)
does.

The two-dimensional layers work the same way.
[`geom_hex_fast()`](https://ian-flores.github.io/ggfast/reference/geom_hex_fast.md)
gives the hexagons the hexbin package would compute for
[`geom_hex()`](https://ggplot2.tidyverse.org/reference/geom_hex.html),
without needing hexbin:

``` r

ggplot(pts, aes(x, y)) +
  geom_hex_fast(bins = 60)
```

![The million points binned into hexagons, coloured by count: three
dense centres on a light
background.](ggfast_files/figure-html/hex-1.png)

Weights, groups, positions, facets, transformed scales and date axes
work as in ggplot2. Two things are worth knowing. Sums of non-integer
weights are added in a different order than ggplot2 adds them, so they
can differ in the last digits; counts and integer weights are exact. And
with function-valued `bins`, `binwidth` or `breaks`, or scale limits
such as [`xlim()`](https://ggplot2.tidyverse.org/reference/lims.html),
the layer lets ggplot2 process every row and only counts in Rust, which
is still exact but gains less. The help pages list these cases.

## Everywhere at once: `ggfast_enable()`

[`ggfast_enable()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
switches plain
[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html),
[`geom_step()`](https://ggplot2.tidyverse.org/reference/geom_path.html),
[`geom_area()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html),
[`geom_ribbon()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html),
[`geom_path()`](https://ggplot2.tidyverse.org/reference/geom_path.html),
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html),
[`geom_histogram()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html),
[`geom_freqpoly()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html),
[`geom_bin_2d()`](https://ggplot2.tidyverse.org/reference/geom_bin_2d.html)
and
[`geom_hex()`](https://ggplot2.tidyverse.org/reference/geom_hex.html)
layers to the fast layers when they have more than 100,000 rows, for the
rest of the session. Code that calls them, yours or a package’s, then
needs no changes:

``` r

ggfast_enable()
#> ggfast is on for: geom_line(), geom_step(), geom_area(), geom_ribbon(), geom_path() above 100,000 rows, geom_point() above 100,000 rows, geom_histogram(), geom_freqpoly(), geom_bin_2d(), geom_hex() above 100,000 rows. Turn it off with ggfast_disable().
ggplot(walk, aes(x, y)) + geom_line()                     # geom_line_fast()
```

![The million-point random walk and the three clusters, drawn with
geom_line() and geom_point() while ggfast_enable() is on: they look like
the geom_line_fast() and geom_point_fast() plots
above.](ggfast_files/figure-html/enable-1.png)

``` r

ggplot(pts, aes(x, y, colour = cluster)) + geom_point()   # geom_point_fast()
```

![The million-point random walk and the three clusters, drawn with
geom_line() and geom_point() while ggfast_enable() is on: they look like
the geom_line_fast() and geom_point_fast() plots
above.](ggfast_files/figure-html/enable-2.png)

``` r

ggfast_disable()
```

Only plain layers are switched: one of those geoms with its default stat
and the identity position
([`geom_area()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html)
keeps
[`stat_align()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html)
and
[`position_stack()`](https://ggplot2.tidyverse.org/reference/position_stack.html)),
continuous positions and a linear coord. For points, nothing may be set
(`geom_point(size = 2)` is left alone) and the only mapped aesthetics
may be x, y, `group` and a discrete `colour`. Everything else is drawn
by ggplot2 as usual, and so is every layer at or below the threshold,
and every stacked area that cannot be reduced exactly.
[`geom_histogram()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html),
[`geom_freqpoly()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html),
[`geom_bin_2d()`](https://ggplot2.tidyverse.org/reference/geom_bin_2d.html)
and
[`geom_hex()`](https://ggplot2.tidyverse.org/reference/geom_hex.html)
(and
[`stat_bin()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html),
[`stat_bin_2d()`](https://ggplot2.tidyverse.org/reference/geom_bin_2d.html)
and
[`stat_bin_hex()`](https://ggplot2.tidyverse.org/reference/geom_hex.html)
with their default geoms, and
[`stat_bin()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html)
drawn as lines, steps, areas or points) are switched with any arguments,
position and coord, since the fast versions give the same output;
[`geom_hex()`](https://ggplot2.tidyverse.org/reference/geom_hex.html)
only when hexbin is installed.

The line-family swaps barely change the picture; the point swap draws
counts instead of points; the binned swaps do not change it. Switch each
family on or off with `lines`, `steps`, `areas` (areas and ribbons),
`paths`, `points` and `bins`, e.g. `ggfast_enable(points = FALSE)`;
`steps`, `areas` and `paths` follow `lines` unless given. Set the
thresholds with `line_rows` (the whole line family), `point_rows` and
`bin_rows`. To have the switch on in every session, add
`ggfast::ggfast_enable(quiet = TRUE)` to your `.Rprofile`.

[`ggfast_enable()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
does not replace any ggplot2 function. It registers a method of
ggplot2’s
[`update_ggplot()`](https://ggplot2.tidyverse.org/reference/update_ggplot.html),
which `+` calls to add a layer to a plot, and
[`ggfast_disable()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
removes it. Layers added before
[`ggfast_enable()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
ran are not switched.

## Threads

The counting and sorting code runs on several threads.
[`ggfast_threads()`](https://ian-flores.github.io/ggfast/reference/ggfast_threads.md)
reports or sets how many:

``` r

ggfast_threads()    # current number
ggfast_threads(4)   # use 4 threads
ggfast_threads(0)   # use all cores
```

You can also set the option `ggfast.threads` in your `.Rprofile`.

## Learn more

The [package website](https://ian-flores.github.io/ggfast/) has two more
articles: Benchmarks, with timings from 100,000 to 100 million rows, and
How it works, on the reductions, the count image and the limits. The
help page of each layer
([`?geom_line_fast`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md),
[`?geom_area_fast`](https://ian-flores.github.io/ggfast/reference/geom_area_fast.md),
…) lists every argument and edge case, and what was measured against the
ggplot2 layer it replaces.
