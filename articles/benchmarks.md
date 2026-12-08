# Benchmarks

Every time on this page is for drawing a whole plot: building the ggplot
object, opening a 1600 x 1000 pixel PNG device
([`ragg::agg_png()`](https://ragg.r-lib.org/reference/agg_png.html)),
printing the plot and closing the device. Generating the data is not
included. Each time is the median of three renders; a star marks a
single render, used where ggplot2 takes tens of seconds. The machine,
versions and load are under [Conditions](#conditions).

The line data is a random walk, one row per x value. The scatter data is
three overlapping normal clusters, with a 3-level factor for the
coloured version.

## Lines

[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
against
[`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md):

| rows       | geom_line() | geom_line_fast() | times faster |
|:-----------|------------:|-----------------:|-------------:|
| 100,000    |      0.22 s |           0.11 s |         1.9x |
| 1 million  |      1.26 s |           0.14 s |         9.3x |
| 10 million |      13.4 s |           0.18 s |          74x |

## Scatter plots

[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
against
[`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
counting per pixel, alone and with `colour` mapped to the 3-level
factor. `geom_scattermore()`, from the
[scattermore](https://CRAN.R-project.org/package=scattermore) package,
also rasterizes points, here at the device’s pixel size:

| rows       | geom_point() | geom_scattermore() | geom_point_fast() | with colour |
|:-----------|-------------:|-------------------:|------------------:|------------:|
| 100,000    |       0.51 s |             0.48 s |            0.24 s |      0.34 s |
| 1 million  |       4.18 s |             0.87 s |            0.24 s |      0.35 s |
| 10 million |    40.3 s \* |             5.20 s |            0.33 s |      0.44 s |

The same layers on log scales:

![Log-log chart of seconds against rows for five layers. geom_line() and
geom_point() grow roughly in proportion to the rows; geom_scattermore()
grows more slowly; geom_line_fast() and geom_point_fast() stay nearly
flat.](benchmarks_files/figure-html/scaling-1.png)

### Numeric colour, alpha and size

[`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
with a numeric colour (the mean per pixel), with `alpha = 0.1`, and with
`size = 3, alpha = 0.2`, against the same
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
calls, on normal x and y with colour `x * y` plus noise. The last three
columns compare the two images over the panel: the largest difference of
any colour channel (0 to 255), the mean, and the share of pixels within
3 levels. With a numeric colour the two layers draw different pictures,
so only the colourbars are compared; they were identical.

| layer | rows | ggplot2 | ggfast | times faster | largest | mean | within 3 |
|:---|:---|---:|---:|---:|---:|---:|---:|
| numeric colour | 1 million | 4.39 s | 0.29 s | 15x |  |  |  |
| numeric colour | 10 million | 43.8 s \* | 0.43 s | 102x |  |  |  |
| alpha = 0.1 | 1 million | 4.13 s | 0.18 s | 23x | 6 | 0.60 | 92.1% |
| alpha = 0.1 | 10 million | 40.4 s \* | 0.48 s | 85x | 6 | 0.99 | 81.6% |
| size = 3, alpha = 0.2 | 1 million | 6.57 s | 0.18 s | 36x | 4 | 0.50 | 99.9% |
| size = 3, alpha = 0.2 | 10 million | 62.0 s \* | 0.55 s | 112x | 5 | 0.68 | 99.9% |

## Steps, ribbons, areas and paths

The other line-family layers against their ggplot2 counterparts. The
step is the random walk, the ribbon a band around it, the area its
absolute value, the stack four such series sharing their x values, and
the spiral a smooth path with a little noise on every row. “Rows drawn”
is how many rows the fast layer passed to ggplot2:

| layer                  | rows       |   ggplot2 | ggfast | times faster | rows drawn |
|:-----------------------|:-----------|----------:|-------:|-------------:|-----------:|
| step                   | 1 million  |    3.07 s | 0.20 s |          15x |     24,374 |
| step                   | 10 million | 41.5 s \* | 0.23 s |         178x |     25,249 |
| ribbon                 | 1 million  |    1.40 s | 0.17 s |         8.1x |     34,161 |
| ribbon                 | 10 million | 16.6 s \* | 0.32 s |          51x |     35,883 |
| area                   | 1 million  |    1.46 s | 0.15 s |          10x |     24,394 |
| area                   | 10 million | 17.1 s \* | 0.31 s |          56x |     25,256 |
| stacked area, 4 groups | 1 million  | 53.4 s \* | 1.37 s |          39x |    168,460 |
| stacked area, 4 groups | 10 million |   not run | 2.12 s |              |    210,188 |
| path, spiral           | 1 million  |    1.31 s | 0.14 s |         9.4x |     38,729 |
| path, spiral           | 10 million | 14.0 s \* | 0.21 s |          68x |     45,117 |

“Not run”: ggplot2 stacks an area one x position at a time, after
[`stat_align()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html)
has multiplied the positions, which at this size would take far longer
than the other cells.
[`geom_area_fast()`](https://ian-flores.github.io/ggfast/reference/geom_area_fast.md)
replaces that step with a vectorised equivalent after reducing the
stack.

### Dense paths

A random walk in two dimensions is where reducing rows gains little: to
stay within 0.35 px of the full path, the reduction keeps 85 percent of
the rows at 1 million rows and 45 percent at 10 million.
[`geom_path_fast()`](https://ian-flores.github.io/ggfast/reference/geom_path_fast.md)
draws such a path as an image instead. The table compares the image with
[`geom_path()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
and with the reduced rows alone (“rows only”, `raster = FALSE`); the
smooth spiral stays with the reduced rows. “Largest difference” is the
largest difference from the
[`geom_path()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
PNG over all pixels and channels (0 to 255), where
[`geom_path()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
was run in this benchmark:

| path | rows | ggplot2 | rows only | ggfast | times faster | drawn | largest difference |
|:---|:---|---:|---:|---:|---:|:---|---:|
| 2D random walk | 1 million | 1.30 s | 1.16 s | 0.26 s | 5.1x | image | 1 |
| 2D random walk | 10 million | 14.3 s † \* | 6.21 s | 1.20 s | 12x | image |  |
| spiral | 1 million | 1.29 s | 0.15 s | 0.14 s | 9.4x | reduced rows | 252 |
| spiral | 10 million | 14.0 s † \* | 0.18 s | 0.19 s | 75x | reduced rows |  |

† From the line-family run above, on the same data. The image’s
differences are pixels covered exactly half by black ink, which differ
by one level in red (see [How it
works](https://ian-flores.github.io/ggfast/articles/how-it-works.html#dense-paths-as-images)).

## Histograms, 2D bins and hexagons

`geom_histogram(bins = 100)` with one group and with three stacked
groups, `geom_freqpoly(bins = 100)` with three groups,
`geom_bin_2d(bins = 100)` and `geom_hex(bins = 60)`, against the fast
layers, on the scatter data. The layer data was checked to be identical
before each timing. “Rows to ggplot2” is how many rows the fast layer
passed on; every row is counted:

| layer | rows | ggplot2 | ggfast | times faster | rows to ggplot2 |
|:---|:---|---:|---:|---:|---:|
| histogram | 1 million | 0.29 s | 0.09 s | 3.2x | 3 |
| histogram | 10 million | 1.83 s | 0.16 s | 11x | 3 |
| histogram, 3 stacked groups | 1 million | 0.33 s | 0.13 s | 2.5x | 9 |
| histogram, 3 stacked groups | 10 million | 1.94 s | 0.22 s | 9.0x | 9 |
| frequency polygon, 3 groups | 1 million | 0.32 s | 0.13 s | 2.4x | 9 |
| frequency polygon, 3 groups | 10 million | 2.03 s | 0.22 s | 9.3x | 9 |
| 2D bins | 1 million | 0.43 s | 0.12 s | 3.6x | 5 |
| 2D bins | 10 million | 2.88 s | 0.21 s | 14x | 5 |
| hexagons | 1 million | 0.38 s | 0.13 s | 3.0x | 5 |
| hexagons | 10 million | 2.34 s | 0.20 s | 11x | 5 |

The gain grows with the data: the fast layers’ time is mostly ggplot2
building and drawing a plot of 100 bars or a few thousand tiles, which
does not depend on the number of rows, while ggplot2’s own time is
mostly per-row work before its stat runs.

## Where the time goes

At 10 million rows, each render split into
[`ggplot_build()`](https://ggplot2.tidyverse.org/reference/ggplot_build.html),
[`ggplot_gtable()`](https://ggplot2.tidyverse.org/reference/ggplot_gtable.html)
and drawing, in seconds. “Rows left” is what ggplot2 processed after the
reduction; for scatter plots it is the small table the scales train on,
and the counts are drawn as one image per panel:

| layer | build | gtable | draw | total | rows left |
|:---|---:|---:|---:|---:|---:|
| [`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md) | 0.09 | 0.03 | 0.10 | 0.22 | 31,511 |
| [`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md) | 0.14 | 0.03 | 0.19 | 0.36 | 226 |
| [`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md), colour | 0.25 | 0.06 | 0.15 | 0.46 | 226 |

## Lower-level layers

`geom_line(stat = "m4")` reduces each line after ggplot2 has trained its
scales on every row, and
[`geom_point_raster()`](https://ian-flores.github.io/ggfast/reference/geom_point_raster.md)
bins the points only when the plot is drawn. Both pass all the rows
through ggplot2, so they are slower than the fast layers:

| rows       | stat m4 | geom_line_fast() | geom_point_raster() | geom_point_fast() |
|:-----------|--------:|-----------------:|--------------------:|------------------:|
| 100,000    |  0.10 s |           0.11 s |              0.19 s |            0.24 s |
| 1 million  |  0.21 s |           0.14 s |              0.50 s |            0.24 s |
| 10 million |  1.81 s |           0.18 s |              2.74 s |            0.33 s |

## 100 million rows

The fast layers at 100 million rows, one render in each of three
separate R sessions:

| layer | median | fastest | slowest |
|:---|---:|---:|---:|
| [`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md) | 1.48 s | 0.93 s | 1.56 s |
| [`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md) | 1.12 s | 0.94 s | 3.53 s |
| [`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md), colour | 2.30 s | 1.70 s | 4.40 s |

## Character or factor colour

[`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
with `colour` mapped to a 5-level column, 10 million rows, as a
character and as a factor column. Both are turned into level numbers in
one pass in Rust:

| column    | median | fastest | slowest |
|:----------|-------:|--------:|--------:|
| character | 0.56 s |  0.55 s |  0.82 s |
| factor    | 0.54 s |  0.53 s |  0.58 s |

## The kernels alone

The reduction step without ggplot2: the M4 kernel and the 2D counting
kernel on a 1600 x 1000 grid, against the same computation written with
data.table and in base R. Medians from the bench package:

| kernel | 1 million | 10 million |
|:---|---:|---:|
| M4, Rust | 4.2 ms | 31.8 ms |
| M4, data.table | 34.6 ms | 335 ms |
| M4, base R | 110 ms | 1169 ms |
| counting, Rust, 1 thread | 2.1 ms | 21.0 ms |
| counting, Rust, all threads | 5.4 ms | 11.0 ms |
| counting, data.table | 101 ms | 904 ms |
| counting, base R [`tabulate()`](https://rdrr.io/r/base/tabulate.html) | 26.7 ms | 315 ms |
| counting, base R [`findInterval()`](https://rdrr.io/r/base/findInterval.html) | 115 ms | 1182 ms |

At 10 million rows the Rust M4 kernel is 11x faster than data.table.
Counting with all threads against one thread: 0.4x at 1 million rows,
1.9x at 10 million. Where this is below 1x, starting the threads costs
more than they save.

## Conditions

Measured on an Apple M1 Pro, 16 GB laptop with R 4.5.2, ggplot2 4.0.5,
ragg 1.5.0, scattermore 1.2, data.table 1.18.6.1, drawing to a 1600 x
1000 PNG at 72 dpi. The laptop was not idle: other software ran during
every run, as the one-minute load averages recorded with the results
show. Absolute times therefore vary from run to run; the gaps between
layers are much larger than that variation, and they are what to read
from these tables.

| results | date | load average |
|:---|:---|---:|
| lines, scatter plots, where the time goes, lower-level layers, kernels | 2026-12-07 | 7.5 to 7.8 |
| numeric colour, alpha and size | 2026-12-07 | 3.4 to 6.1 |
| steps, ribbons, areas and paths | 2026-12-07 | not recorded |
| dense paths | 2026-12-07 | 3.9 to 11.5 |
| histograms, 2D bins and hexagons | 2026-12-07 | 4.2 to 10.7 |
| 100 million rows | not recorded | 7.7 to 33.3 |
| character or factor colour | 2026-12-07 | 7.7 to 9.1 |

The scripts and raw results are in
[`bench/`](https://github.com/ian-flores/ggfast/tree/main/bench). To run
them yourself, from the package source after installing it:

``` sh
Rscript bench/bench.R --sizes=1e5,1e6,1e7 --big= --split=1e6,1e7 \
  --kernels=1e6,1e7
sh bench/run_1e8.sh 1e8   # needs about 4 GB of free memory
Rscript bench/line_family.R --sizes=1e6,1e7
Rscript bench/path_dense.R --sizes=1e6,1e7
Rscript bench/scatter_features.R --sizes=1e6,1e7 --stock_max=1e7
Rscript bench/bins.R --sizes=1e6,1e7
```
