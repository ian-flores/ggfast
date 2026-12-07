# How it works

ggplot2 does work for every row of a layer’s data. It evaluates the
aesthetics, trains each scale on every value, maps every value to a
position and draws one shape per row. For ten million rows that takes
seconds even though the picture has only 1.6 million pixels, and a line
across a 1,600 pixel plot can show at most a few thousand distinct x
positions.

`ggfast` moves the reduction to the front. Its layers hook into
ggplot2’s layer setup, which runs before any scale is trained. There
they evaluate the x, y, group and facet variables on the raw data,
reduce each panel and group in Rust, and pass ggplot2 a data frame of a
few thousand rows. Everything after that is ordinary ggplot2: scales,
guides, themes and facets behave as usual.

|         | ggplot2   | ggfast                                          |
|---------|-----------|-------------------------------------------------|
| line    | every row | first, last, lowest and highest row per bucket  |
| scatter | every row | a count per pixel, drawn as one image per panel |

## Lines: M4

[`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
splits the x axis into equal buckets, by default 4 per pixel of device
width. In each bucket it keeps four rows of each line: the first, the
last, the one with the lowest y and the one with the highest y. This is
M4 decimation (Jugel et al., *M4: A Visualization-Oriented Time Series
Data Aggregation*, VLDB 2014).

Below, 2,000 noisy points split into 25 buckets.
[`m4_indices()`](https://ian-flores.github.io/ggfast/reference/m4_indices.md)
runs the kernel directly and returns the rows to keep. The light line is
all the data; the dots are the rows M4 keeps, and the dark line is drawn
through them only.

``` r

set.seed(4)
x <- seq_len(2000)
y <- cumsum(rnorm(2000)) + 6 * sin(x / 150)
keep <- m4_indices(as.numeric(x), y, 25L)
length(keep)
#> [1] 93
```

![A noisy series of 2,000 points drawn as a light line, with the rows M4
keeps from 25 buckets marked as dots and joined by a dark line. The dark
line follows the light line's upper and lower envelope in every
bucket.](how-it-works_files/figure-html/m4-1.png)

The first and last rows keep the line joined from one bucket to the
next, and the lowest and highest rows keep its full vertical extent. So
every line keeps its exact x and y range and every bucket its exact
extremes. Lines are split into groups the way ggplot2 splits them (every
discrete aesthetic, plus `group`, within each facet panel), and each
group is reduced on its own. A line with at most four rows per bucket is
left as it is.

The result is close to
[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
but not pixel-identical. M4 is exact for lines one pixel wide without
anti-aliasing. ggplot2 draws anti-aliased lines, and in a dense, noisy
stretch the ink in a pixel also comes from the many segments M4 drops.
There the reduced line is slightly thinner and lighter. With the default
`multiplier = 4`, on a million-row random walk, 61 percent of pixel
columns had their top and bottom ink within one pixel of the full
drawing; with `multiplier = 64` it was 94 percent, at 400,000 rows
instead of 30,000.
[`?geom_line_fast`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
has the full table.

## Scatter plots: a count per pixel

[`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
puts a grid over each panel, one cell per device pixel, and counts the
points in each cell. ggplot2 is given a short table: one row for each
distinct count, so that the `fill` scale learns the range of counts and
builds a count legend, and the rows holding the x and y extremes, so
that the axes cover the data. The grid of counts is kept on the layer
and drawn as one image per panel.

With a discrete `colour` mapping, each cell keeps one count per level.
The cell’s colour is the count-weighted mix of the level colours, mixed
in linear light so that two colours do not average to a muddy dark
(`blend = "srgb"` mixes the stored values instead). The cell’s total
count sets its opacity through an `alpha` scale, which gives the second,
`count`, legend.

A point becomes one unit of a count, so it no longer has a size, a shape
or its own transparency. Those mappings, and continuous colour, are
ignored with a warning.

## Measuring the panel

For one bin per pixel the layer has to know how large each panel will
be, after the axes, legends, titles and facet strips take their share of
the device. By default (`bins = "panel"`) it lays out a tiny copy of the
plot on an off-screen device of the same size: the same theme, scales,
facets and legend, with large layers replaced by a sample of their rows.
It then reads each panel’s size in pixels. This costs about 50
milliseconds per plot, plus about 35 for each extra panel.

When the plot is drawn to a ragg device, the copy is laid out on an
in-memory ragg device too, so text is measured with the same fonts. On
other devices it is laid out with `pdf(NULL)`, whose font metrics are
Helvetica’s. If the real device’s font is wider or narrower, for example
DejaVu Sans on many Linux systems, a long legend label can leave the
panel up to about 2 percent smaller than the grid. The image is then
scaled slightly to fit.

`bins = "estimate"` skips the measurement and uses about 90 percent of
the device size divided by the facet layout. `bins = c(w, h)` sets the
grid yourself.

## Threads

The counting kernel and the sort used for unsorted lines run on a pool
of threads.
[`ggfast_threads()`](https://ian-flores.github.io/ggfast/reference/ggfast_threads.md)
reports and sets its size. The default is the option `ggfast.threads` if
set, else the environment variable `OMP_THREAD_LIMIT`, else 2 under
CRAN-style checks, else all cores. On small inputs one thread is faster;
see the
[benchmarks](https://ian-flores.github.io/ggfast/articles/benchmarks.html#the-kernels-alone).

## Limits

- **ggplot2 internals.** Reducing data before scale training uses parts
  of ggplot2 4.0 that it documents as not meant for extension. All such
  access is in one file, checked once per session and by tests that fail
  if ggplot2 changes. If the check fails,
  [`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
  falls back to `geom_line(stat = "m4")` and
  [`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
  to
  [`geom_point_raster()`](https://ian-flores.github.io/ggfast/reference/geom_point_raster.md),
  which give the right picture more slowly (and without the count
  legend), with one warning.
- **Non-linear coordinates.** With
  [`coord_polar()`](https://ggplot2.tidyverse.org/reference/coord_radial.html)
  or
  [`coord_transform()`](https://ggplot2.tidyverse.org/reference/coord_transform.html),
  [`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
  draws the full line, so it is correct but no faster.
- **Lines are not pixel-identical** to
  [`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html),
  as described above.
- **Scatter aesthetics.** Only x, y and a discrete colour with up to 64
  levels are used.
