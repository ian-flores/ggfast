# Read plot data from DuckDB, a database or Arrow in batches

`ggfast_source()` wraps data that isn't a data frame so the fast layers
can read it in batches: a lazy dbplyr table (DuckDB or another DBI
backend), an Arrow Table, Dataset, RecordBatchReader or query, or the
path of a Parquet or CSV file. Use it as the plot's data or a layer's
`data`. Only the columns the plot uses are read.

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

These layers keep only per-batch results, so their memory doesn't grow
with the rows:
[`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
counts (no colour, or a discrete one), the binned and count layers, and
[`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
and
[`geom_step_fast()`](https://ian-flores.github.io/ggfast/reference/geom_step_fast.md)
with `raster = FALSE`. The plot is the one you'd get from the collected
data. Every other layer reads the columns it needs into memory, with a
message. Reading in batches saves memory, not time: the source is read
two or more times per plot.

The connection or file must still be open when the plot is printed.
ggplot2's own layers can't read a `ggfast_source()`, and
`ggplot(tbl(con, "table"))` without it collects the whole table first,
as ggplot2 always does. Without the nanoarrow package, DuckDB holds the
whole result in memory while it is read.

## Examples

``` r
library(ggplot2)
con <- DBI::dbConnect(duckdb::duckdb())
#> duckdb keeps downloaded extensions and secrets in a temporary directory:
#> ℹ /tmp/RtmpyHnlyb/duckdb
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
