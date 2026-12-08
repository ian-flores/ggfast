# ggfast 0.1.0

* First version. Two ggplot2 layers that reduce big data in Rust before
  ggplot2's own per-row work: `geom_line_fast()` (M4 decimation per group and
  panel) and `geom_point_fast()` (one count raster per panel, with a count
  legend, discrete colour blending and exact per-panel pixel grids).
* `ggfast_enable()` and `ggfast_disable()` switch plain `geom_line()` and
  `geom_point()` layers with more than 100,000 rows to `geom_line_fast()` and
  `geom_point_fast()` for the session, so existing code needs no edits.
  `ggfast_enabled()` reports the state. Lines and points switch separately
  (`lines`, `points`) with their own row thresholds. The switch registers a
  method of ggplot2's `update_ggplot()` for layers and removes it again; no
  ggplot2 function is replaced.
* Relies on ggplot2 4.0 internals behind a compat layer with canary tests;
  falls back to slower but correct paths with one warning if they change.
* Rust kernels are vendored for offline builds and run in a thread pool
  capped at 2 threads under CRAN-style check settings (`ggfast_threads()`).
* `geom_point_fast()` computes colour level ids for character columns in Rust
  (one pass, hashing R's cached strings), with output identical to the
  previous path; mixed-encoding strings and more than 64 levels still use it.
* `geom_point_fast(bins = "panel")` measures the panel on an in-memory ragg
  device when the plot is drawn to a ragg device, so legend and axis text use
  the device's own fonts. Previously it always used `pdf(NULL)` (Helvetica
  metrics), and on Linux systems whose sans font is DejaVu Sans a long legend
  label left the panel about 2 percent narrower than the bin grid. Other
  devices still use `pdf(NULL)`.
* Windows: link `synchronization` and `dbghelp`, which the Rust standard
  library needs in recent rustc releases (installation with rustc 1.100.1
  failed with undefined references to `WaitOnAddress` and
  `WakeByAddressSingle`).
