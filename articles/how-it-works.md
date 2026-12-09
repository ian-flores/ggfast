# How it works

ggplot2 does some work for every row of a layer. It evaluates the
aesthetics, trains the scales on every value, maps every value to a
position, and finally makes a grob for each row: a grob is a graphical
object, such as a line segment or a circle, that ggplot2 hands to the
graphics device to draw. At 10 million rows this takes seconds for a
line and close to a minute for a scatter plot, although a 1600 x 1000
pixel image has only 1.6 million pixels. `ggfast` moves the per-row work
into compiled Rust code and hands ggplot2 only what the picture needs.

It does this in one of four ways. Each gives back one of the three kinds
of result described in [Get
started](https://ian-flores.github.io/ggfast/articles/ggfast.md): the
same layer data as ggplot2, the same pixels as ggplot2, or a different
picture that the layer states.

| idea | layers | what Rust does | what you get back |
|----|----|----|----|
| reduce rows | smooth lines, steps, ribbons, areas, paths | keeps the rows that decide each pixel column | a stated different picture: edges differ in anti-aliased pixels |
| count, then let ggplot2 finish | histograms, bars, 2D bins, hexagons, densities, boxplots, violins, summaries | counts or summarises every row | the same layer data |
| one image per panel | noisy lines, dense paths, points with a size or alpha, segments, rects, tiles, bars | draws every row into one image | the same pixels on ragg, within a few levels |
| counts per pixel | scatter plots with only x and y, or a colour | counts the points in each pixel | a stated different picture, with a `count` legend |

## Reducing rows

A line across a plot 1,600 pixels wide can only show what happens in
each of its 1,600 pixel columns.
[`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
splits the x axis into buckets, four per pixel column by default, and
keeps four rows of each line in each bucket: the first, the last, the
one with the lowest y and the one with the highest y. This is M4, a
method published by Jugel and others in 2014. The first and last rows
join each bucket to the next; the lowest and highest keep its vertical
extent.

![Five pixel columns of a noisy series, 200 rows each, drawn as small
light dots joined by a thin light line. In each column four rows are
marked with large clay-coloured dots: the first, the last, the lowest
and the highest. A dark line through only those rows follows the same
top and bottom in every column as the full series. In the third column
the four kept rows are labelled first, highest, lowest and
last.](how-it-works_files/figure-html/m4-1.png)

For the figure each pixel column is a single bucket, so the kept rows
are easy to see. Of 1,000 rows, M4 keeps 19, and the dark line through
them has the same top and bottom in every column as the full series. On
a random walk of a million rows drawn 1,600 pixels wide, the default
keeps about 24,000. ggplot2 then trains its scales and draws the line
from those rows only.

The kept line is not pixel for pixel the same. ggplot2 draws
anti-aliased lines, whose edge pixels are partly inked, and in a dense,
noisy stretch some of that ink comes from the rows M4 dropped. For a
smooth line the difference is small: on a sine wave of a million rows,
0.16 percent of the pixels differed from
[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html),
by at most 2 levels of 255. For a noisy line it is not, so a noisy line
is drawn as an image instead
([below](#drawing-every-row-into-one-image)).

Steps, ribbons and areas use the same buckets with rules of their own;
stacked areas are reduced only when the groups share their x values.
Paths can double back, so
[`geom_path_fast()`](https://ian-flores.github.io/ggfast/reference/geom_path_fast.md)
keeps a row each time the path has moved a quarter of a pixel instead.

## Counting in Rust, finishing in ggplot2

A stat is the step of a layer that turns rows into what is drawn:
[`stat_bin()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html)
turns values into histogram bars,
[`stat_boxplot()`](https://ggplot2.tidyverse.org/reference/geom_boxplot.html)
turns them into boxes. In ggplot2 most of the time at 10 million rows
goes to the per-row work before the stat runs: evaluating, transforming
and splitting every value. The counting itself is a smaller part.

The binned, count, density and summary layers hand ggplot2 a few
stand-in rows per group and panel, chosen so that every scale sees the
same range and the same levels as with the full data. When the stat
runs, the part that touches every row runs in Rust, in parallel, and
ggplot2’s own stat code builds the result. The layer data is the same
table ggplot2 computes:

``` r

set.seed(3)
d <- data.frame(value = c(rnorm(1e5), rnorm(1e5, 2.5, 0.6)),
                group = rep(c("a", "b"), each = 1e5),
                site  = sample(c("north", "south"), 2e5, replace = TRUE))
p <- ggplot(d, aes(value, fill = group)) + facet_wrap(~site)

identical(layer_data(p + geom_histogram(bins = 50)),
          layer_data(p + geom_histogram_fast(bins = 50)))
#> [1] TRUE

p + geom_histogram_fast(bins = 50)
```

![Two histograms side by side, one per facet panel, north and south.
Each stacks two groups, a and b, in clay and sage, with a legend for
group. The plot is drawn with geom_histogram_fast and looks as
geom_histogram would draw
it.](how-it-works_files/figure-html/hist-1.png)

Because the stat’s result is ggplot2’s own table, everything after it is
ordinary ggplot2: stacking, dodging, scales, legends, facets and themes.
Counts, quantiles, minima and maxima are identical. Densities, means and
sums of non-integer weights are added in a different order, so they
agree to rounding. The benchmarks put the gain at 10 times for a
histogram of 10 million rows and 4 times for a boxplot of 5 groups.

## Drawing every row into one image

Some pictures need every row: a noisy line, where each wiggle adds ink,
or points drawn with a size or `alpha`, where each point adds to the
colour of the pixels it covers. For these the layer leaves the build to
ggplot2 and changes only the drawing. Instead of one grob per row, each
panel gets one image the size of the panel, drawn in Rust when ggplot2
draws the panel.

The drawing code is a port of the parts of Anti-Grain Geometry, the
library the ragg devices draw with, that outline a stroke and fill it.
So on ragg the image has the pixels
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
or
[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
would give. Any difference comes from how overlapping marks are added
up: ragg rounds every pixel to 8 bits after each mark, while the image
is composited in floating point.

![Three square panels. The first shows 30,000 translucent clay points
drawn by geom_point(), the second the same points drawn by
geom_point_fast(); the two look the same. The third panel shades each
pixel by how much the two images differ, from cream for no difference to
dark blue for the largest, 10 of 255 levels; the differences lie in the
dense parts of the cloud, where many translucent points
overlap.](how-it-works_files/figure-html/image-1.png)

In the figure, 30,000 points with `alpha = 0.1` differ by up to 10 of
255 levels, and only where points overlap; at that size the eye cannot
tell the two apart. Measured on larger tests against
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
on ragg at 72, 150 and 300 dpi, no pixel inside the panel differed by
more than 14 levels. For a line or path of one opaque colour the image
is
[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html)’s
pixel for pixel, apart from a one-level difference in pixels that are
exactly half covered by black. Opaque rects, tiles and bars give
identical images. Other devices anti-alias in their own way, so there
the image is close to their drawing rather than the same, and a vector
device (pdf, svg) gets an image in place of vector shapes.

Drawing every row costs more than drawing a reduced line, but far less
than a grob per row. A noisy line of 10 million rows takes 0.67 seconds
as an image, 0.19 seconds from its M4 rows, and 12.0 seconds with
[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html).
[`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
chooses for you: it draws a line as an image when its rows travel up and
down noticeably more than its M4 rows do, and from the M4 rows
otherwise. `raster = TRUE` or `FALSE` overrides the choice.

## Counts per pixel

A scatter plot of a million points mostly shows its own outline: the
points drawn last cover the ones below. With only x and y mapped,
[`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
therefore draws a different picture. It counts the points that land in
each device pixel and colours each pixel by its count, through the fill
scale, with a `count` legend.

![Two panels of the same 500,000 points. Left, drawn by geom_point(): a
solid clay disc in which no inner structure is visible. Right, drawn by
geom_point_fast() as counts per pixel on a log scale, with a count
legend: a broad core, a small tight cluster to its upper right and a
thin ring around both are
visible.](how-it-works_files/figure-html/counts-1.png)

The scales and legend are still ggplot2’s: the layer hands ggplot2 the
rows that hold the extremes of x and y, so the axes cover the data, and
one row for each distinct count, so the fill scale learns the range of
counts. To count in device pixels the layer needs to know where the
panel will fall, so it lays out a small copy of the plot off-screen
first, which costs about 50 milliseconds. The log colour scale in the
figure is an ordinary `scale_fill_gradientn(transform = "log10")`, added
as to any plot.

With a discrete `colour`, each pixel mixes its points’ colours in
proportion to their counts. With a numeric `colour`, each pixel shows
the mean of that variable over its points; `colour_fun` picks the
minimum, the maximum or the last value instead. Setting a `size`,
`alpha` or `shape` switches to drawing the points themselves, as in the
previous section. At 10 million rows the counts take 0.36 seconds
against 41.5 seconds for
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html).

## Reading DuckDB, Arrow and Parquet in batches

Wrap a database table or an Arrow dataset in
[`ggfast_source()`](https://ian-flores.github.io/ggfast/reference/ggfast_source.md)
and the layer reads only the columns the plot uses, a million rows at a
time. Counts per pixel, bins, counts and lines with `raster = FALSE`
combine the batches, so memory does not grow with the data. The other
layers read the columns they need into memory, with a message. Reading
in batches saves memory, not time: the source is read two or more times
per plot.

## What stays ggplot2’s

- Scales, including limits, transformations, `oob` and `na.value`. The
  images are drawn through the scales ggplot2 trained.
- Legends and guides. The only scale a layer adds is the `alpha` scale
  behind the `count` legend of a discrete colour, and only when you have
  not added one.
- Facets, free scales, themes,
  [`coord_cartesian()`](https://ggplot2.tidyverse.org/reference/coord_cartesian.html)
  limits and
  [`coord_flip()`](https://ggplot2.tidyverse.org/reference/coord_flip.html).
- The arguments: every fast layer takes the arguments of the ggplot2
  layer of the same name.

## When a layer falls back

A fast layer that meets something it does not handle hands the plot to
the stock ggplot2 layer, in most cases with a message that says why. The
plot is always right, only slower. Examples are a point shape drawn as a
letter, dashed segments, segments on a polar coord and boxplots with
weights. Each layer’s help page lists its cases. A line that cannot be
drawn as an image, for example because it is dashed, is drawn from its
M4 rows instead.

The fast layers rely on parts of ggplot2 4.0 that are not a public
interface. They are checked once per session; if a future ggplot2
changes them, the layers take slower paths that give the right picture,
with one warning. Layers switched on by
[`ggfast_enable()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
fall back silently.

## Limits

- Smooth lines, steps, ribbons, areas and reduced paths differ from
  ggplot2 in anti-aliased edge pixels. Ribbons and areas are never drawn
  as images.
- Stacked areas are reduced only when the groups share their x values
  and have one sign.
- A plain scatter plot shows counts per pixel, and a numeric colour
  alone shows its mean per pixel, not overlapping discs.
- Dense translucent points and overlapping strokes come out slightly
  different from ragg’s 8-bit compositing, up to 21 of 255 levels in the
  densest rug measured.
- On devices other than ragg an image is close to the device’s own
  drawing, not identical; on pdf and svg it is an image.
- Sums of non-integer weights can differ from ggplot2 in the last
  digits.
- Some layers gain little:
  [`geom_tile_fast()`](https://ian-flores.github.io/ggfast/reference/geom_rect_fast.md)
  about 1.5 times, and boxplots with many groups and outliers 1.3 times.
  [`geom_raster()`](https://ggplot2.tidyverse.org/reference/geom_tile.html)
  has no fast layer.
- Data sources are read in batches only for counts per pixel, bins,
  counts and lines with `raster = FALSE`.

The
[internals](https://ian-flores.github.io/ggfast/articles/internals.md)
give the exact rules for every layer, what each guarantees and how it
was measured.
