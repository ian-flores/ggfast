# Getting started with ggfast

`ggfast` has two layers,
[`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
and
[`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md).
You use them in place of
[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
and
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html).
Before ggplot2 does any work, they cut the data down to what the plot
can show at the size it is drawn. This vignette shows each one on a
million rows, so that it builds quickly. The benchmarks on the [package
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

Up to 64 colour levels are supported. Because each point becomes part of
a count, `size`, `shape`, `alpha` and continuous `colour` mappings are
ignored with a warning.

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

## Everywhere at once: `ggfast_enable()`

[`ggfast_enable()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
switches plain
[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
and
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
layers to the fast layers when they have more than 100,000 rows, for the
rest of the session. Code that calls
[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
and
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html),
yours or a package’s, then needs no changes:

``` r

ggfast_enable()
#> ggfast is on for: geom_line() above 100,000 rows, geom_point() above 100,000 rows. Turn it off with ggfast_disable().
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

Only plain layers are switched: `GeomLine` or `GeomPoint` with the
identity stat and position, continuous x and y and a linear coord. For
points, nothing may be set (`geom_point(size = 2)` is left alone) and
the only mapped aesthetics may be x, y, `group` and a discrete `colour`.
Everything else is drawn by ggplot2 as usual, and so is every layer at
or below the threshold.

The line swap barely changes the picture; the point swap draws counts
instead of points. Switch them separately with
`ggfast_enable(points = FALSE)` or `ggfast_enable(lines = FALSE)`, and
set the thresholds with `line_rows` and `point_rows`. To have the switch
on in every session, add `ggfast::ggfast_enable(quiet = TRUE)` to your
`.Rprofile`.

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
How it works, on the reduction, the count image and the limits. The help
pages
[`?geom_line_fast`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
and
[`?geom_point_fast`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
list every argument and edge case.
