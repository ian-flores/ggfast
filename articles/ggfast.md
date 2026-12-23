# Getting started with ggfast

[![Watch the one-minute film: installing ggfast, adding \_fast to a
layer, and turning it on for a whole
session](https://ian-flores.github.io/ggfast/getting-started-film.jpg)](https://ian-flores.github.io/ggfast/getting-started-film.mp4)

*One-minute film, with sound: install it, add `_fast`, or switch
everything on.*

Add `_fast` to the name of a ggplot2 layer and it stays quick with
millions of rows. This page shows the few choices you’ll actually make.
The examples use a million rows so the page builds fast.

``` r

library(ggplot2)
library(ggfast)
```

## Install

Install from R-universe. Windows and macOS get a built package, so no
Rust is needed:

``` r

install.packages("ggfast", repos = c("https://ian-flores.r-universe.dev", "https://cloud.r-project.org"))
```

On Linux this builds from source and needs `cargo` and `rustc` \>= 1.80
(<https://rustup.rs>).

## Swap a geom

A random walk with a million steps:

``` r

set.seed(1)
n <- 1e6
walk <- data.frame(x = seq_len(n), y = cumsum(rnorm(n)))
```

[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
takes a bit over a second to draw this, and about 12 seconds at 10
million rows.
[`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
takes the same arguments:

``` r

ggplot(walk, aes(x, y)) +
  geom_line_fast()
```

![A random walk of a million steps drawn with
geom_line_fast().](ggfast_files/figure-html/line-1.png)

The same goes for the other layers. Histograms, densities, boxplots and
the rest give the same layer data as ggplot2, so the plot is the one
you’d have got anyway:

``` r

p <- ggplot(walk, aes(y)) + geom_histogram(bins = 50)
q <- ggplot(walk, aes(y)) + geom_histogram_fast(bins = 50)
identical(layer_data(p), layer_data(q))
#> [1] TRUE
```

The reference index lists every layer.

## Switch everything on

If the plots come from code you don’t want to touch, or from another
package, turn on
[`ggfast_enable()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md).
Plain ggplot2 layers with more than 100,000 rows then use the fast
layers for the rest of the session:

``` r

ggfast_enable()
p <- ggplot(walk, aes(x, y)) + geom_line()
nrow(layer_data(p))   # a few rows reached ggplot2, not a million
#> [1] 3
ggfast_disable()
```

You can leave families out, as in `ggfast_enable(points = FALSE)`, or
change the row thresholds; see
[`?ggfast_enable`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md).
To have it on in every session, put
`ggfast::ggfast_enable(quiet = TRUE)` in your `.Rprofile`.

## Noisy lines: `raster`

A line like this walk goes up and down hundreds of times inside each
pixel column. By default
[`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
draws such a line as an image of every row, which looks the same as
[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html).
With `raster = FALSE` it draws only the few rows that hold each pixel
column’s first, last, lowest and highest values. That is quicker (0.19
seconds instead of 0.67 at 10 million rows) but the line comes out a
little thinner and lighter where it’s dense. Smooth lines are always
drawn the quick way, and nobody can tell.

``` r

geom_line_fast(raster = FALSE)   # one layer
options(ggfast.raster = FALSE)   # every layer from now on
ggfast_enable(raster = FALSE)    # layers switched by ggfast_enable()
```

[`geom_step_fast()`](https://ian-flores.github.io/ggfast/reference/geom_step_fast.md)
and
[`geom_path_fast()`](https://ian-flores.github.io/ggfast/reference/geom_path_fast.md)
take the same argument.

## Scatter plots: counts or points

A million points in three overlapping clusters:

``` r

k <- sample(3, n, replace = TRUE)
pts <- data.frame(
  x = rnorm(n, c(0, 3, 1)[k], c(1, 0.6, 0.4)[k]),
  y = rnorm(n, c(0, 2, -2)[k], c(1, 0.6, 0.4)[k]),
  cluster = factor(c("a", "b", "c")[k])
)
```

Here
[`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
does something
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
doesn’t. With just x and y it colours each pixel by the number of points
in it, with a `count` legend. That shows where most of the data is,
which a blob of overlapping dots can’t. The counts go through an
ordinary fill scale, so a log scale works:

``` r

ggplot(pts, aes(x, y)) +
  geom_point_fast() +
  scale_fill_gradientn(
    colours = c("#eadbbd", "#d4a03c", "#bf5a36", "#5a2a1c"),
    transform = "log10"
  )
```

![The million points with geom_point_fast(). Each pixel is coloured by
how many points fall in it on a log scale, so the three clusters, their
dense centres and their sparse outskirts are
visible.](ggfast_files/figure-html/counts-1.png)

Map a discrete `colour` and each pixel mixes the colours of its points.
Map a numeric `colour` and each pixel shows the mean of that variable
(`colour_fun` picks `"min"`, `"max"` or `"last"` instead).

If you want the dots, set `size` or `alpha` (or `shape`, `stroke`,
`fill`). The layer then draws every point the way
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
would:

``` r

ggplot(pts, aes(x, y)) +
  geom_point_fast(size = 0.5, alpha = 0.05)
```

![The million points drawn as small translucent dots. Dense centres
become dark, single points stay faint, as with geom_point(alpha =
0.05).](ggfast_files/figure-html/alpha-1.png)

## Data that doesn’t fit in memory

Wrap a DuckDB or other dbplyr table, an Arrow dataset, or a Parquet or
CSV path in
[`ggfast_source()`](https://ian-flores.github.io/ggfast/reference/ggfast_source.md)
and the layers read only the columns they need, a batch at a time:

``` r

con <- DBI::dbConnect(duckdb::duckdb())
trips <- ggfast_source(dplyr::tbl(con, "trips"))
ggplot(trips, aes(distance, fare)) + geom_point_fast()
ggplot(trips, aes(fare)) + geom_histogram_fast(binwidth = 1)
```

Point counts, histograms and other binned layers, bars, and
`geom_line_fast(raster = FALSE)` keep memory flat this way. Other layers
read the columns into memory and say so. Reading in batches is slower
than `collect()`, so only bother when the data is too big for R.

## When a layer can’t do it

Some things a fast layer doesn’t handle, such as a point shape drawn as
a letter, dashed segments or weighted boxplots. It then hands the plot
to the ggplot2 layer with a message, so you get the right picture at the
usual speed. Layers switched by
[`ggfast_enable()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
do this quietly; `nrow(layer_data(p))` tells you whether the rows were
reduced. Each help page lists its cases.

## Read more

[How it
works](https://ian-flores.github.io/ggfast/articles/how-it-works.html)
explains the tricks with pictures,
[Benchmarks](https://ian-flores.github.io/ggfast/articles/benchmarks.html)
has timings for every layer, and
[Internals](https://ian-flores.github.io/ggfast/articles/internals.html)
has the exact rules.
[`ggfast_threads()`](https://ian-flores.github.io/ggfast/reference/ggfast_threads.md)
sets how many threads the Rust code uses.
