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

|  | ggplot2 | ggfast |
|----|----|----|
| line, step | every row | first, last, lowest and highest row per bucket |
| ribbon, area | every row | first, last and the extremes of both edges per bucket |
| stacked area | every row | the same x positions for every group, from the extremes of every band boundary |
| path | every row | a row whenever the path has moved a quarter pixel; a dense path is drawn as an image |
| scatter | every row | a count per pixel, drawn as one image per panel |
| histogram, 2D bins, hexagons | every row | a few rows per group and panel; every row is counted in Rust |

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

## Steps

A step holds each value until the next row, then jumps. In one pixel
column it covers a single unbroken vertical span: from the lowest to the
highest value it takes there, including the value it brings in from the
left and the one it carries out to the right. With the default
`direction = "hv"` the value brought in is the last row of the bucket
before; with `"vh"` the value carried out is the first row of the next
bucket; with `"mid"` the jumps sit halfway between rows. M4 keeps every
bucket’s first, last, lowest and highest row, so it keeps all of these.
[`geom_step_fast()`](https://ian-flores.github.io/ggfast/reference/geom_step_fast.md)
therefore keeps the M4 rows and draws them with
[`geom_step()`](https://ggplot2.tidyverse.org/reference/geom_path.html):
every bucket spans exactly the same values and joins its neighbours at
the same place. Only inside a bucket, a quarter of a pixel wide by
default, does the reduced step hold its values over different stretches.
The tests check this exactly, bucket by bucket, for all three
directions.

![A noisy step function of 2,000 rows drawn light, with the step through
the rows M4 keeps from 25 buckets drawn dark on top. Within every bucket
the dark step reaches the same lowest and highest values as the light
one and joins the next bucket at the same
height.](how-it-works_files/figure-html/step-1.png)

## Ribbons and areas

The filled part of a ribbon in one pixel column is also one unbroken
span, from the lowest `ymin` to the highest `ymax` in that column. So
[`geom_ribbon_fast()`](https://ian-flores.github.io/ggfast/reference/geom_ribbon_fast.md)
keeps, per bucket, the first and last row and the rows with the lowest
and highest `ymin` and the lowest and highest `ymax`: up to six rows.
The fill spans the same range in every bucket, and each edge, drawn as
an outline, keeps the same rows as a line would. An area is a ribbon
from 0, so a single
[`geom_area_fast()`](https://ian-flores.github.io/ggfast/reference/geom_area_fast.md)
keeps the first, last, lowest and highest row.

Stacked areas need more care.
[`geom_area()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html)
first aligns the groups with
[`stat_align()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html),
which interpolates every group at every other group’s x values, and then
adds them up at each x with
[`position_stack()`](https://ggplot2.tidyverse.org/reference/position_stack.html).
The boundary between two bands is a running sum over the groups.
Reducing each group on its own and stacking afterwards would add values
from different x positions, and the stack would come out wrong.

When every group in a panel has the same x values (a long table of
several series over one time axis), all y values are finite and they
have one sign, the layer reduces the stack as a whole. It computes every
running sum, in the order
[`position_stack()`](https://ggplot2.tidyverse.org/reference/position_stack.html)
stacks the groups, and keeps for every group the same x positions: per
bucket the first and the last, and the positions where any running sum
is lowest or highest. Every band boundary then keeps its extremes as a
line does, and
[`stat_align()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html)
has nothing to interpolate. In every other case
[`geom_area_fast()`](https://ian-flores.github.io/ggfast/reference/geom_area_fast.md)
draws the full data, as
[`geom_area()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html)
does, and says why.

ggplot2 stacks one x position at a time, which is slow when there are
tens of thousands of them, as there are even after the reduction (and
[`stat_align()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html)
triples them). So after a reduced stack,
[`geom_area_fast()`](https://ian-flores.github.io/ggfast/reference/geom_area_fast.md)
also replaces
[`position_stack()`](https://ggplot2.tidyverse.org/reference/position_stack.html)
with a vectorised version that computes the same numbers. It is compared
with
[`position_stack()`](https://ggplot2.tidyverse.org/reference/position_stack.html)
on a small stack once per session and not used if the two disagree.

## Paths

[`geom_path()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
connects rows in data order, and x can go back and forth, so buckets
along x do not describe a path.
[`geom_path_fast()`](https://ian-flores.github.io/ggfast/reference/geom_path_fast.md)
walks each group in order with a small square, a quarter of a pixel
across each way by default, centred on the last row it kept. Rows inside
the square are dropped; the first row outside it is kept and becomes the
new centre. The last row before a break and at the end of the path is
always kept.

Every dropped stretch stays within the square of the row before it, and
the segment that replaces it starts at that row and ends at the first
row outside. So every point of the reduced path is within the square’s
diagonal of the full path, and the other way round: 0.35 pixels by
default. The number of rows kept depends on the length of the path,
about four per pixel it travels. A finely sampled path shrinks a lot; a
path whose rows are a pixel or more apart keeps nearly all of them.

Such a path, a random walk for example, is drawn as an image instead,
when the reduction would keep more than one row per 16 device pixels and
more than one row in 16. The layer keeps every row and, when the panel
is drawn, strokes the path into an image the size of the panel the way
ragg strokes a polyline: the outline of the stroke with its round joins
and caps is built with the same formulas as ragg’s graphics library
(AGG), filled with the same coverage arithmetic and clipped to the panel
in the same way. With ragg the image is therefore the one
[`geom_path()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
draws; the help page lists the few cases that differ by a level or two.
Different colours per group are drawn group by group in ggplot2’s order;
a colour that changes within a group, a dashed line, an arrow or a
non-round join is drawn from the reduced rows instead.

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

## Scatter plots: a continuous colour

With `colour` mapped to a numeric variable there is nothing to count:
the picture should show the variable. The layer keeps the transformed
positions and colour values of the build, and gives ggplot2 the rows
holding the x and y extremes and the smallest and largest colour value,
so the colour scale trains on the same range as with
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
and draws the same colourbar. When the panel is drawn, the layer reads
the panel’s position on the device, puts a grid of one cell per device
pixel over it and, in Rust, takes per cell the mean (or minimum,
maximum, or the value of the last row, `colour_fun`) of the colour
values of the points in it. Those summaries go through the plot’s own
colour scale, the object ggplot2 trained during the build, so limits,
`oob`, transformations, binned scales and `na.value` act as they do on
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)’s
points.

Two choices decide the picture. The summary is taken in the scale’s
transformed space, where ggplot2 does its own computing: on a log10
scale the mean colour is that of the geometric mean. Missing values (and
values the scale’s `oob` censors) do not enter the summary; a pixel
holding only missing values gets `na.value`. And a point counts in one
pixel only, while
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
draws a disc a few pixels across: the image is that of
`geom_point(shape = ".")`, which `colour_fun = "last"` reproduces pixel
for pixel at 72 dpi.

## Scatter plots: points with size and alpha

With `size`, `alpha`, `shape` or `stroke` set, the layer draws the
points themselves, again into one image per panel with one cell per
device pixel and again when the panel is drawn, so the cells are the
device’s pixels. It draws each point as ragg does. ragg draws a circle
as a polygon, with 4 to 64 vertices depending on the radius, fills it,
then strokes its outline with round joins, compositing fill and stroke
separately; the stroke is why translucent points have a slightly darker
rim. The layer computes the exact area of the filled polygon and of the
stroke inside each pixel, for 32 by 32 positions of the centre within a
pixel (16 by 16 for points over 24 px in radius), and stamps those
tables for every point.

Points are composited in data order with source-over, in floating point.
For one colour that is the closed form `1 - prod(1 - alpha * coverage)`,
which for `n` points fully covering a pixel is `1 - (1 - alpha)^n`. For
several colours the order is kept too, by drawing horizontal bands of
the image in parallel, each band going through its points in data order.
ragg instead rounds every pixel to 8 bits after each point, which makes
dense translucent regions stop short of their exact value (200 points
with `alpha = 0.01` reach 213 of 255 levels of ink in ragg, 231 here,
exactly 231.1 in theory). Apart from that and anti-aliased edges, the
two agree: no pixel inside the panel differs by more than 14 levels in
the tests, and the total ink of isolated points by at most 0.11 percent.
Pixels on the panel’s edge can differ more, because ragg clips each
point there separately and the image only once.

A numeric colour, a mapped `size` and a mapped `alpha` are mapped
through the plot’s trained scales when the panel is drawn, once per row
(the scale’s own `map()`, so limits, `oob`, transformations and
`na.value` are those of
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)),
and every point is drawn in its own colour, size and alpha, still in
data order. A panel with at most 16 distinct sizes gets one footprint
table per size. With more, each point is rasterised on its own at its
exact centre and radius, by accumulating the signed area each polygon
edge sweeps in each pixel (the same areas as the tables, without the
centre steps). Mapped shapes, strokes and fills are drawn by
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
itself.

## Measuring the panel

For one bin per pixel the layer has to know how large each panel will
be, after the axes, legends, titles and facet strips take their share of
the device. By default (`bins = "panel"`) it lays out a tiny copy of the
plot on an off-screen device of the same size: the same theme, scales,
facets and legend, with large layers replaced by a sample of their rows.
It then reads where each panel’s edges fall on the device and bins over
the pixels the panel touches, the partly covered ones at its edges
included, so each cell is one device pixel. This costs about 50
milliseconds per layout, plus about 35 for each extra panel.

The copy is laid out on a device of the same kind, so text is measured
with the same fonts: an in-memory ragg device for ragg, the same cairo
device writing to no file for png, svg and cairo_pdf on cairo, an
off-screen Quartz device for Quartz, and `pdf(NULL)` for anything else.
The count legend depends on the counts, and its width on the labels of
their range, so when the counts at the measured size would change the
legend’s labels the copy is laid out again (at most three times). The
size can alternate between two values (counts 1 to 10 give labels up to
10.0 and a narrower panel, where the largest count is 9, whose labels
make the panel wider again); the layer then keeps the size whose counts
lie within its legend and trains the legend on that legend’s whole
range.

When the panel is drawn, the layer reads its pixels again. If they are
not the ones measured, because the plot is drawn at another size or the
device laid out text differently than the copy, it bins the panel’s rows
again for the drawn pixels. The image is not scaled; the legend is the
one from the build, and cells with more points than its maximum get the
maximum’s colour.

`bins = "estimate"` skips the measurement and uses about 90 percent of
the device size divided by the facet layout. `bins = c(w, h)` sets the
grid yourself.

## Histograms, 2D bins and hexagons

The binned layers do not reduce what is drawn:
[`geom_histogram_fast()`](https://ian-flores.github.io/ggfast/reference/geom_histogram_fast.md),
[`geom_freqpoly_fast()`](https://ian-flores.github.io/ggfast/reference/geom_freqpoly_fast.md),
[`geom_bin_2d_fast()`](https://ian-flores.github.io/ggfast/reference/geom_bin_2d_fast.md)
and
[`geom_hex_fast()`](https://ian-flores.github.io/ggfast/reference/geom_hex_fast.md)
give the same layer data as
[`geom_histogram()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html),
[`geom_freqpoly()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html),
[`geom_bin_2d()`](https://ggplot2.tidyverse.org/reference/geom_bin_2d.html)
and
[`geom_hex()`](https://ggplot2.tidyverse.org/reference/geom_hex.html). A
frequency polygon is the histogram’s stat drawn as a line, so
[`geom_freqpoly_fast()`](https://ian-flores.github.io/ggfast/reference/geom_freqpoly_fast.md)
uses the histogram’s fast stat unchanged. What they save is ggplot2’s
per-row work before its stat runs: evaluating the aesthetics,
transforming and mapping every value, and splitting the data by group,
which at 10 million rows takes most of the 2 to 3 seconds such a plot
needs. ggplot2’s own counting
([`cut()`](https://rdrr.io/r/base/cut.html) and
[`tapply()`](https://rdrr.io/r/base/tapply.html)) is a smaller part.

Each layer works in two steps.

**Before ggplot2 sees the data**, the layer evaluates the binned
positions (x for a histogram, x and y otherwise), applies the scale’s
transformation (for example log10) and splits the rows into cells: one
per combination of group, discrete aesthetics and facet panel. The
positions of all rows are kept on the side. ggplot2 gets a few stand-in
rows per cell: the rows with the cell’s lowest and highest positions, so
every scale is trained on exactly the same range and the same levels;
every row with a missing or infinite position, so ggplot2 removes and
reports the same rows; and, with weights, the first row whose weight
differs from the cell’s first, so ggplot2 warns about a dropped weight
exactly when it would. Each stand-in row carries its cell number in a
hidden column.

**When the stat runs**, the scales are trained, so the bins are known.
The stat is ggplot2’s own
([`stat_bin()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html),
[`stat_bin_2d()`](https://ggplot2.tidyverse.org/reference/geom_bin_2d.html)
or
[`stat_bin_hex()`](https://ggplot2.tidyverse.org/reference/geom_hex.html))
with its compute step replaced: it computes the breaks with the same
arithmetic as ggplot2 (including the small fuzz ggplot2 adds to every
break, so that values on a break fall in the same bin), counts the
stored positions of the group’s cells in Rust, in parallel, and builds
the same columns from the counts with the same R expressions as ggplot2
(`count`, `density`, `ncount`, `ndensity`, `width`, …). From there on it
is ordinary ggplot2: positions such as stacking and dodging, scales,
legends and the stock geoms.

Several checks keep this exact. At every build, the stat asks ggplot2’s
own
[`stat_bin()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html)
for the bins of the two ends of the scale range and compares every bin
centre and width with its own; if one differs, ggplot2’s code bins that
group, with a message. It also checks that every stand-in row reaches it
with the value the reduction computed for it, and stops with an error if
not. Once per session, the layer data of a few small plots is compared
with ggplot2’s; if they differ, the fast layers are the ggplot2 layers.

Hexagons come from the hexbin package in ggplot2.
[`geom_hex_fast()`](https://ian-flores.github.io/ggfast/reference/geom_hex_fast.md)
computes hexbin’s lattice in R and assigns rows to hexagons in Rust with
the same arithmetic as hexbin’s Fortran code, including its
single-precision constants. Which of two hexagons gets a point on their
common edge depends on whether the compiler fuses a multiply and an add;
the layer does what the compilers usually do on each platform (fused on
arm64, not on x86).

Cases the reduction does not model, such as scale limits
([`xlim()`](https://ggplot2.tidyverse.org/reference/lims.html)),
function-valued `bins`, `binwidth` or `breaks`, or a continuous `fill`,
are left to ggplot2 up to the stat, which then counts the full data in
Rust.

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
  falls back to `geom_line(stat = "m4")`,
  [`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
  to
  [`geom_point_raster()`](https://ian-flores.github.io/ggfast/reference/geom_point_raster.md)
  and the other layers to their ggplot2 layer, which give the right
  picture more slowly (and without the count legend), with one warning.
- **Non-linear coordinates.** With
  [`coord_polar()`](https://ggplot2.tidyverse.org/reference/coord_radial.html)
  or
  [`coord_transform()`](https://ggplot2.tidyverse.org/reference/coord_transform.html),
  the line-family layers draw the full data, so they are correct but no
  faster.
- **Lines are not pixel-identical** to
  [`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html),
  as described above, and the same holds for steps, ribbons, areas and
  paths. Each layer’s help page gives what was measured against the
  ggplot2 layer.
- **Stacked areas** are reduced only when the groups share their x
  values and have one sign; other stacks, and
  [`position_fill()`](https://ggplot2.tidyverse.org/reference/position_stack.html),
  are drawn in full.
- **Scatter aesthetics.** The count image uses x, y and a discrete
  colour with up to 64 levels; a numeric colour alone gives a per-pixel
  summary; set `size`, `alpha`, `shape` (16, 19, 20, `"."`) and
  `stroke`, or a mapped `size` or `alpha`, give the points themselves
  (with a numeric colour, each point in its own colour). Mapped `shape`,
  `stroke` or `fill`, other shapes, and sizes or alphas that are neither
  numeric nor discrete are drawn by
  [`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
  itself, with a message.
- **Binned layers and weights.** Sums of non-integer weights are added
  in a different order than in ggplot2 (which adds in extended precision
  on x86), so they can differ in the last digits. Counts and integer
  weights are exact.
