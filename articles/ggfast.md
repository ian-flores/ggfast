# Getting started with ggfast

This guide starts from a plot that is slow in ggplot2, makes it fast,
and then walks through the layers family by family: lines, paths,
scatter plots and bins. It ends with the switch that makes existing code
fast and with how to tell when a layer could not reduce the data. The
examples use a million rows so that the guide builds quickly; the
[benchmarks](https://ian-flores.github.io/ggfast/articles/benchmarks.html)
go up to 100 million.

``` r

library(ggplot2)
library(ggfast)
```

## From slow to fast

A random walk with a million steps:

``` r

set.seed(1)
n <- 1e6
walk <- data.frame(x = seq_len(n), y = cumsum(rnorm(n)))
```

`ggplot(walk, aes(x, y)) + geom_line()` draws it in about a second; at
10 million rows it takes over ten. Most of that time goes into work for
each row: training the scales, mapping positions and drawing segments,
although the plot is only about a thousand pixels wide. Add `_fast` to
the layer:

``` r

p <- ggplot(walk, aes(x, y)) +
  geom_line_fast()
p
```

![A random walk of a million steps drawn with
geom_line_fast().](ggfast_files/figure-html/line-1.png)

ggplot2 only sees a small part of the rows:

``` r

nrow(layer_data(p))
#> [1] 3
```

[`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
splits the x axis into buckets, four per pixel of the device width, and
keeps four rows of the line in each: the first, the last, the lowest and
the highest. That keeps every peak and the line’s full range. For a
smooth line the picture is nearly that of
[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html).
Where the line is dense and noisy, the reduced one would come out
thinner and lighter, so such a line is drawn as an image of all its rows
instead, the way ragg draws it (`raster = FALSE` turns that off).
`multiplier` sets the buckets per pixel; more keep more rows and get
closer, at some cost in speed.

``` r

ggplot(walk, aes(x, y)) +
  geom_line_fast(raster = FALSE, multiplier = 16)
```

## Lines, steps, ribbons and areas

The other line-like layers work the same way. Lines are grouped as
ggplot2 groups them, so a discrete `colour` gives one reduced line per
level:

``` r

walks <- data.frame(
  x = rep(seq_len(n), 3),
  y = c(cumsum(rnorm(n)), cumsum(rnorm(n)), cumsum(rnorm(n))),
  series = rep(c("a", "b", "c"), each = n)
)
ggplot(walks, aes(x, y, colour = series)) +
  geom_line_fast()
```

![Three random walks of a million steps each, one colour per
series.](ggfast_files/figure-html/lines-1.png)

[`geom_step_fast()`](https://ian-flores.github.io/ggfast/reference/geom_step_fast.md)
keeps the same rows as
[`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md).
For a step they are exactly the rows each bucket needs, so the reduced
step covers the same values in every bucket:

``` r

ggplot(walk, aes(x, y)) +
  geom_step_fast()
```

![The random walk drawn as a step
function.](ggfast_files/figure-html/step-1.png)

[`geom_ribbon_fast()`](https://ian-flores.github.io/ggfast/reference/geom_ribbon_fast.md)
keeps the extremes of both edges, so the band spans the same range in
every bucket:

``` r

walk$lo <- walk$y - 20 - abs(cumsum(rnorm(n, sd = 0.3)))
walk$hi <- walk$y + 20
ggplot(walk, aes(x, ymin = lo, ymax = hi)) +
  geom_ribbon_fast(alpha = 0.5) +
  geom_line_fast(aes(y = y))
```

![A translucent band around the random walk, with the walk drawn as a
line inside it.](ggfast_files/figure-html/ribbon-1.png)

[`geom_area_fast()`](https://ian-flores.github.io/ggfast/reference/geom_area_fast.md)
reduces one area like a ribbon from 0. A stacked area is reduced when
every group has the same x values, as in a table of several series over
one time axis:

``` r

walks$y <- abs(walks$y)
ggplot(walks, aes(x, y, fill = series)) +
  geom_area_fast()
```

![Three series stacked as areas, one colour per
series.](ggfast_files/figure-html/stack-1.png)

When the groups have different x values, ggplot2 interpolates them
before stacking, and reducing each group first would change the stack.
The layer then draws the full data, as
[`geom_area()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html)
does, and says so in a message.

## Paths

[`geom_path_fast()`](https://ian-flores.github.io/ggfast/reference/geom_path_fast.md)
connects rows in data order, so x buckets do not apply. It keeps a row
each time the path has moved a quarter of a pixel from the last row it
kept, which keeps the drawn path within 0.35 pixels of the full one. A
finely sampled path shrinks a lot:

``` r

s <- seq(0, 6 * pi, length.out = n)
spiral <- data.frame(x = sin(s) * (1 + s / 20), y = cos(1.5 * s) * (1 + s / 30))
p <- ggplot(spiral, aes(x, y)) +
  geom_path_fast()
p
```

![A smooth spiral of a million rows drawn with
geom_path_fast().](ggfast_files/figure-html/path-1.png)

``` r

nrow(layer_data(p))
#> [1] 47106
```

A path whose rows are a pixel or more apart, like a random walk in two
dimensions, would keep nearly every row. The layer draws such a path as
one image per panel instead, stroked the way ragg strokes a line:

``` r

walk2 <- data.frame(x = cumsum(rnorm(n)), y = cumsum(rnorm(n)))
p <- ggplot(walk2, aes(x, y)) +
  geom_path_fast()
p
```

![A random walk in two dimensions of a million steps, drawn as an
image.](ggfast_files/figure-html/path-image-1.png)

``` r

p@layers[[1]]$last_reduction$mode
#> [1] "raster"
```

`raster = FALSE` draws the reduced rows instead, `raster = TRUE` always
draws an image.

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
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
the points pile on top of each other. You see where the data is, but not
where most of it is:

``` r

ggplot(pts, aes(x, y)) +
  geom_point()
```

![A scatter plot of a million points with geom_point(). The three
clusters merge into one solid shape and their density is not
visible.](ggfast_files/figure-html/overplot-1.png)

[`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
draws one image per panel with one cell per device pixel. What a cell
shows depends on what you map and set.

### Counts

With only x and y, each pixel is coloured by the number of points in it,
and the legend shows the counts:

``` r

ggplot(pts, aes(x, y)) +
  geom_point_fast()
```

![The same million points with geom_point_fast(). Each pixel is coloured
by how many points fall in it, so the three clusters and their dense
centres are visible, with a count
legend.](ggfast_files/figure-html/fast-1.png)

The counts are an ordinary `fill` scale. A log scale helps when a few
pixels hold most of the points:

``` r

ggplot(pts, aes(x, y)) +
  geom_point_fast() +
  scale_fill_gradientn(
    colours = c("#eadbbd", "#d4a03c", "#bf5a36", "#5a2a1c"),
    transform = "log10"
  )
```

![The count image on a log10 fill scale: the sparse outskirts of the
clusters become visible.](ggfast_files/figure-html/fast-log-1.png)

Map `colour` to a discrete variable and each pixel takes the mix of its
groups’ colours, weighted by how many points of each it holds. The
colour legend works as usual, and a second legend, `count`, shows how
the pixel’s opacity follows its number of points:

``` r

ggplot(pts, aes(x, y, colour = cluster)) +
  geom_point_fast()
```

![The three clusters in three colours, mixed where they overlap, with a
colour legend and a count
legend.](ggfast_files/figure-html/colour-1.png)

### A numeric colour

Map `colour` to a numeric variable and each pixel shows the mean of that
variable over its points, through your colour scale. The colourbar is
the one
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
gives. There, the point drawn last covers the others in its pixel, so
the colour you see depends on the order of the rows. The mean uses every
point and does not change when the rows are shuffled. `colour_fun`
chooses another summary: `"min"`, `"max"`, or `"last"`, which is the
overplotting picture.

### Size and alpha

Set `size` or `alpha` and the layer draws the points themselves, as ragg
would draw them, in one pass in Rust:

``` r

ggplot(pts, aes(x, y)) +
  geom_point_fast(size = 0.5, alpha = 0.05)
```

![The million points drawn as small translucent dots. Dense centres
become dark, single points stay faint, as with geom_point(alpha =
0.05).](ggfast_files/figure-html/size-alpha-1.png)

Points are composited in the order of the rows, so groups overlap as
they do with
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html).
Mapped `size` and `alpha` work too, and a numeric colour with them: each
point is drawn in its own colour, size and alpha, with
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)’s
legends:

``` r

ggplot(pts[1:20000, ], aes(x, y, colour = x * y, size = abs(y))) +
  geom_point_fast(alpha = 0.3)
```

![Twenty thousand translucent points whose size follows the absolute
value of y and whose colour follows the product of x and y, with a size
legend and a colourbar.](ggfast_files/figure-html/size-mapped-1.png)

### Facets and the pixel grid

Every mode works per panel, with fixed or free scales:

``` r

ggplot(pts, aes(x, y)) +
  geom_point_fast() +
  facet_wrap(~cluster)
```

![The count image split into three panels, one per
cluster.](ggfast_files/figure-html/facets-1.png)

To give each panel one cell per pixel, the layer measures the panel at
the size it will be drawn, legends and strips included. You can set the
grid yourself with `bins = c(w, h)`; a coarse grid shows the cells:

``` r

ggplot(pts, aes(x, y)) +
  geom_point_fast(bins = c(60, 40))
```

![The count image on a coarse grid of 60 by 40
cells.](ggfast_files/figure-html/bins-1.png)

## Histograms, 2D bins and hexagons

[`geom_histogram_fast()`](https://ian-flores.github.io/ggfast/reference/geom_histogram_fast.md),
[`geom_freqpoly_fast()`](https://ian-flores.github.io/ggfast/reference/geom_freqpoly_fast.md),
[`geom_bin_2d_fast()`](https://ian-flores.github.io/ggfast/reference/geom_bin_2d_fast.md)
and
[`geom_hex_fast()`](https://ian-flores.github.io/ggfast/reference/geom_hex_fast.md)
do not change the picture at all. They compute the bins with ggplot2’s
own arithmetic, count every row in Rust, and give the same layer data as
the ggplot2 layers:

``` r

ggplot(pts, aes(x, fill = cluster)) +
  geom_histogram_fast(binwidth = 0.1, boundary = 0)
```

![A histogram of the x values of the million points, stacked by cluster
in three colours.](ggfast_files/figure-html/hist-1.png)

``` r

p <- ggplot(pts, aes(x, fill = cluster)) +
  geom_histogram(binwidth = 0.1, boundary = 0)
q <- ggplot(pts, aes(x, fill = cluster)) +
  geom_histogram_fast(binwidth = 0.1, boundary = 0)
identical(layer_data(p), layer_data(q))
#> [1] TRUE
```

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
work as in ggplot2. Sums of non-integer weights can differ in the last
digits, because they are added in a different order.

## Densities

[`geom_density_fast()`](https://ian-flores.github.io/ggfast/reference/geom_density_fast.md),
[`geom_density_2d_fast()`](https://ian-flores.github.io/ggfast/reference/geom_density_2d_fast.md)
and
[`geom_density_2d_filled_fast()`](https://ian-flores.github.io/ggfast/reference/geom_density_2d_fast.md)
draw the same curves and contours as the ggplot2 layers. They run the
same steps as [`stats::density()`](https://rdrr.io/r/stats/density.html)
and [`MASS::kde2d()`](https://rdrr.io/pkg/MASS/man/kde2d.html) with the
passes over every row in Rust, so the layer data agrees to rounding
(within 1e-9 of each column’s largest value; the differences measured
are about 1e-14):

``` r

ggplot(pts, aes(x, colour = cluster)) +
  geom_density_fast()
```

![Density curves of the x values of the million points, one per
cluster.](ggfast_files/figure-html/density-1.png)

``` r

p <- ggplot(pts, aes(x, colour = cluster)) + geom_density()
q <- ggplot(pts, aes(x, colour = cluster)) + geom_density_fast()
all.equal(layer_data(p), layer_data(q), tolerance = 1e-9)
#> [1] TRUE
```

## Boxplots, violins and summaries

[`geom_boxplot_fast()`](https://ian-flores.github.io/ggfast/reference/geom_boxplot_fast.md),
[`geom_violin_fast()`](https://ian-flores.github.io/ggfast/reference/geom_violin_fast.md)
and
[`stat_summary_fast()`](https://ian-flores.github.io/ggfast/reference/stat_summary_fast.md)
also leave the picture as it is. They compute each group’s quantiles,
outliers, density or summary from every row in Rust, and ggplot2 draws
the result:

``` r

ggplot(pts, aes(cluster, y)) +
  geom_boxplot_fast()
```

![Boxplots of the y values of the million points for the three clusters,
with their outliers.](ggfast_files/figure-html/box-1.png)

The boxes are identical to
[`geom_boxplot()`](https://ggplot2.tidyverse.org/reference/geom_boxplot.html)’s.
[`stat_summary_fast()`](https://ian-flores.github.io/ggfast/reference/stat_summary_fast.md)
computes
[`mean_se()`](https://ggplot2.tidyverse.org/reference/mean_se.html) (the
default),
[`mean_sdl()`](https://ggplot2.tidyverse.org/reference/hmisc.html),
[`mean_cl_normal()`](https://ggplot2.tidyverse.org/reference/hmisc.html),
[`median_hilow()`](https://ggplot2.tidyverse.org/reference/hmisc.html)
and `fun = mean`, `median`, `min`, `max`, `sum` or `length`; means agree
with ggplot2’s to about 1e-12, the rest exactly. Your own summary
functions are run by
[`stat_summary()`](https://ggplot2.tidyverse.org/reference/stat_summary.html)
as usual.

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
[`geom_bin_2d()`](https://ggplot2.tidyverse.org/reference/geom_bin_2d.html),
[`geom_hex()`](https://ggplot2.tidyverse.org/reference/geom_hex.html),
[`geom_bar()`](https://ggplot2.tidyverse.org/reference/geom_bar.html),
[`geom_count()`](https://ggplot2.tidyverse.org/reference/geom_count.html),
[`geom_density()`](https://ggplot2.tidyverse.org/reference/geom_density.html),
[`geom_density_2d()`](https://ggplot2.tidyverse.org/reference/geom_density_2d.html)
and
[`geom_density_2d_filled()`](https://ggplot2.tidyverse.org/reference/geom_density_2d.html)
layers with more than 100,000 rows to the fast layers, for the rest of
the session. Code that calls them, yours or a package’s, needs no
changes:

``` r

ggfast_enable()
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

[`ggfast_enable()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
prints which layers it switches. Only plain layers are switched: the
geom with its default stat and position, continuous positions and a
linear coord, and for points only the aesthetics
[`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
draws itself. Everything else is drawn by ggplot2 as usual. Each family
can be left out, as in `ggfast_enable(points = FALSE)`, and the
thresholds changed with `line_rows`, `point_rows` and `bin_rows`. To
have the switch on in every session, add
`ggfast::ggfast_enable(quiet = TRUE)` to your `.Rprofile`.
[`?ggfast_enable`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
gives the full rules.

## When it falls back, and how you know

A fast layer that cannot draw a plot its own way draws it as ggplot2
would, with a message that says why.
[`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md),
for example, draws shapes 0 to 25 and `"."` itself, and leaves shapes
that R draws as text to
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html):

``` r

ggplot(pts[1:5000, ], aes(x, y)) +
  geom_point_fast(shape = "a")
#> `geom_point_fast()` drew this layer with `geom_point()`.
#> ℹ It does not draw this shape (shapes 0 to 25 and "." only).
#> ℹ See `?geom_point_fast` for what it draws itself.
```

![Five thousand points drawn as the letter a by
geom_point().](ggfast_files/figure-html/fallback-1.png)

The same happens for a discrete `stroke`, a stacked area whose groups
have different x values, and a line on a non-linear coord such as
[`coord_polar()`](https://ggplot2.tidyverse.org/reference/coord_radial.html).
The picture is then right but not faster. Each help page lists its
cases.

Layers switched by
[`ggfast_enable()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
fall back silently. To see whether a layer was reduced, count the rows
ggplot2 received:

``` r

ggfast_enable()
p <- ggplot(walk, aes(x, y)) + geom_line()
nrow(layer_data(p))
#> [1] 3
ggfast_disable()
```

Two more fallbacks are rare. Small data, up to 16 rows per pixel for the
line family, is drawn as it is. And the fast layers rely on parts of
ggplot2 4.0 that are not a public interface; if a future ggplot2 changes
them, the layers draw through slower paths that still give the right
picture, with one warning per session.

## Threads

The counting and sorting code runs on several threads, all cores by
default.
[`ggfast_threads()`](https://ian-flores.github.io/ggfast/reference/ggfast_threads.md)
reports or sets how many; you can also set the option `ggfast.threads`
in your `.Rprofile`.

``` r

ggfast_threads()    # current number
ggfast_threads(4)   # use 4 threads
ggfast_threads(0)   # use all cores
```

## Read more

- [How it
  works](https://ian-flores.github.io/ggfast/articles/how-it-works.html):
  each reduction, what it guarantees, and the limits.
- [Benchmarks](https://ian-flores.github.io/ggfast/articles/benchmarks.html):
  timings for every layer from 100,000 to 100 million rows.
- The help page of each layer
  ([`?geom_line_fast`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md),
  [`?geom_point_fast`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md),
  …) lists every argument and edge case, and what was measured against
  the ggplot2 layer it replaces.
