# Read plot data from DuckDB, a database or Arrow in batches

`ggfast_source()` wraps data that is not an R data frame so that the
fast layers can read it in batches of rows: a lazy table from dbplyr
(`dplyr::tbl(con, "table")` on DuckDB or another DBI backend, also after
[`filter()`](https://rdrr.io/r/stats/filter.html) or `mutate()`), an
Arrow Table, Dataset, RecordBatchReader or Arrow dplyr query, or the
path of a Parquet or CSV file. Use it as the plot's data,
`ggplot(ggfast_source(x), aes(...))`, or as a fast layer's `data`. The
fast layers also take a lazy table or an Arrow object as `data`
directly.

## Usage

``` r
ggfast_source(x, engine = c("auto", "duckdb", "arrow"), batch_size = 1e+06)
```

## Arguments

- x:

  A lazy table (`tbl_lazy`, from dbplyr), an Arrow `Table`,
  `RecordBatch`, `Dataset`, `RecordBatchReader` or `arrow_dplyr_query`,
  the path of a Parquet file, a directory of Parquet files or a CSV
  file, or a `ggfast_source`.

- engine:

  For a path: read it with `"duckdb"` (DuckDB's `read_parquet()` /
  `read_csv_auto()`, through DBI and dbplyr) or `"arrow"`
  ([`arrow::open_dataset()`](https://arrow.apache.org/docs/r/reference/open_dataset.html)).
  `"auto"` uses DuckDB if it is installed, else arrow.

- batch_size:

  Number of rows per batch.

## Value

An object of class `ggfast_source`, to be used as plot or layer data.

## Details

`ggplot(tbl(con, "table"))` without `ggfast_source()` is ggplot2's own
behaviour: it reads the whole table into a data frame first.

A plot of a source reads it when the plot is built, and the count image
of
[`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
reads it again when the panel is drawn, to bin it at its drawn size. So
the connection, or the file, must still be open when the plot is printed
or saved: a plot printed after
[`DBI::dbDisconnect()`](https://dbi.r-dbi.org/reference/dbDisconnect.html)
fails.

## What is read in batches

Only the columns that the layer's aesthetics and the facets refer to are
read. These layers read the source in batches of `batch_size` rows and
keep only per-batch results, so their memory use does not grow with the
number of rows:

- [`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
  when it draws counts per pixel (no colour, or a discrete colour
  mapped);

- [`geom_histogram_fast()`](https://ian-flores.github.io/ggfast/reference/geom_histogram_fast.md),
  [`geom_freqpoly_fast()`](https://ian-flores.github.io/ggfast/reference/geom_freqpoly_fast.md),
  [`geom_bin_2d_fast()`](https://ian-flores.github.io/ggfast/reference/geom_bin_2d_fast.md),
  [`geom_hex_fast()`](https://ian-flores.github.io/ggfast/reference/geom_hex_fast.md),
  [`geom_bar_fast()`](https://ian-flores.github.io/ggfast/reference/geom_bar_fast.md)
  and
  [`geom_count_fast()`](https://ian-flores.github.io/ggfast/reference/geom_count_fast.md);

- [`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
  and
  [`geom_step_fast()`](https://ian-flores.github.io/ggfast/reference/geom_step_fast.md)
  with `raster = FALSE` (their M4 rows).

Groups, facets and discrete colours work as with a data frame. The layer
data, scales, legends and labels are those of the same plot of the
collected data: counts are identical, and sums of non-integer weights
can differ in the last bits (they are added in another order). The
source is read two or three times per plot (a first pass for ranges and
groups, then the counts;
[`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
reads it again when the panel's pixel grid changes).

Everything else reads the columns it needs into one data frame and then
runs as usual, with a message saying so: the other fast layers (density,
area, ribbon, path, summaries),
[`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
drawing every point (size, alpha, shape or stroke set, a continuous
colour),
[`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
and
[`geom_step_fast()`](https://ian-flores.github.io/ggfast/reference/geom_step_fast.md)
with `raster = NA` (the default: deciding whether a line is noisy needs
all its rows) or `TRUE`, and aesthetics or facets whose expressions may
depend on other rows (anything beyond column names, constants,
arithmetic, comparisons and elementwise functions such as
[`log()`](https://rdrr.io/r/base/Log.html) or
[`sqrt()`](https://rdrr.io/r/base/MathFun.html)). ggplot2's own layers
cannot read a `ggfast_source()`; give them their own data.

Row order is the order in which the source returns rows. For files and
tables that is the stored order; for a query, the order its engine
returns, which is also what `collect()` gives.

Batches from DuckDB and other DBI backends are fetched as Arrow arrays
through
[`DBI::dbFetchArrowChunk()`](https://dbi.r-dbi.org/reference/dbFetchArrowChunk.html),
which needs the nanoarrow package; without it the rows are fetched with
[`DBI::dbFetch()`](https://dbi.r-dbi.org/reference/dbFetch.html), and
DuckDB then holds the whole result in memory (a message says so). A
RecordBatchReader can be read only once, so `ggfast_source()` reads it
into an Arrow Table (Arrow memory, not R vectors) first.

## Examples

``` r
library(ggplot2)
con <- DBI::dbConnect(duckdb::duckdb())
#> duckdb keeps downloaded extensions and secrets in a temporary directory:
#> ℹ /tmp/Rtmplv4R6U/duckdb
#> This is removed when the R session ends.
#> • Extensions are re-downloaded each session.
#> • Secrets are lost.
#> ℹ Run duckdb(shared_home = TRUE) (or create ~/.duckdb) to keep them (suitable for most users).
#> ℹ Run duckdb(shared_home = FALSE) to accept the temporary directory (and silence this message).
#> ℹ See ?duckdb_storage for details and alternatives.
set.seed(1)
DBI::dbWriteTable(con, "pts", data.frame(x = rnorm(1e5), y = rnorm(1e5),
                                        g = sample(c("a", "b"), 1e5, TRUE)))
src <- ggfast_source(dplyr::tbl(con, "pts"))
src
#> <ggfast_source> lazy table on duckdb_connection
#> Columns: x <numeric>, y <numeric>, g <character>
#> Read in batches of 1,000,000 rows

# counts per pixel, read in batches
ggplot(src, aes(x, y)) + geom_point_fast()


# a histogram per facet panel, read in batches
ggplot(src, aes(x)) + geom_histogram_fast(bins = 50) + facet_wrap(~g)


# the same layer data as the plot of the collected table
df <- dplyr::collect(dplyr::tbl(con, "pts"))
all.equal(layer_data(ggplot(src, aes(x)) + geom_histogram_fast(bins = 50)),
          layer_data(ggplot(df, aes(x)) + geom_histogram_fast(bins = 50)))
#> [1] TRUE

# a Parquet file
path <- tempfile(fileext = ".parquet")
DBI::dbExecute(con, paste0("COPY pts TO '", path, "' (FORMAT parquet)"))
#> [1] 1e+05
ggplot(ggfast_source(path), aes(x, y)) + geom_bin_2d_fast()
#> `stat_bin2d()` using `bins = 30`. Pick better value `binwidth`.
```
