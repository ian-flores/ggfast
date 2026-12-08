# Benchmarks

Every time on this page is for drawing a whole plot: building the ggplot
object, opening a 1600 x 1000 pixel PNG device
([`ragg::agg_png()`](https://ragg.r-lib.org/reference/agg_png.html)),
printing the plot and closing the device. Generating the data is not
included. Each figure is the median of three renders unless marked. The
conditions are at the end of the page.

The line data is a random walk, one row per x value. The scatter data is
three overlapping normal clusters, with a 3-level factor for the
coloured version.

## Lines

| rows       | geom_line() | geom_line_fast() | times faster |
|:-----------|------------:|-----------------:|-------------:|
| 100,000    |      0.22 s |           0.11 s |         1.9x |
| 1 million  |      1.26 s |           0.14 s |         9.3x |
| 10 million |      13.4 s |           0.18 s |          74x |

## Scatter plots

| rows       | geom_point() | geom_scattermore() | geom_point_fast() | with colour |
|:-----------|-------------:|-------------------:|------------------:|------------:|
| 100,000    |       0.51 s |             0.48 s |            0.24 s |      0.34 s |
| 1 million  |       4.18 s |             0.87 s |            0.24 s |      0.35 s |
| 10 million |    40.3 s \* |             5.20 s |            0.33 s |      0.44 s |

\* One render: at about 40 seconds the benchmark does not repeat it.

`geom_scattermore()` is from the
[scattermore](https://CRAN.R-project.org/package=scattermore) package,
which also rasterizes points, here at the device’s pixel size. “With
colour” is
[`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
with `colour` mapped to the 3-level factor.

![Log-log chart of seconds against rows for five layers. geom_line() and
geom_point() grow roughly in proportion to the rows, reaching 13 and 40
seconds at 10 million rows. geom_scattermore() reaches 5 seconds.
geom_line_fast() and geom_point_fast() stay between 0.1 and 0.35 seconds
at every size.](benchmarks_files/figure-html/scaling-1.png)

### Continuous colour, alpha and size

[`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
with a numeric colour (the mean per pixel), with `alpha = 0.1`, and with
`size = 3, alpha = 0.2`, against the same
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
calls, on normal x and y with colour `x * y` plus noise. For alpha and
size, “largest pixel difference” and “mean” compare the two images over
the panel (largest difference of any colour channel, 0 to 255, per
pixel), and “within 3” is the share of pixels that differ by at most 3
levels. With a numeric colour the two layers draw different pictures
(the mean per pixel against the last point drawn), so only the colourbar
is compared: it was identical.

| layer | rows | geom_point() | geom_point_fast() | times faster | largest pixel difference | mean | within 3 |
|:---|:---|---:|---:|---:|---:|---:|---:|
| continuous colour | 1 million | 4.39 s | 0.29 s | 15x |  |  |  |
| continuous colour | 10 million | 43.8 s \* | 0.43 s | 102x |  |  |  |
| alpha = 0.1 | 1 million | 4.13 s | 0.18 s | 23x | 6 | 0.60 | 92.1% |
| alpha = 0.1 | 10 million | 40.4 s \* | 0.48 s | 85x | 6 | 0.99 | 81.6% |
| size = 3, alpha = 0.2 | 1 million | 6.57 s | 0.18 s | 36x | 4 | 0.50 | 99.9% |
| size = 3, alpha = 0.2 | 10 million | 62.0 s \* | 0.55 s | 112x | 5 | 0.68 | 99.9% |

\* One render: at 40 to 60 seconds the benchmark does not repeat it. The
machine was not idle: the load average was between 3.4 and 6.1 during
these runs (recorded in the results file).

## Steps, ribbons, areas and paths

The other line-family layers against their ggplot2 counterparts. The
step data is the random walk; the ribbon is a band around it; the area
is its absolute value; the stack is four such series of a quarter of the
rows each, sharing their x values; the spiral is a smooth path with a
little noise on every row; the walk is a random walk in two dimensions.
“Rows drawn” is how many rows the fast layer passed to ggplot2.

| layer                   | rows       |   ggplot2 | ggfast | times faster | rows drawn |
|:------------------------|:-----------|----------:|-------:|-------------:|-----------:|
| step                    | 1 million  |    3.07 s | 0.20 s |          15x |     24,374 |
| step                    | 10 million | 41.5 s \* | 0.23 s |         178x |     25,249 |
| ribbon                  | 1 million  |    1.40 s | 0.17 s |         8.1x |     34,161 |
| ribbon                  | 10 million | 16.6 s \* | 0.32 s |          51x |     35,883 |
| area                    | 1 million  |    1.46 s | 0.15 s |          10x |     24,394 |
| area                    | 10 million | 17.1 s \* | 0.31 s |          56x |     25,256 |
| stacked area (4 groups) | 1 million  | 53.4 s \* | 1.37 s |          39x |    168,460 |
| stacked area (4 groups) | 10 million |   not run | 2.12 s |              |    210,188 |
| path, spiral            | 1 million  |    1.31 s | 0.14 s |         9.4x |     38,729 |
| path, spiral            | 10 million | 14.0 s \* | 0.21 s |          68x |     45,117 |

\* One render. ggplot2 stacks an area one x position at a time, and
[`stat_align()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html)
first triples the positions, so the stacked area at 10 million rows was
not drawn with
[`geom_area()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html)
(it would take over ten minutes).
[`geom_area_fast()`](https://ian-flores.github.io/ggfast/reference/geom_area_fast.md)
replaces that step with a vectorised equivalent after reducing the
stack.

### Dense paths

A random walk in two dimensions is where reducing rows gains little: at
a million rows its steps are about a pixel long, so 85 percent of the
rows are needed to stay within 0.35 px of the full path, and 45 percent
at 10 million rows.
[`geom_path_fast()`](https://ian-flores.github.io/ggfast/reference/geom_path_fast.md)
draws such a path as an image instead (see the help page). The table
compares it with
[`geom_path()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
and with the reduced rows alone (`raster = FALSE`) on the same data as
above; the smooth spiral stays with the reduced rows. “Max difference”
is the largest difference from the
[`geom_path()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
PNG over all pixels and channels (0 to 255), at the sizes where
[`geom_path()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
was run here.

| path | rows | ggplot2 | raster = FALSE | ggfast | times faster | drawn | max difference |
|:---|:---|---:|---:|---:|---:|:---|---:|
| 2D random walk | 1 million | 1.30 s | 1.16 s | 0.26 s | 5.1x | image | 1 |
| 2D random walk | 10 million | 14.3 s \* | 6.21 s | 1.20 s | 12x | image |  |
| spiral | 1 million | 1.29 s | 0.15 s | 0.14 s | 9.4x | reduced rows | 252 |
| spiral | 10 million | 14.0 s \* | 0.18 s | 0.19 s | 75x | reduced rows |  |

\*
[`geom_path()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
at 10 million rows was not run again: one render from the line-family
run above, on the same data. The machine was loaded (load average 4 to
11 during the run, recorded in the results file). The image matches
[`geom_path()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
except for pixels covered exactly half by black ink, which differ by one
level in red.

## Histograms, 2D bins and hexagons

The binned layers against their ggplot2 counterparts, on the scatter
data (a normal x, and a y skewed by x): `geom_histogram(bins = 100)`
with one group and with three stacked groups (`fill`),
`geom_freqpoly(bins = 100)` with three groups (`colour`),
`geom_bin_2d(bins = 100)` and `geom_hex(bins = 60)`. The fast layers
give the same layer data as the ggplot2 layers (checked with
[`identical()`](https://rdrr.io/r/base/identical.html) before each
timing), so the picture is the same. “Rows to ggplot2” is how many rows
the fast layer passed on to ggplot2’s pipeline; every row is counted.

| layer | rows | ggplot2 | ggfast | times faster | rows to ggplot2 |
|:---|:---|---:|---:|---:|---:|
| histogram | 1 million | 0.29 s | 0.09 s | 3.2x | 3 |
| histogram | 10 million | 1.83 s | 0.16 s | 11x | 3 |
| histogram, 3 stacked groups | 1 million | 0.33 s | 0.13 s | 2.5x | 9 |
| histogram, 3 stacked groups | 10 million | 1.94 s | 0.22 s | 9.0x | 9 |
| frequency polygon, 3 groups | 1 million | 0.32 s | 0.13 s | 2.4x | 9 |
| frequency polygon, 3 groups | 10 million | 2.03 s | 0.22 s | 9.3x | 9 |
| 2D bins | 1 million | 0.43 s | 0.12 s | 3.6x | 5 |
| 2D bins | 10 million | 2.88 s | 0.21 s | 14x | 5 |
| hexagons | 1 million | 0.38 s | 0.13 s | 3.0x | 5 |
| hexagons | 10 million | 2.34 s | 0.20 s | 11x | 5 |

The gain grows with the data because the fast layers’ time is mostly
ggplot2 building and drawing a plot of 100 bars or a few thousand tiles,
which does not depend on the number of rows. ggplot2’s own time is
mostly per-row work before its stat runs (evaluating, transforming and
splitting the data), not the counting.

## Where the time goes

At 10 million rows the reduction itself is a small part of the total.
The rest is ggplot2 building and drawing a plot that now has a few
thousand rows. Each render is split into three steps,
[`ggplot_build()`](https://ggplot2.tidyverse.org/reference/ggplot_build.html),
[`ggplot_gtable()`](https://ggplot2.tidyverse.org/reference/ggplot_gtable.html)
and drawing, and each step is the median of three renders. Times are in
seconds.

| layer | build | gtable | draw | total | rows left |
|:---|---:|---:|---:|---:|---:|
| [`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md) | 0.09 | 0.03 | 0.10 | 0.22 | 31,511 |
| [`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md) | 0.14 | 0.03 | 0.19 | 0.36 | 226 |
| [`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md), colour | 0.25 | 0.06 | 0.15 | 0.46 | 226 |

For the scatter plots, “rows left” counts the small table that ggplot2
trains its scales on (one row per distinct count, plus the rows holding
the x and y extremes). The counts themselves are drawn as one image per
panel.

## Lower-level layers

`geom_line(stat = "m4")` (“stat m4” below) reduces each line after
ggplot2 has trained its scales on every row, and
[`geom_point_raster()`](https://ian-flores.github.io/ggfast/reference/geom_point_raster.md)
bins the points only when the plot is drawn. Both still pass all the
rows through ggplot2, so they are slower than the fast layers:

| rows       | stat m4 | geom_line_fast() | geom_point_raster() | geom_point_fast() |
|:-----------|--------:|-----------------:|--------------------:|------------------:|
| 100,000    |  0.10 s |           0.11 s |              0.19 s |            0.24 s |
| 1 million  |  0.21 s |           0.14 s |              0.50 s |            0.24 s |
| 10 million |  1.81 s |           0.18 s |              2.74 s |            0.33 s |

## 100 million rows

The fast layers at 100 million rows, in three separate R sessions with
one render each. Generating the data took longer than drawing it.

| layer | median | fastest | slowest |
|:---|---:|---:|---:|
| [`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md) | 1.48 s | 0.93 s | 1.56 s |
| [`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md) | 1.12 s | 0.94 s | 3.53 s |
| [`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md), colour | 2.30 s | 1.70 s | 4.40 s |

The slowest times all come from the third run, which overlapped a large
compile in another program.

## Character or factor colour

[`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
with `colour` mapped to a 5-level column, 10 million rows, five renders
each:

| column    | median | fastest | slowest |
|:----------|-------:|--------:|--------:|
| character | 0.56 s |  0.55 s |  0.82 s |
| factor    | 0.54 s |  0.53 s |  0.58 s |

A character column costs about as much as a factor. Both are turned into
level numbers in one pass in Rust.

## The kernels alone

The reduction step without ggplot2: the M4 kernel and the 2D counting
kernel against the same computation written with data.table and in base
R. Medians from the bench package, in milliseconds. The binning grid is
1600 x 1000.

| kernel | 1 million | 10 million |
|:---|---:|---:|
| M4, Rust | 4.2 ms | 31.8 ms |
| M4, data.table | 34.6 ms | 335 ms |
| M4, base R | 110 ms | 1169 ms |
| counting, Rust, 1 thread | 2.1 ms | 21.0 ms |
| counting, Rust, all threads | 5.4 ms | 11.0 ms |
| counting, data.table | 101 ms | 904 ms |
| counting, base R [`tabulate()`](https://rdrr.io/r/base/tabulate.html) | 26.7 ms | 315 ms |
| counting, base R [`findInterval()`](https://rdrr.io/r/base/findInterval.html) | 115 ms | 1182 ms |

The Rust M4 kernel is about 11x faster than data.table at 10 million
rows and allocates almost no memory. Counting with all threads is slower
than one thread at 1 million rows, where starting the threads costs more
than it saves, and about twice as fast at 10 million.

## Conditions

Measured on 7 December 2026 on an Apple M1 Pro laptop (10 cores, 16 GB)
with R 4.5.2, ggplot2 4.0.5, ragg 1.5.0, scattermore 1.2, hexbin 1.28.6
and data.table 1.18.6, drawing to a 1600 x 1000 PNG at 72 dpi. The
binned layers were timed with a load average of about 4 to 5 (recorded
in their results file), the frequency polygons later with a load average
of about 10. Other software was running on the laptop during every run,
so absolute times vary from run to run: in a few cells the slowest of
three renders took a third longer than the fastest, or more. The gaps
between layers are much larger than that, and they are what to read from
these tables.

The scripts and raw results are in
[`bench/`](https://github.com/ian-flores/ggfast/tree/main/bench). To run
them yourself, from the package source after installing it:

``` sh
Rscript bench/bench.R --sizes=1e5,1e6,1e7 --big= --split=1e6,1e7 \
  --kernels=1e6,1e7
sh bench/run_1e8.sh 1e8   # needs about 4 GB of free memory
Rscript bench/line_family.R --sizes=1e6,1e7
Rscript bench/bins.R --sizes=1e6,1e7
```
