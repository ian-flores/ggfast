# Data sources: plot data that is not an R data frame.
#
# ggfast_source() wraps a lazy dbplyr table (DuckDB or another DBI
# backend), an Arrow Table / Dataset / query / RecordBatchReader, or a path
# to a Parquet or CSV file. The object is a zero-length list with the
# source in an attribute. ggplot2 passes it through unchanged as plot or
# layer data (fortify() method below; ggplot2's unrowname() leaves an object
# without dimnames alone), so a fast layer's setup_layer() receives it
# instead of a data frame. There each fast layer either
#   * reads the source in batches of rows and merges per-batch reductions
#     (the count image of geom_point_fast(), the binned and count layers,
#     the M4 rows of geom_line_fast() / geom_step_fast() with raster =
#     FALSE), or
#   * reads the columns it needs into one data frame, with one message, and
#     runs its in-memory path (every other layer and case).
# Only the columns the layer's aesthetics and the facets refer to are read.
# Aesthetics are evaluated per batch in R, so a batch-wise path is only taken
# when every mapped expression works row by row (see source_rowwise()); an
# expression such as x - mean(x) makes the layer read all rows first.

# ---------------------------------------------------------------------------
# Constructor and methods
# ---------------------------------------------------------------------------

#' Read plot data from DuckDB, a database or Arrow in batches
#'
#' `ggfast_source()` wraps data that is not an R data frame so that the
#' fast layers can read it in batches of rows: a lazy table from dbplyr
#' (`dplyr::tbl(con, "table")` on DuckDB or another DBI backend, also after
#' `filter()` or `mutate()`), an Arrow Table, Dataset, RecordBatchReader or
#' Arrow dplyr query, or the path of a Parquet or CSV file. Use it as the
#' plot's data, `ggplot(ggfast_source(x), aes(...))`, or as a fast layer's
#' `data`. The fast layers also take a lazy table or an Arrow object as
#' `data` directly.
#'
#' `ggplot(tbl(con, "table"))` without `ggfast_source()` is ggplot2's own
#' behaviour: it reads the whole table into a data frame first.
#'
#' A plot of a source reads it when the plot is built, and the count image
#' of [geom_point_fast()] reads it again when the panel is drawn, to bin it
#' at its drawn size. So the connection, or the file, must still be open
#' when the plot is printed or saved: a plot printed after
#' `DBI::dbDisconnect()` fails.
#'
#' @section What is read in batches:
#' Only the columns that the layer's aesthetics and the facets refer to are
#' read. These layers read the source in batches of `batch_size` rows and
#' keep only per-batch results, so their memory use does not grow with the
#' number of rows:
#'
#' * [geom_point_fast()] when it draws counts per pixel (no colour, or a
#'   discrete colour mapped);
#' * [geom_histogram_fast()], [geom_freqpoly_fast()], [geom_bin_2d_fast()],
#'   [geom_hex_fast()], [geom_bar_fast()] and [geom_count_fast()];
#' * [geom_line_fast()] and [geom_step_fast()] with `raster = FALSE` (their
#'   M4 rows).
#'
#' Groups, facets and discrete colours work as with a data frame. The
#' layer data, scales, legends and labels are those of the same plot of the
#' collected data: counts are identical, and sums of non-integer weights can
#' differ in the last bits (they are added in another order). The source is
#' read two or three times per plot (a first pass for ranges and groups,
#' then the counts; [geom_point_fast()] reads it again when the panel's
#' pixel grid changes).
#'
#' Everything else reads the columns it needs into one data frame and then
#' runs as usual, with a message saying so: the other fast layers (density,
#' area, ribbon, path, summaries), [geom_point_fast()] drawing every point
#' (size, alpha, shape or stroke set, a continuous colour),
#' [geom_line_fast()] and [geom_step_fast()] with `raster = NA` (the default:
#' deciding whether a line is noisy needs all its rows) or `TRUE`, and
#' aesthetics or facets whose expressions may depend on other rows (anything
#' beyond column names, constants, arithmetic, comparisons and elementwise
#' functions such as `log()` or `sqrt()`). ggplot2's own layers cannot read a
#' `ggfast_source()`; give them their own data.
#'
#' Row order is the order in which the source returns rows. For files and
#' tables that is the stored order; for a query, the order its engine
#' returns, which is also what `collect()` gives.
#'
#' Batches from DuckDB and other DBI backends are fetched as Arrow arrays
#' through [DBI::dbFetchArrowChunk()], which needs the nanoarrow package;
#' without it the rows are fetched with [DBI::dbFetch()], and DuckDB then
#' holds the whole result in memory (a message says so). A
#' RecordBatchReader can be read only once, so `ggfast_source()` reads it
#' into an Arrow Table (Arrow memory, not R vectors) first.
#'
#' @param x A lazy table (`tbl_lazy`, from dbplyr), an Arrow `Table`,
#'   `RecordBatch`, `Dataset`, `RecordBatchReader` or `arrow_dplyr_query`,
#'   the path of a Parquet file, a directory of Parquet files or a CSV file,
#'   or a `ggfast_source`.
#' @param engine For a path: read it with `"duckdb"` (DuckDB's
#'   `read_parquet()` / `read_csv_auto()`, through DBI and dbplyr) or
#'   `"arrow"` (`arrow::open_dataset()`). `"auto"` uses DuckDB if it is
#'   installed, else arrow.
#' @param batch_size Number of rows per batch.
#' @return An object of class `ggfast_source`, to be used as plot or layer
#'   data.
#' @examplesIf requireNamespace("duckdb", quietly = TRUE) && requireNamespace("dbplyr", quietly = TRUE)
#' \dontshow{.old_theme <- ggplot2::theme_set(ggplot2::theme_minimal() +
#'   ggplot2::theme(
#'     plot.background = ggplot2::element_rect(fill = "#fbf6ec", colour = NA),
#'     panel.background = ggplot2::element_rect(fill = "#f4ecdc", colour = NA),
#'     panel.grid.major = ggplot2::element_line(colour = "#e8dcc4"),
#'     panel.grid.minor = ggplot2::element_blank(),
#'     text = ggplot2::element_text(colour = "#2b1f12"),
#'     axis.text = ggplot2::element_text(colour = "#6b5a45"),
#'     strip.text = ggplot2::element_text(colour = "#2b1f12", hjust = 0),
#'     geom = ggplot2::element_geom(ink = "#bf5a36", paper = "#fbf6ec"),
#'     palette.fill.continuous = c("#eadbbd", "#d4a03c", "#bf5a36", "#5a2a1c")))}
#' library(ggplot2)
#' con <- DBI::dbConnect(duckdb::duckdb())
#' set.seed(1)
#' DBI::dbWriteTable(con, "pts", data.frame(x = rnorm(1e5), y = rnorm(1e5),
#'                                         g = sample(c("a", "b"), 1e5, TRUE)))
#' src <- ggfast_source(dplyr::tbl(con, "pts"))
#' src
#'
#' # counts per pixel, read in batches
#' ggplot(src, aes(x, y)) + geom_point_fast()
#'
#' # a histogram per facet panel, read in batches
#' ggplot(src, aes(x)) + geom_histogram_fast(bins = 50) + facet_wrap(~g)
#'
#' # the same layer data as the plot of the collected table
#' df <- dplyr::collect(dplyr::tbl(con, "pts"))
#' all.equal(layer_data(ggplot(src, aes(x)) + geom_histogram_fast(bins = 50)),
#'           layer_data(ggplot(df, aes(x)) + geom_histogram_fast(bins = 50)))
#'
#' # a Parquet file
#' path <- tempfile(fileext = ".parquet")
#' DBI::dbExecute(con, paste0("COPY pts TO '", path, "' (FORMAT parquet)"))
#' ggplot(ggfast_source(path), aes(x, y)) + geom_bin_2d_fast()
#' \dontshow{ggplot2::theme_set(.old_theme)}
#' @export
ggfast_source <- function(x, engine = c("auto", "duckdb", "arrow"), batch_size = 1e6) {
  if (is_ggfast_source(x)) return(x)
  engine <- match.arg(engine)
  if (!is.numeric(batch_size) || length(batch_size) != 1L || is.na(batch_size) ||
      batch_size < 1) {
    cli::cli_abort("{.arg batch_size} must be a positive number.")
  }
  env <- new.env(parent = emptyenv())
  env$batch_size <- as.integer(min(batch_size, .Machine$integer.max))
  if (is.character(x)) {
    source_from_path(env, x, engine)
  } else if (inherits(x, "tbl_lazy")) {
    source_need(c("DBI", "dplyr", "dbplyr"), "read a lazy table")
    env$kind <- "dbi"
    env$obj <- x
  } else if (inherits(x, "RecordBatchReader")) {
    source_need("arrow", "read a RecordBatchReader")
    cli::cli_inform(c(
      "A RecordBatchReader can be read only once; {.fn ggfast_source} reads it into an Arrow Table.",
      "i" = "The Table is held in Arrow memory, not as R vectors."))
    env$kind <- "arrow"
    env$obj <- arrow::as_arrow_table(x)
  } else if (inherits(x, c("ArrowTabular", "Dataset", "arrow_dplyr_query"))) {
    source_need("arrow", "read Arrow data")
    env$kind <- "arrow"
    env$obj <- x
  } else {
    cli::cli_abort(c(
      "{.arg x} must be a lazy table, an Arrow object or a file path, not {.obj_type_friendly {x}}.",
      "i" = "A data frame needs no {.fn ggfast_source}: give it to {.fn ggplot} directly."))
  }
  env$ptype <- source_df(source_ptype(env))
  structure(list(), class = "ggfast_source", ggfast_source = env)
}

is_ggfast_source <- function(x) inherits(x, "ggfast_source")

# Turns a lazy table or Arrow object given as a fast layer's `data` into a
# source (layer() would otherwise fortify(), i.e. collect, it).
source_arg <- function(data) {
  if (inherits(data, c("tbl_lazy", "ArrowTabular", "Dataset", "arrow_dplyr_query",
                       "RecordBatchReader"))) {
    return(ggfast_source(data))
  }
  data
}

source_env <- function(x) attr(x, "ggfast_source", exact = TRUE)

source_names <- function(x) names(source_env(x)$ptype)

source_need <- function(pkgs, what) {
  miss <- pkgs[!vapply(pkgs, requireNamespace, logical(1), quietly = TRUE)]
  if (length(miss)) {
    cli::cli_abort("{.fn ggfast_source} needs the {.pkg {miss}} package{?s} to {what}.")
  }
  invisible()
}

source_from_path <- function(env, path, engine) {
  if (length(path) != 1L || is.na(path)) cli::cli_abort("{.arg x} must be one path.")
  path <- path.expand(path)
  is_dir <- dir.exists(path)
  if (!is_dir && !file.exists(path) && !grepl("[*?]", path)) {
    cli::cli_abort("File {.file {path}} does not exist.")
  }
  fmt <- if (!is_dir && grepl("[.]csv([.]gz)?$", path, ignore.case = TRUE)) "csv" else "parquet"
  duck_ok <- all(vapply(c("duckdb", "DBI", "dplyr", "dbplyr"), requireNamespace,
                        logical(1), quietly = TRUE))
  if (engine == "auto") {
    engine <- if (duck_ok) "duckdb" else if (requireNamespace("arrow", quietly = TRUE)) "arrow" else
      cli::cli_abort("Reading a file needs duckdb (with DBI, dplyr and dbplyr) or arrow.")
  }
  env$path <- path
  if (engine == "duckdb") {
    source_need(c("duckdb", "DBI", "dplyr", "dbplyr"), "read a file with DuckDB")
    args <- if ("shared_home" %in% names(formals(duckdb::duckdb))) list(shared_home = FALSE)
    con <- DBI::dbConnect(do.call(duckdb::duckdb, args))
    env$con <- con
    reg.finalizer(env, function(e) {
      try(DBI::dbDisconnect(e$con, shutdown = TRUE), silent = TRUE)
    }, onexit = TRUE)
    target <- if (is_dir) file.path(path, "**", "*.parquet") else path
    fn <- if (fmt == "csv") "read_csv_auto" else "read_parquet"
    sql <- paste0("SELECT * FROM ", fn, "(", DBI::dbQuoteString(con, target), ")")
    env$kind <- "dbi"
    env$obj <- dplyr::tbl(con, dplyr::sql(sql))
  } else {
    source_need("arrow", "read a file with arrow")
    env$kind <- "arrow"
    env$obj <- arrow::open_dataset(path, format = fmt)
  }
  invisible()
}

# A plain data.frame (no tibble class) of a batch or a collected result.
source_df <- function(x) {
  x <- as.data.frame(x)
  if (!identical(class(x), "data.frame")) class(x) <- "data.frame"
  x
}

# Batch columns with the classes collect() gives (the source's ptype):
# Arrow arrays fetched from DBI turn DuckDB ENUMs into character vectors,
# collect() into factors; time zones can differ in the same way.
source_conform <- function(df, ptype) {
  for (nm in intersect(names(df), names(ptype))) {
    p <- ptype[[nm]]
    v <- df[[nm]]
    if (is.factor(p) && !is.factor(v)) {
      df[[nm]] <- factor(as.character(v), levels = levels(p))
    } else if (inherits(p, "POSIXct") && inherits(v, "POSIXct") &&
               !identical(attr(p, "tzone"), attr(v, "tzone"))) {
      attr(v, "tzone") <- attr(p, "tzone")
      df[[nm]] <- v
    }
  }
  df
}

source_ptype <- function(env) {
  obj <- env$obj
  if (env$kind == "dbi") return(dplyr::collect(utils::head(obj, 0L)))
  if (inherits(obj, "ArrowTabular")) return(as.data.frame(obj$Slice(0L, 0L)))
  as.data.frame(arrow::as_arrow_table(utils::head(obj, 0L)))
}

#' @export
print.ggfast_source <- function(x, ...) {
  env <- source_env(x)
  what <- switch(env$kind,
    dbi = paste0("lazy table on ", class(dbplyr::remote_con(env$obj))[1]),
    arrow = paste0("Arrow ", class(env$obj)[1]))
  cat("<ggfast_source> ", what, if (!is.null(env$path)) paste0(" (", env$path, ")"), "\n",
      sep = "")
  pt <- env$ptype
  cat("Columns: ", paste0(names(pt), " <", vapply(pt, function(v) class(v)[1], ""), ">",
                          collapse = ", "), "\n", sep = "")
  cat("Read in batches of ", format(env$batch_size, big.mark = ","), " rows\n", sep = "")
  invisible(x)
}

#' @export
format.ggfast_source <- function(x, ...) "<ggfast_source>"

#' @exportS3Method utils::str
str.ggfast_source <- function(object, ...) {
  cat("<ggfast_source> with columns", paste(source_names(object), collapse = ", "), "\n")
  invisible()
}

#' @exportS3Method ggplot2::fortify
fortify.ggfast_source <- function(model, data, ...) {
  # contract C20 (compat-ggplot2.R): if ggplot2 cannot carry the source to
  # the layers, read it whole, as ggplot2 does for a lazy table
  if (is.null(source_env(model)) || compat_source_ok()) return(model)
  cli::cli_inform(c(
    "{.fn ggfast_source} reads every row into a data frame with this ggplot2.",
    "i" = .ggfast_state$source_why %||% "contract check failed"))
  source_collect(model, source_names(model))
}

# ggplot2 asks a layer's data for its dimensions (empty()) only after
# setup_layer(); a fast layer has replaced the source by a data frame by
# then. A source reaching that point is the data of a layer that cannot read
# it, so say that instead of ggplot2's generic error.
#' @export
dim.ggfast_source <- function(x) {
  cli::cli_abort(c(
    "Only ggfast's fast layers can read a {.fn ggfast_source}; it has no dimensions.",
    "i" = "If a ggplot2 layer of a plot gets it as data, give that layer its own data,",
    " " = "e.g. {.code data = dplyr::collect(...)}."),
    call = NULL)
}

# ---------------------------------------------------------------------------
# Reading
# ---------------------------------------------------------------------------

# The columns to read (in the source's order; at least one).
source_cols <- function(src, cols) {
  nm <- source_names(src)
  cols <- nm[nm %in% cols]
  if (!length(cols)) cols <- nm[1]
  cols
}

# Calls fun(batch, offset) for consecutive batches of at most batch_size rows
# of the columns `cols`; offset is the number of rows before the batch.
# Returns the number of rows. Warnings raised by `fun` are given once per
# distinct message (`warn = TRUE`, the first pass over the source) or not at
# all (later passes, which evaluate the same aesthetics again), so a plot
# warns as often as the same plot of a data frame.
source_scan <- function(src, cols, fun, warn = TRUE) {
  seen <- character()
  n <- withCallingHandlers(source_scan_(src, cols, fun), warning = function(w) {
    msg <- conditionMessage(w)
    if (!warn || msg %in% seen) {
      invokeRestart("muffleWarning")
    }
    seen <<- c(seen, msg)
  })
  if (n <= .Machine$integer.max) as.integer(n) else n
}

source_scan_ <- function(src, cols, fun) {
  env <- source_env(src)
  cols <- source_cols(src, cols)
  bs <- env$batch_size
  off <- 0
  emit <- function(df) {
    df <- source_conform(source_df(df), env$ptype)
    n <- nrow(df)
    if (!n) return(invisible())
    if (n <= bs) {
      fun(df, off)
      off <<- off + n
      return(invisible())
    }
    for (s in seq(1, n, by = bs)) {
      e <- min(n, s + bs - 1)
      fun(vctrs::vec_slice(df, s:e), off)
      off <<- off + (e - s + 1)
    }
    invisible()
  }
  if (env$kind == "dbi") {
    tb <- dplyr::select(env$obj, dplyr::all_of(cols))
    con <- dbplyr::remote_con(tb)
    sql <- as.character(dbplyr::sql_render(tb))
    if (source_dbi_arrow()) {
      res <- DBI::dbSendQueryArrow(con, sql)
      on.exit(DBI::dbClearResult(res), add = TRUE)
      repeat {
        chunk <- DBI::dbFetchArrowChunk(res, chunk_size = bs)
        df <- as.data.frame(chunk)
        if (!nrow(df)) break
        emit(df)
      }
    } else {
      if (inherits(con, "duckdb_connection")) {
        inform_once("source_no_nanoarrow", paste(
          "Without the {.pkg nanoarrow} package, DuckDB holds the whole query",
          "result in memory while {.fn ggfast_source} reads it in batches."))
      }
      res <- DBI::dbSendQuery(con, sql)
      on.exit(DBI::dbClearResult(res), add = TRUE)
      repeat {
        df <- DBI::dbFetch(res, n = bs)
        if (!nrow(df)) break
        emit(df)
        if (DBI::dbHasCompleted(res)) break
      }
    }
    return(off)
  }
  obj <- env$obj
  if (inherits(obj, "ArrowTabular")) {
    tab <- obj[, cols]
    n <- tab$num_rows
    s <- 0
    while (s < n) {
      len <- min(bs, n - s)
      emit(as.data.frame(tab$Slice(s, len)))
      s <- s + len
    }
    return(off)
  }
  if (source_parquet_files(obj, cols)) {
    # Parquet files: row group by row group, without memory-mapping the
    # files (arrow's scanner maps them, and the mapped pages count as the
    # process's memory)
    for (f in obj$files) {
      r <- arrow::ParquetFileReader$create(f, mmap = FALSE)
      idx <- match(cols, names(r$GetSchema())) - 1L
      for (g in seq_len(r$num_row_groups) - 1L) emit(as.data.frame(r$ReadRowGroup(g, idx)))
    }
    return(off)
  }
  rdr <- if (inherits(obj, "Dataset")) {
    arrow::Scanner$create(obj, projection = cols, batch_size = bs)$ToRecordBatchReader()
  } else {
    arrow::as_record_batch_reader(dplyr::select(obj, dplyr::all_of(cols)))
  }
  while (!is.null(b <- rdr$read_next_batch())) emit(as.data.frame(b))
  off
}

# TRUE for an Arrow dataset of Parquet files that hold every column in
# `cols` (no partition columns).
source_parquet_files <- function(obj, cols) {
  if (!inherits(obj, "FileSystemDataset") || !inherits(obj$format, "ParquetFileFormat")) {
    return(FALSE)
  }
  ok <- tryCatch(all(vapply(obj$files, function(f) {
    r <- arrow::ParquetFileReader$create(f, mmap = FALSE)
    all(cols %in% names(r$GetSchema()))
  }, logical(1))), error = function(e) FALSE)
  isTRUE(ok)
}

source_dbi_arrow <- function() {
  requireNamespace("nanoarrow", quietly = TRUE) &&
    utils::packageVersion("DBI") >= "1.2.0"
}

# All rows of the columns `cols` as one data frame.
source_collect <- function(src, cols) {
  env <- source_env(src)
  cols <- source_cols(src, cols)
  if (env$kind == "dbi") {
    tb <- dplyr::select(env$obj, dplyr::all_of(cols))
    return(source_df(dplyr::collect(tb)))
  }
  obj <- env$obj
  if (inherits(obj, "ArrowTabular")) return(source_df(as.data.frame(obj[, cols])))
  if (inherits(obj, "Dataset")) {
    return(source_df(arrow::Scanner$create(obj, projection = cols)$ToTable()))
  }
  source_df(dplyr::collect(dplyr::select(obj, dplyr::all_of(cols))))
}

# The first rows (at most n) of the columns `cols`.
source_head <- function(src, cols, n = 1000L) {
  env <- source_env(src)
  cols <- source_cols(src, cols)
  if (env$kind == "dbi") {
    return(source_df(dplyr::collect(utils::head(dplyr::select(env$obj, dplyr::all_of(cols)), n))))
  }
  obj <- env$obj
  if (inherits(obj, "ArrowTabular")) {
    return(source_df(as.data.frame(obj[, cols]$Slice(0, min(n, obj$num_rows)))))
  }
  source_df(as.data.frame(arrow::as_arrow_table(utils::head(obj, n))[, cols]))
}

# ---------------------------------------------------------------------------
# Which columns a layer needs, and whether it can be evaluated per batch
# ---------------------------------------------------------------------------

# Names (symbols and strings) an expression refers to.
expr_names <- function(x) {
  if (rlang::is_quosure(x)) x <- rlang::quo_get_expr(x)
  if (is.symbol(x)) return(as.character(x))
  if (is.character(x)) return(x)
  if (is.call(x) || is.pairlist(x) || is.expression(x) || is.list(x)) {
    return(unlist(lapply(as.list(x), expr_names), use.names = FALSE))
  }
  character()
}

# The quosures a layer evaluates on its data before the stat: the mapping
# (without after_stat() / after_scale(); stage() start values are kept) and
# the facets.
source_layer_quos <- function(self, plot) {
  m <- as.list(self$computed_mapping)
  m <- m[setdiff(names(m), names(self$aes_params))]
  m <- lapply(m, function(q) {
    e <- if (rlang::is_quosure(q)) rlang::quo_get_expr(q) else q
    if (!is.call(e)) return(q)
    fn <- e[[1]]
    if (rlang::is_call(fn, "::")) fn <- fn[[3]]
    if (!is.symbol(fn)) return(q)
    fn <- as.character(fn)
    if (fn %in% c("after_stat", "after_scale")) return(NULL)
    if (fn == "stage") {
      start <- rlang::call_args(e)$start %||% if (is.null(names(e)[2]) || !nzchar(names(e)[2])) e[[2]]
      if (is.null(start)) return(NULL)
      return(if (rlang::is_quosure(q)) rlang::quo_set_expr(q, start) else start)
    }
    q
  })
  c(Filter(Negate(is.null), m), compat_facet_quos(plot)$all)
}

source_layer_cols <- function(self, plot, src) {
  nms <- unique(unlist(lapply(source_layer_quos(self, plot), expr_names), use.names = FALSE))
  source_cols(src, nms)
}

# Functions whose value for a row depends only on that row.
source_rowwise_funs <- c(
  "+", "-", "*", "/", "^", "%%", "%/%", "(", "{",
  "==", "!=", "<", ">", "<=", ">=", "&", "|", "!", "xor", "isTRUE", "isFALSE",
  "abs", "sqrt", "exp", "expm1", "log", "log10", "log2", "log1p", "sin", "cos", "tan",
  "asin", "acos", "atan", "atan2", "sinh", "cosh", "tanh", "floor", "ceiling", "round",
  "signif", "trunc", "sign", "pmin", "pmax", "ifelse", "is.na", "is.finite",
  "is.infinite", "is.nan", "as.numeric", "as.double", "as.integer", "as.character",
  "as.logical", "nchar", "toupper", "tolower", "paste", "paste0", "substr",
  "substring", "startsWith", "endsWith", "%in%", "$", "[[", "I")

# TRUE when a quosure's value for each row depends only on that row's
# columns: column names, constants, `.data$col`, and the functions above
# applied to them. Other symbols must be length-1 values in the quosure's
# environment. after_stat(), after_scale() and stage() are not evaluated
# here and are checked by the layers themselves.
source_rowwise <- function(q, cols) {
  env <- if (rlang::is_quosure(q)) rlang::quo_get_env(q) else emptyenv()
  ok <- function(e) {
    if (rlang::is_quosure(e)) return(source_rowwise(e, cols))
    if (is.symbol(e)) {
      nm <- as.character(e)
      if (!nzchar(nm) || nm %in% c(cols, ".data", "TRUE", "FALSE", "T", "F")) return(TRUE)
      v <- tryCatch(get(nm, envir = env), error = function(err) NULL)
      return(is.null(v) || (is.atomic(v) && length(v) <= 1L))
    }
    if (is.atomic(e)) return(length(e) <= 1L)
    if (!is.call(e)) return(FALSE)
    fn <- e[[1]]
    if (rlang::is_call(fn, "::") || rlang::is_call(fn, ":::")) fn <- fn[[3]]
    if (!is.symbol(fn) || !as.character(fn) %in% source_rowwise_funs) return(FALSE)
    if ("collapse" %in% names(e)) return(FALSE)
    if (as.character(fn) %in% c("$", "[[")) {
      # only .data$col / .data[["col"]]
      return(identical(e[[2]], quote(.data)) && (is.symbol(e[[3]]) || is.character(e[[3]])))
    }
    all(vapply(as.list(e)[-1], ok, logical(1)))
  }
  e <- if (rlang::is_quosure(q)) rlang::quo_get_expr(q) else q
  ok(e)
}

source_layer_rowwise <- function(self, plot, src) {
  cols <- source_names(src)
  all(vapply(source_layer_quos(self, plot), source_rowwise, logical(1), cols = cols))
}

# ---------------------------------------------------------------------------
# Global group ids across batches
# ---------------------------------------------------------------------------

# A dictionary of the distinct combinations of key columns seen so far, in
# order of first appearance; key_ids() returns each row's position in it.
key_dict <- function() {
  d <- new.env(parent = emptyenv())
  d$df <- NULL
  d
}

key_ids <- function(dict, cols, n) {
  cols <- Filter(function(v) length(v) == n, cols)
  if (!length(cols)) return(integer())
  df <- vctrs::new_data_frame(unname(cols), n = n)
  names(df) <- paste0("v", seq_along(cols))
  if (is.null(dict$df)) {
    dict$df <- vctrs::vec_unique(df)
  } else {
    id <- vctrs::vec_match(df, dict$df)
    if (!anyNA(id)) return(id)
    dict$df <- vctrs::vec_rbind(dict$df, vctrs::vec_unique(vctrs::vec_slice(df, is.na(id))))
  }
  vctrs::vec_match(df, dict$df)
}

key_n <- function(dict) if (is.null(dict$df)) 1L else nrow(dict$df)

# The ids combine_ids() gives the whole data, per dictionary entry: one
# factor column without NA is numbered by its codes (and has nlevels()
# groups), anything else in order of first appearance as key_ids() does.
key_combine_map <- function(dict) {
  df <- dict$df
  if (is.null(df)) return(list(map = 1L, n = 1L))
  if (ncol(df) == 1L && is.factor(df[[1]]) && !anyNA(df[[1]])) {
    return(list(map = as.integer(df[[1]]), n = nlevels(df[[1]])))
  }
  list(map = seq_len(nrow(df)), n = nrow(df))
}

# ---------------------------------------------------------------------------
# Falling back: read all rows of the needed columns
# ---------------------------------------------------------------------------

layer_fname <- function(self) {
  st <- self$ggfast_bins
  if (is.environment(st) && is.character(st$fname)) return(st$fname)
  f <- tryCatch(self$constructor[[1]], error = function(e) NULL)
  if (is.symbol(f)) return(as.character(f))
  if (rlang::is_call(f, "::")) return(as.character(f[[3]]))
  "this layer"
}

# The layer's columns as one data frame (attributes for setup_layer kept),
# with one message per session and reason.
source_collect_layer <- function(self, src, plot, why, fname = layer_fname(self)) {
  inform_once(paste0("source_collect_", fname, "_", why), paste0(
    "{.fn ", fname, "} reads all rows of its {.fn ggfast_source} into memory: ", why, "."))
  out <- source_collect(src, source_layer_cols(self, plot, src))
  attr(out, "layout") <- attr(src, "layout", exact = TRUE)
  out
}

# Called by every fast layer's setup_layer() (compat_parent_setup_layer()):
# a layer without a batch-wise path gets the collected columns.
source_setup_layer <- function(self, data, plot) {
  if (!is_ggfast_source(data) || isTRUE(self$ggfast_streams)) return(data)
  source_collect_layer(self, data, plot, "this layer has no batch-wise path")
}

# A small data frame standing in for a source in the panel-measuring proxy
# of geom_point_fast(): its first rows.
source_proxy_rows <- function(src, n = proxy_sample_rows) {
  source_head(src, source_names(src), n)
}

# ---------------------------------------------------------------------------
# Binned and count layers (bins.R, counts.R)
# ---------------------------------------------------------------------------
#
# Binned layers (histogram, freqpoly, bin 2d, hex) read the source twice:
#  1. setup_layer(): per batch the stand-in reduction (bins_prep_raw(): per
#     cell the rows with the extreme positions, the first row, the first row
#     with another weight, every row with a non-finite position), with cells
#     numbered across batches by key_ids(). The union of the batches'
#     stand-in rows reduced once more has the same values per cell as the
#     stand-in rows of the whole data, so ggplot2 trains the same scales and
#     makes the same groups.
#  2. the stat: compute_group() asks for its kernel results through
#     bins_kernel(). A first run of the stat records those requests
#     (source_bins_plan()), one pass over the batches computes them all
#     (counts and weight sums add across batches), and the second run of the
#     stat uses them. A request not seen in the first run gets a pass of its
#     own.
# Count layers (bar, count) need one pass: the per-batch stand-in rows of
# count_prep_raw() carry per-key sums that add across batches.

source_bins_reduce <- function(self, src, plot, kind) {
  stash <- self$ggfast_bins
  bins_clear(stash)
  stash$paths <- list()
  stash$mode <- "full"
  stash$n_in <- NA_integer_
  fname <- stash$fname %||% layer_fname(self)
  collect <- function(why) {
    data <- source_collect_layer(self, src, plot, why, fname)
    bins_reduce(self, data, plot, kind)
  }
  if (!kind %in% c("hist", "bin2d", "hex", "count", "sum")) {
    return(collect("this layer has no batch-wise path"))
  }
  nm <- bins_mapped_names(self)
  if (is.null(nm)) return(collect("an aesthetic uses stage()"))
  if (!source_layer_rowwise(self, plot, src)) {
    return(collect("an aesthetic or facet may depend on other rows"))
  }
  cols <- source_layer_cols(self, plot, src)
  if (kind %in% c("count", "sum")) return(source_count_reduce(self, src, plot, kind, nm, cols, collect))
  dict <- key_dict()
  parts <- list()
  cell_rows <- integer()
  ok <- TRUE
  w_int <- NA
  n <- source_scan(src, cols, function(b, off) {
    if (!ok) return()
    ev <- bins_eval(self, b, plot, kind, nm)
    if (is.null(ev)) {
      ok <<- FALSE
      return()
    }
    if (!is.null(ev$w)) w_int <<- is.integer(ev$w)
    cell <- key_ids(dict, ev$keys, nrow(b))
    nc <- key_n(dict)
    v1 <- ev$vals[[ev$axes[1]]]
    v2 <- if (length(ev$axes) == 2L) ev$vals[[ev$axes[2]]] else double()
    w <- if (is.null(ev$w)) double() else as.double(ev$w)
    prep <- bins_prep_raw(v1, v2, w, cell, nc)
    cnt <- prep$ranges[c(FALSE, TRUE)] - prep$ranges[c(TRUE, FALSE)]
    length(cell_rows) <<- nc
    cell_rows[is.na(cell_rows)] <<- 0L
    cell_rows <<- cell_rows + as.integer(cnt)
    s <- prep$standin
    rows <- vctrs::vec_slice(b, s)
    parts[[length(parts) + 1L]] <<- list(
      rows = rows, cell = if (length(cell)) cell[s] else rep_len(1L, length(s)),
      v1 = v1[s], v2 = if (length(v2)) v2[s] else double(), w = if (length(w)) w[s] else double())
  })
  if (!ok) return(collect("the layer cannot be binned batch by batch"))
  stash$n_in <- n
  if (!length(parts)) {
    out <- source_head(src, cols, 0L)
    attr(out, "layout") <- attr(src, "layout", exact = TRUE)
    return(out)
  }
  rows <- vctrs::vec_rbind(!!!lapply(parts, `[[`, "rows"))
  cell <- unlist(lapply(parts, `[[`, "cell"), use.names = FALSE)
  v1 <- unlist(lapply(parts, `[[`, "v1"), use.names = FALSE)
  v2 <- unlist(lapply(parts, `[[`, "v2"), use.names = FALSE)
  w <- unlist(lapply(parts, `[[`, "w"), use.names = FALSE)
  nc <- key_n(dict)
  prep <- bins_prep_raw(v1, if (is.null(v2)) double() else v2, if (is.null(w)) double() else w,
                        as.integer(cell), nc)
  attr(rows, "layout") <- attr(src, "layout", exact = TRUE)
  axes <- if (kind == "hist") intersect(c("x", "y"), nm) else c("x", "y")
  vals <- list(v1)
  if (length(axes) == 2L) vals[[2]] <- v2
  names(vals) <- axes
  stream <- new.env(parent = emptyenv())
  stream$src <- src
  stream$cols <- cols
  stream$dict <- dict
  stream$n_cells <- nc
  stream$eval <- function(b) {
    ev <- bins_eval(self, b, plot, kind, nm)
    if (is.null(ev)) cli::cli_abort("A batch of the {.fn ggfast_source} could not be binned.")
    before <- key_n(dict)
    cell <- key_ids(dict, ev$keys, nrow(b))
    if (key_n(dict) != before) {
      cli::cli_abort("The {.fn ggfast_source} returned other rows when it was read again.")
    }
    list(vals = ev$vals, w = ev$w, cell = cell, axes = ev$axes)
  }
  stream$phase <- "run"
  stream$requests <- list()
  stream$results <- list()
  stash$stream <- stream
  stash$cell_rows <- cell_rows
  stash$w_proto <- if (is.na(w_int)) NULL else if (w_int) 0L else 0
  stash$n_cells <- nc
  bins_standins(self, rows, prep$standin, as.integer(cell), vals, axes)
}

# What compute_group() sees of a group of a source (bins_source()).
source_bins_group <- function(stash, cells, axes) {
  st <- stash$stream
  cnt <- stash$cell_rows[cells]
  cnt[is.na(cnt)] <- 0L
  data_vals <- function() {
    if (identical(st$phase, "plan")) {
      out <- lapply(axes, function(a) double())
      names(out) <- axes
      if (!is.null(stash$w_proto)) out$weight <- vctrs::vec_ptype(stash$w_proto)
      return(vctrs::new_data_frame(out, n = 0L))
    }
    source_bins_rows(stash, cells, axes)
  }
  list(vals = NULL, w = stash$w_proto, perm = integer(),
       ranges = as.integer(rbind(0L, cnt)), cells = cells, stream = st,
       data_vals = data_vals, reduced = TRUE)
}

# The rows of the cells `cells` (finite positions, transformed, and
# weights), ordered by cell and then row as bins_source() orders them: for
# the stock fallback of one group.
source_bins_rows <- function(stash, cells, axes) {
  st <- stash$stream
  inform_once(paste0("source_group_rows_", stash$fname), paste0(
    "{.fn ", stash$fname %||% "geom_histogram_fast", "} reads the rows of a group of its ",
    "{.fn ggfast_source} into memory to bin it with ggplot2's code."))
  parts <- list()
  source_scan(st$src, st$cols, warn = FALSE, fun = function(b, off) {
    e <- st$eval(b)
    v1 <- e$vals[[e$axes[1]]]
    v2 <- if (length(e$axes) == 2L) e$vals[[e$axes[2]]] else double()
    prep <- bins_prep_raw(v1, v2, double(), e$cell, st$n_cells)
    rg <- prep$ranges
    for (k in seq_along(cells)) {
      c0 <- cells[k]
      s <- rg[2L * c0 - 1L]; en <- rg[2L * c0]
      if (en <= s) next
      r <- prep$perm[(s + 1L):en] + 1L
      df <- lapply(axes, function(a) e$vals[[a]][r])
      names(df) <- axes
      if (!is.null(e$w)) df$weight <- e$w[r]
      parts[[length(parts) + 1L]] <<- list(k = k, off = off,
                                           df = vctrs::new_data_frame(df, n = length(r)))
    }
  })
  if (!length(parts)) {
    out <- lapply(axes, function(a) double())
    names(out) <- axes
    return(vctrs::new_data_frame(out, n = 0L))
  }
  o <- order(vapply(parts, `[[`, 0, "k"), vapply(parts, `[[`, 0, "off"))
  vctrs::vec_rbind(!!!lapply(parts[o], `[[`, "df"))
}

source_kernel_zero <- function(fun, axes, w_use, ncells, args) {
  f <- get(fun, envir = asNamespace("ggfast"), inherits = FALSE)
  res <- do.call(f, c(lapply(axes, function(a) double()),
                      list(double(), integer(), rep(0L, 2L * ncells)), args))
  if (is.list(res) && w_use) res$s <- numeric(length(res$n))
  res
}

source_kernel_add <- function(a, b) {
  if (is.null(a)) return(b)
  if (is.list(a)) {
    for (nm in names(a)) a[[nm]] <- a[[nm]] + b[[nm]]
    return(a)
  }
  a + b
}

# bins_kernel() for a group of a source.
source_bins_kernel <- function(src, fun, axes, w_use, args) {
  st <- src$stream
  req <- list(fun = fun, axes = axes, w_use = w_use, cells = as.integer(src$cells), args = args)
  key <- rlang::hash(req)
  if (!is.null(st$results[[key]])) return(st$results[[key]])
  if (identical(st$phase, "plan")) {
    st$requests[[key]] <- req
    return(source_kernel_zero(fun, axes, w_use, length(req$cells), args))
  }
  reqs <- list()
  reqs[[key]] <- req
  source_bins_execute(st, reqs)
  st$results[[key]]
}

# One pass over the source computing every request.
source_bins_execute <- function(st, reqs) {
  if (!length(reqs)) return(invisible())
  acc <- vector("list", length(reqs))
  names(acc) <- names(reqs)
  source_scan(st$src, st$cols, warn = FALSE, fun = function(b, off) {
    e <- st$eval(b)
    v1 <- e$vals[[e$axes[1]]]
    v2 <- if (length(e$axes) == 2L) e$vals[[e$axes[2]]] else double()
    prep <- bins_prep_raw(v1, v2, double(), e$cell, st$n_cells)
    w <- if (is.null(e$w)) double() else as.double(e$w)
    for (k in names(reqs)) {
      q <- reqs[[k]]
      rg <- as.integer(rbind(prep$ranges[2L * q$cells - 1L], prep$ranges[2L * q$cells]))
      f <- get(q$fun, envir = asNamespace("ggfast"), inherits = FALSE)
      res <- do.call(f, c(unname(e$vals[q$axes]),
                          list(if (q$w_use) w else double(), prep$perm, rg), q$args))
      acc[[k]] <<- source_kernel_add(acc[[k]], res)
    }
  })
  for (k in names(reqs)) {
    q <- reqs[[k]]
    st$results[[k]] <- acc[[k]] %||%
      source_kernel_zero(q$fun, q$axes, q$w_use, length(q$cells), q$args)
  }
  invisible()
}

# Runs the stat once to record the kernel requests of every group (messages,
# warnings and errors of that run are dropped, and the once-per-session
# message state restored), then computes them in one pass.
source_bins_plan <- function(stash, run) {
  st <- stash$stream
  keys <- ls(.ggfast_state, all.names = TRUE)
  saved <- mget(keys, envir = .ggfast_state)
  st$phase <- "plan"
  st$requests <- list()
  tryCatch(suppressWarnings(suppressMessages(run())), error = function(e) NULL)
  st$phase <- "run"
  rm(list = setdiff(ls(.ggfast_state, all.names = TRUE), keys), envir = .ggfast_state)
  for (k in keys) assign(k, saved[[k]], envir = .ggfast_state)
  stash$paths <- list()
  source_bins_execute(st, st$requests)
  st$requests <- list()
  invisible()
}

# geom_bar_fast() / geom_count_fast(): one pass. Discrete positions are
# coded by a dictionary of their values across batches.
source_count_reduce <- function(self, src, plot, kind, nm, cols, collect) {
  stash <- self$ggfast_bins
  dict <- key_dict()
  pos_dicts <- list(x = key_dict(), y = key_dict())
  codes <- function(v, aes) {
    if (is.factor(v)) return(count_codes(v))
    as.double(key_ids(pos_dicts[[aes]], list(v), length(v)))
  }
  parts <- list()
  ok <- TRUE
  why <- NULL
  w_int <- FALSE
  wsum <- 0
  levs <- list()
  n <- source_scan(src, cols, function(b, off) {
    if (!ok) return()
    ev <- count_eval(self, b, plot, kind, nm, codes)
    if (is.null(ev)) {
      ok <<- FALSE
      return()
    }
    # factor codes must mean the same level in every batch
    for (a in ev$axes) {
      v <- eval_mapped(self$computed_mapping[[a]], b)
      if (is.factor(v)) {
        if (is.null(levs[[a]])) levs[[a]] <<- levels(v)
        else if (!identical(levs[[a]], levels(v))) {
          ok <<- FALSE
          return()
        }
      }
    }
    w_int <<- is.integer(ev$w)
    if (!is.null(ev$w)) wsum <<- wsum + sum(abs(as.double(ev$w)))
    cell <- key_ids(dict, ev$keys, nrow(b))
    a1 <- ev$vals[[ev$axes[1]]]
    a2 <- if (kind == "sum") ev$vals[[ev$axes[2]]] else double()
    w <- if (is.null(ev$w)) double() else as.double(ev$w)
    prep <- count_prep_raw(a1, a2, cell, key_n(dict), w, TRUE)
    s <- prep$standin
    parts[[length(parts) + 1L]] <<- list(
      rows = vctrs::vec_slice(b, s), cell = if (length(cell)) cell[s] else rep_len(1L, length(s)),
      a1 = a1[s], a2 = if (length(a2)) a2[s] else double(), w = if (length(w)) w[s] else double(),
      sum = prep$sum, cont = ev$continuous, axes = ev$axes)
  })
  if (!ok) return(collect("the layer cannot be counted batch by batch"))
  stash$n_in <- n
  if (w_int && wsum > .Machine$integer.max) {
    return(collect("an integer weight sum exceeds the integer range"))
  }
  if (!length(parts)) {
    out <- source_head(src, cols, 0L)
    attr(out, "layout") <- attr(src, "layout", exact = TRUE)
    return(out)
  }
  rows <- vctrs::vec_rbind(!!!lapply(parts, `[[`, "rows"))
  attr(rows, "layout") <- attr(src, "layout", exact = TRUE)
  cell <- as.integer(unlist(lapply(parts, `[[`, "cell"), use.names = FALSE))
  a1 <- unlist(lapply(parts, `[[`, "a1"), use.names = FALSE)
  a2 <- unlist(lapply(parts, `[[`, "a2"), use.names = FALSE)
  w <- unlist(lapply(parts, `[[`, "w"), use.names = FALSE)
  bsum <- unlist(lapply(parts, `[[`, "sum"), use.names = FALSE)
  nc <- key_n(dict)
  # the stand-in rows of the union are those of the whole data
  prep <- count_prep_raw(a1, if (is.null(a2)) double() else a2, cell, nc,
                         if (is.null(w)) double() else w, FALSE)
  s <- prep$standin
  # per key, the sum of the batches' sums, on the key's first row
  fin <- is.finite(a1) & (if (length(a2)) is.finite(a2) else TRUE)
  kdf <- vctrs::new_data_frame(list(cell = cell, a = a1 + 0,
                                    b = if (length(a2)) a2 + 0 else numeric(length(a1))),
                               n = length(a1))
  gid <- vctrs::vec_group_id(kdf)
  tot <- vapply(split(bsum, factor(gid, levels = seq_len(attr(gid, "n")))), sum, 0)
  first <- !duplicated(gid) & fin
  sums <- ifelse(first[s], tot[gid[s]], 0)
  axes <- parts[[1]]$axes
  vals <- list(a1)
  if (length(axes) == 2L) vals[[2]] <- a2
  names(vals) <- axes
  count_standins(self, rows, s, as.double(sums), vals, parts[[1]]$cont, w_int, nc)
}

# ---------------------------------------------------------------------------
# geom_point_fast(): count and colour modes (fast_layers.R)
# ---------------------------------------------------------------------------
#
# One pass finds each panel's x / y extremes (and the rows holding them, for
# the layer's tiny data), the facet panels and the colour levels; the count
# grids are then binned batch by batch (counts add) each time
# point_fast_reduce() or the draw-time re-binning asks for a grid.
# Returns the extreme rows as a data frame with attribute "ggfast_stream"
# (what point_fast_reduce() uses instead of full-length vectors), or the
# collected rows for the modes that draw every point.
point_source_prepare <- function(self, src, plot) {
  fname <- "geom_point_fast"
  m <- self$computed_mapping
  cols <- source_layer_cols(self, plot, src)
  lay <- attr(src, "layout", exact = TRUE)
  head <- source_head(src, cols, 1000L)
  attr(head, "layout") <- lay
  mode <- if (nrow(head)) point_mode(self, m, head, nrow(head)) else list(mode = "count")
  if (!mode$mode %in% c("count", "colour")) {
    return(source_collect_layer(self, src, plot, "in this mode it draws every point", fname))
  }
  if (!source_layer_rowwise(self, plot, src)) {
    return(source_collect_layer(self, src, plot,
                                "an aesthetic or facet may depend on other rows", fname))
  }
  space <- point_count_space(plot)
  if (space == "npc") {
    return(source_collect_layer(self, src, plot,
                                "on a non-linear coord it bins every point's panel position", fname))
  }
  colour_mode <- mode$mode == "colour"
  trx <- scale_trans(plot, "x")
  try_ <- scale_trans(plot, "y")
  fq <- compat_facet_quos(plot)
  dict <- key_dict()
  fac_names <- NULL
  ext <- matrix(numeric(), 4L, 0L)
  ref <- matrix(integer(), 4L, 0L)
  kept <- list()
  # colour levels as colour_levels() makes them for the whole column
  cdict <- key_dict()
  ckind <- NULL
  flev <- NULL
  f_na <- FALSE
  lpres <- c(`FALSE` = FALSE, `TRUE` = FALSE)
  l_na <- FALSE
  ok <- TRUE
  n <- source_scan(src, cols, function(b, off) {
    xt <- position_values(eval_mapped(m$x, b), trx, "geom_point_fast()")
    yt <- position_values(eval_mapped(m$y, b), try_, "geom_point_fast()")
    fac <- facet_columns(plot, b, fq)
    if (is.null(fac_names)) fac_names <<- names(fac)
    pid <- key_ids(dict, fac, nrow(b))
    G <- key_n(dict)
    if (ncol(ext) < G) {
      k <- G - ncol(ext)
      ext <<- cbind(ext, matrix(c(Inf, -Inf, Inf, -Inf), 4L, k))
      ref <<- cbind(ref, matrix(0L, 4L, k))
    }
    rb <- matrix(range2d_grouped_raw(xt, yt, pid, G), nrow = 8L)
    for (g in which(rb[5, ] > 0)) {
      for (k in 1:4) {
        v <- rb[k, g]
        better <- if (k %% 2L == 1L) v < ext[k, g] else v > ext[k, g]
        if (better) {
          ext[k, g] <<- v
          kept[[length(kept) + 1L]] <<- vctrs::vec_slice(b, as.integer(rb[4L + k, g]))
          ref[k, g] <<- length(kept)
        }
      }
    }
    if (colour_mode && ok) {
      cv <- eval_mapped(m$colour, b)
      if (length(cv) == 1L) cv <- rep(cv, nrow(b))
      kind <- if (is.factor(cv)) "factor" else if (is.logical(cv)) "logical" else
        if (is.character(cv)) "character" else "other"
      if (is.null(ckind)) ckind <<- kind
      if (!identical(kind, ckind) || kind == "other") ok <<- FALSE
      if (kind == "factor") {
        if (is.null(flev)) flev <<- levels(cv)
        if (!identical(levels(cv), flev)) ok <<- FALSE
        f_na <<- f_na || anyNA(cv)
      } else if (kind == "logical") {
        lpres[["FALSE"]] <<- lpres[["FALSE"]] || any(!cv, na.rm = TRUE)
        lpres[["TRUE"]] <<- lpres[["TRUE"]] || any(cv, na.rm = TRUE)
        l_na <<- l_na || anyNA(cv)
      } else if (kind == "character" && key_n(cdict) <= 64L) {
        key_ids(cdict, list(cv), length(cv))
      }
    }
  })
  if (!ok) {
    return(source_collect_layer(self, src, plot,
                                "its colour column changes type or levels between batches", fname))
  }
  G0 <- key_n(dict)
  if (ncol(ext) < G0) {
    k <- G0 - ncol(ext)
    ext <- cbind(ext, matrix(c(Inf, -Inf, Inf, -Inf), 4L, k))
    ref <- cbind(ref, matrix(0L, 4L, k))
  }
  # panels numbered as for the data frame (the tiny data is in panel order)
  cm <- key_combine_map(dict)
  G <- as.integer(cm$n)
  ext0 <- ext
  ref0 <- ref
  ext <- matrix(c(Inf, -Inf, Inf, -Inf), 4L, G)
  ref <- matrix(0L, 4L, G)
  ext[, cm$map] <- ext0
  ref[, cm$map] <- ref0
  # the kept rows that still hold an extreme, numbered as the tiny data rows
  used <- sort(unique(ref[ref > 0L]))
  rows <- if (length(used)) vctrs::vec_rbind(!!!kept[used]) else head[0, , drop = FALSE]
  ref[] <- match(ref, used, nomatch = 0L)
  ext[ref == 0L] <- NaN
  r <- rbind(ext, ref)
  storage.mode(r) <- "double"
  lev <- NULL
  if (colour_mode && !is.null(ckind)) {
    lev <- switch(ckind,
      factor = {
        nl <- length(flev)
        list(cmin = 1L, lut = seq_len(nl), na_level = if (f_na) nl + 1L else 0L,
             L = nl + f_na, level_values = factor(c(flev, if (f_na) NA), levels = flev))
      },
      logical = {
        present <- which(lpres) - 1L
        if (!length(present)) {
          return(source_collect_layer(self, src, plot, "its colour column has only NA", fname))
        }
        cmin <- min(present)
        lut <- integer(max(present) - cmin + 1L)
        lut[present - cmin + 1L] <- seq_along(present)
        list(cmin = as.integer(cmin), lut = lut,
             na_level = if (l_na) length(present) + 1L else 0L,
             L = length(present) + l_na, level_values = as.logical(c(present, if (l_na) NA)))
      },
      character = {
        vals <- if (is.null(cdict$df)) character() else cdict$df[[1]]
        L <- if (key_n(cdict) > 64L) 65L else length(vals)
        list(cmin = 1L, lut = seq_len(length(vals)), na_level = 0L, L = L,
             level_values = vals)
      })
  }
  parallel <- isTRUE(self$parallel)
  codes <- function(cv) {
    if (length(cv) == 1L) cv <- rep(cv, length(cv))
    switch(ckind,
      factor = as.integer(cv),
      logical = as.integer(cv),
      character = {
        id <- vctrs::vec_match(cv, cdict$df[[1]])
        if (anyNA(id)) cli::cli_abort("The {.fn ggfast_source} returned other rows when it was read again.")
        id
      })
  }
  flat <- function(win, ws, hs, colour) {
    acc <- NULL
    source_scan(src, cols, warn = FALSE, fun = function(b, off) {
      xt <- position_values(eval_mapped(m$x, b), trx, "geom_point_fast()")
      yt <- position_values(eval_mapped(m$y, b), try_, "geom_point_fast()")
      before <- key_n(dict)
      pid <- key_ids(dict, facet_columns(plot, b, fq), nrow(b))
      if (key_n(dict) != before) {
        cli::cli_abort("The {.fn ggfast_source} returned other rows when it was read again.")
      }
      if (length(pid)) pid <- cm$map[pid]
      # coord_flip(): binned with data y across and data x up
      if (space == "flip") {
        tmp <- xt
        xt <- yt
        yt <- tmp
      }
      res <- if (colour) {
        cv <- eval_mapped(m$colour, b)
        if (length(cv) == 1L) cv <- rep(cv, nrow(b))
        bin2d_levels_var_raw(xt, yt, pid, G, codes(cv), lev$cmin, lev$lut, lev$na_level,
                             as.integer(lev$L), win, ws, hs, parallel)
      } else {
        bin2d_grouped_var_raw(xt, yt, pid, G, win, ws, hs, parallel)
      }
      acc <<- if (is.null(acc)) res else acc + res
    })
    if (is.null(acc)) {
      L <- if (colour) as.integer(lev$L) else 1L
      acc <- bin2d_grouped_var_raw(double(), double(), integer(), G, win, ws, hs, FALSE)
      if (colour) acc <- rep(acc, L)
    }
    acc
  }
  fac <- if (is.null(dict$df)) list() else stats::setNames(as.list(dict$df), fac_names)
  attr(rows, "layout") <- lay
  attr(rows, "ggfast_stream") <- list(n = n, G = G, r = r, fac = fac,
                                      n_fac = if (is.null(dict$df)) 0L else nrow(dict$df),
                                      lev = lev, flat = flat)
  rows
}

# ---------------------------------------------------------------------------
# geom_line_fast() / geom_step_fast() with raster = FALSE (fast_layers.R)
# ---------------------------------------------------------------------------
#
# The M4 rows of the whole data are the M4 rows of the union of the batches'
# M4 rows, given the same bucket edges (from a first pass: the run axis's
# range, per panel for free scales) and the same rows with a non-finite
# value: those end a bucket's run, so every batch gets all of them (they
# are few unless the value column is mostly missing; past
# source_line_max_na rows the layer reads all rows). Both passes keep the
# rows' order, so ties are broken as for the data frame.
source_line_max_na <- 1e6

# Returns list(done = TRUE, data = the M4 rows) or list(done = FALSE, data
# = the collected rows for line_fast_reduce()).
line_source_reduce <- function(self, src, plot, fname) {
  m <- self$computed_mapping
  collect <- function(why) {
    list(done = FALSE, data = source_collect_layer(self, src, plot, why, fname))
  }
  quiet_collect <- function() {
    out <- source_collect(src, source_layer_cols(self, plot, src))
    attr(out, "layout") <- attr(src, "layout", exact = TRUE)
    list(done = FALSE, data = out)
  }
  if (is.null(m$x) || is.null(m$y)) return(quiet_collect())
  if (!compat_coord_is_linear(plot)) return(collect("the coord is not linear"))
  raster <- if (is.null(self$ggfast_store)) FALSE else self$raster %||% NA
  if (isTRUE(raster)) return(collect("with raster = TRUE it draws every row"))
  if (is.na(raster)) {
    return(collect(paste(
      "with raster = NA it needs every row to tell whether the line is noisy",
      "(set raster = FALSE to read its M4 rows in batches)")))
  }
  if (!source_layer_rowwise(self, plot, src)) {
    return(collect("an aesthetic or facet may depend on other rows"))
  }
  cols <- source_layer_cols(self, plot, src)
  orient_y <- identical(self$geom_params$orientation, "y")
  flip <- compat_coord_is_flipped(plot)
  ax <- if (orient_y) "y" else "x"
  vx <- if (orient_y) "x" else "y"
  px_dim <- if (xor(orient_y, flip)) 2L else 1L
  nb <- self$n_bins %||% as.integer(ceiling(default_px()[px_dim] * self$multiplier))
  tr <- scale_trans(plot, ax)
  others <- setdiff(names(m), c("x", "y", "label"))
  fq <- compat_facet_quos(plot)
  adict <- key_dict()
  pdict <- key_dict()
  ev <- function(b) {
    a <- position_values(eval_mapped(m[[ax]], b), tr, paste0(fname, "()"))
    v <- eval_mapped(m[[vx]], b)
    if (is_discrete_vec(v)) cli::cli_abort("{.fn {fname}} needs a continuous {vx}.")
    gcols <- list()
    for (aa in others) {
      val <- eval_mapped(m[[aa]], b)
      if (aa == "group" || is_discrete_vec(val)) gcols[[aa]] <- val
    }
    list(a = a, v = as.double(v), aid = key_ids(adict, gcols, nrow(b)),
         pid = key_ids(pdict, facet_columns(plot, b, fq), nrow(b)))
  }
  # pass 1: range of the run axis (all and per panel), rows with a
  # non-finite value
  lo <- Inf
  hi <- -Inf
  plo <- numeric()
  phi <- numeric()
  na <- list()
  n_na <- 0
  n <- source_scan(src, cols, function(b, off) {
    e <- ev(b)
    fa <- is.finite(e$a)
    if (any(fa)) {
      lo <<- min(lo, e$a[fa])
      hi <<- max(hi, e$a[fa])
    }
    Gp <- key_n(pdict)
    length(plo) <<- Gp
    length(phi) <<- Gp
    plo[is.na(plo)] <<- Inf
    phi[is.na(phi)] <<- -Inf
    if (any(fa)) {
      p <- if (length(e$pid)) e$pid[fa] else rep_len(1L, sum(fa))
      r <- vapply(split(e$a[fa], factor(p, levels = seq_len(Gp))), function(z) {
        if (length(z)) range(z) else c(Inf, -Inf)
      }, numeric(2))
      plo <<- pmin(plo, r[1, ])
      phi <<- pmax(phi, r[2, ])
    }
    bad <- which(!is.finite(e$v))
    if (length(bad) && n_na <= source_line_max_na) {
      n_na <<- n_na + length(bad)
      na[[length(na) + 1L]] <<- list(
        rows = vctrs::vec_slice(b, bad), a = e$a[bad], v = e$v[bad],
        aid = if (length(e$aid)) e$aid[bad] else integer(),
        pid = if (length(e$pid)) e$pid[bad] else integer(), rowid = off + bad)
    }
  })
  if (n <= 4L * nb) return(quiet_collect())
  if (n_na > source_line_max_na) {
    return(collect("its value column has too many missing or infinite values"))
  }
  Ga <- key_n(adict)
  Gp <- key_n(pdict)
  G <- Ga * Gp
  keyed <- !is.null(adict$df) || !is.null(pdict$df)
  gid_of <- function(aid, pid, k) {
    if (!keyed) return(integer())
    (if (length(aid)) aid else rep_len(1L, k)) +
      ((if (length(pid)) pid else rep_len(1L, k)) - 1L) * Ga
  }
  win <- position_window(plot, ax, tr, flip)
  lo_w <- if (is.nan(win[1])) (if (is.finite(lo)) lo else NaN) else win[1]
  hi_w <- if (is.nan(win[2])) (if (is.finite(hi)) hi else NaN) else win[2]
  gw <- numeric()
  free <- if (ax == "x") fq$free_x else fq$free_y
  if (isTRUE(free) && Gp > 1L) {
    pl <- ifelse(is.finite(plo), plo, NaN)
    ph <- ifelse(is.finite(phi), phi, NaN)
    panel_of <- (seq_len(G) - 1L) %/% Ga + 1L
    gw <- as.double(rbind(pl[panel_of], ph[panel_of]))
    if (!is.nan(win[1])) gw[c(TRUE, FALSE)] <- win[1]
    if (!is.nan(win[2])) gw[c(FALSE, TRUE)] <- win[2]
  }
  bind <- function(parts, what) unlist(lapply(parts, `[[`, what), use.names = FALSE)
  na_rows <- if (length(na)) vctrs::vec_rbind(!!!lapply(na, `[[`, "rows")) else NULL
  na_a <- bind(na, "a") %||% double()
  na_v <- bind(na, "v") %||% double()
  na_id <- bind(na, "rowid") %||% double()
  na_g <- if (length(na)) gid_of(bind(na, "aid"), bind(na, "pid"), length(na_a)) else integer()
  # pass 2: per batch, its M4 rows among its rows and all non-finite rows
  parts <- list()
  source_scan(src, cols, warn = FALSE, fun = function(b, off) {
    e <- ev(b)
    k <- nrow(b)
    if (key_n(adict) != Ga || key_n(pdict) != Gp) {
      cli::cli_abort("The {.fn ggfast_source} returned other rows when it was read again.")
    }
    g <- gid_of(e$aid, e$pid, k)
    before <- na_id <= off
    after <- na_id > off + k
    ac <- c(na_a[before], e$a, na_a[after])
    vc <- c(na_v[before], e$v, na_v[after])
    gc <- if (keyed) c(na_g[before], g, na_g[after]) else integer()
    idx <- m4_grouped_raw(ac, vc, gc, as.integer(G), lo_w, hi_w, as.integer(nb), gw)
    nbf <- sum(before)
    sel <- idx[idx > nbf & idx <= nbf + k] - nbf
    sel <- sel[is.finite(e$v[sel])]
    if (length(sel)) {
      parts[[length(parts) + 1L]] <<- list(rows = vctrs::vec_slice(b, sel), a = e$a[sel],
                                           v = e$v[sel], g = if (keyed) g[sel] else integer(),
                                           rowid = off + sel)
    }
  })
  # the union, in row order, reduced once more
  rows <- vctrs::vec_rbind(!!!c(lapply(parts, `[[`, "rows"), if (!is.null(na_rows)) list(na_rows)))
  ua <- c(bind(parts, "a"), na_a)
  uv <- c(bind(parts, "v"), na_v)
  ug <- if (keyed) c(bind(parts, "g"), na_g) else integer()
  uid <- c(bind(parts, "rowid"), na_id)
  o <- order(uid)
  rows <- vctrs::vec_slice(rows, o)
  idx <- m4_grouped_raw(ua[o], uv[o], if (keyed) ug[o] else integer(), as.integer(G),
                        lo_w, hi_w, as.integer(nb), gw)
  out <- vctrs::vec_slice(rows, idx)
  attr(out, "layout") <- attr(src, "layout", exact = TRUE)
  self$last_reduction <- list(n_in = n, n_out = length(idx), n_bins = nb, n_groups = G,
                              window = win, axis = ax, per_panel_windows = length(gw) > 0,
                              mode = "rows")
  list(done = TRUE, data = out)
}
