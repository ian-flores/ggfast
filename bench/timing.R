# Shared timing helpers for the bench scripts (sourced by them; not part of
# the package).
#
# Method. The laptop these numbers come from is shared with other software
# (a VM, indexing, builds), so the load changes from second to second. To
# make the comparison fair and the numbers repeatable:
#   * every arm of a comparison (stock ggplot2, ggfast, ...) gets one
#     untimed warm-up run, which also tells how many runs it gets;
#   * the timed runs are interleaved: A, B, A, B, ... so that every arm sees
#     the same machine conditions; gc() runs before each run, outside the
#     timed region;
#   * the headline statistic is the minimum. Background load can only add
#     time to a run, never remove it, so the fastest of several runs is the
#     least noise-contaminated estimate of the cost. The median and the
#     maximum are kept alongside it to show the spread.
#
# Runs per arm, from the warm-up time t (seconds): 20 if t < 1, 15 if t < 2,
# 10 if t < 10, 5 if t < 120, else 3.

reps_for <- function(t) {
  if (is.na(t)) return(0L)
  if (t < 1) 20L else if (t < 2) 15L else if (t < 10) 10L else if (t < 120) 5L else 3L
}

# arms: named list of functions. Each is called as arm(first), where `first`
# is TRUE for the warm-up run, and returns the elapsed seconds of one timed
# run, or a list whose element `t` is those seconds (anything else in the
# list, such as the plot or an image, is kept from the warm-up run).
# reps: NULL (decide per arm from the warm-up), or a named integer vector.
# warmup: FALSE to skip the warm-up (then the first timed run decides the
# number of runs and the first result is kept from it).
# Returns list(times = named list of numeric vectors, warm_s = named
# numeric, first = named list of the warm-up (or first) results).
interleave <- function(arms, reps = NULL, warmup = TRUE, verbose = TRUE) {
  nm <- names(arms)
  el <- function(r) if (is.list(r)) r$t else r
  first <- list(); warm_s <- setNames(rep(NA_real_, length(nm)), nm)
  times <- setNames(rep(list(numeric()), length(nm)), nm)
  for (a in nm) {
    invisible(gc(FALSE))
    r <- arms[[a]](TRUE)
    first[[a]] <- r
    warm_s[[a]] <- el(r)
    if (!warmup) times[[a]] <- el(r)
  }
  want <- if (is.null(reps)) vapply(warm_s, reps_for, 1L) else reps[nm]
  names(want) <- nm
  if (verbose) cat(sprintf("    warm-up %s -> runs %s\n",
                           paste(sprintf("%s %.3f s", nm, warm_s), collapse = ", "),
                           paste(want, collapse = "/")))
  repeat {
    todo <- nm[lengths(times) < want]
    if (!length(todo)) break
    for (a in todo) {
      invisible(gc(FALSE))
      times[[a]] <- c(times[[a]], el(arms[[a]](FALSE)))
    }
  }
  list(times = times, warm_s = warm_s, first = first)
}

# Summary columns for one arm's times.
time_cols <- function(t) {
  data.frame(runs = length(t), min_s = if (length(t)) min(t) else NA_real_,
             median_s = if (length(t)) stats::median(t) else NA_real_,
             max_s = if (length(t)) max(t) else NA_real_)
}

bench_uptime <- function() {
  tryCatch(paste(system("uptime", intern = TRUE), collapse = " "),
           error = function(e) NA_character_)
}
bench_load <- function() sub(".*load averages?: *", "", bench_uptime())

# Writes <stem>_conditions.txt next to a results file: date, load averages
# at start and end, versions, CPU, and the method note.
bench_is_mac <- function() identical(Sys.info()[["sysname"]], "Darwin")

# CPU model and memory in GB, on macOS and Linux.
bench_cpu <- function() {
  out <- tryCatch(
    if (bench_is_mac()) {
      system("sysctl -n machdep.cpu.brand_string", intern = TRUE)
    } else {
      sub("^model name\\s*:\\s*", "", grep("^model name", readLines("/proc/cpuinfo"), value = TRUE)[1])
    }, error = function(e) NA_character_, warning = function(w) NA_character_)
  if (length(out)) out[1] else NA_character_
}
bench_mem_gb <- function() {
  tryCatch(
    if (bench_is_mac()) {
      round(as.numeric(system("sysctl -n hw.memsize", intern = TRUE)) / 2^30)
    } else {
      kb <- as.numeric(gsub("[^0-9]", "", grep("^MemTotal", readLines("/proc/meminfo"), value = TRUE)))
      round(kb / 2^20)
    }, error = function(e) NA, warning = function(w) NA)
}

# The command prefix that reports a child's peak memory: BSD time on macOS
# (kept awake with caffeinate), GNU time on Linux.
bench_time_args <- function() if (bench_is_mac()) c("-l", "caffeinate", "-is") else "-v"

# Peak resident memory in MB and wall seconds from the stderr of that command.
bench_parse_time <- function(err) {
  if (bench_is_mac()) {
    rss <- as.numeric(sub("^ *([0-9]+) +maximum resident set size.*", "\\1",
                          grep("maximum resident set size", err, value = TRUE))) / 2^20
    wall <- as.numeric(sub("^ *([0-9.]+) real.*", "\\1", grep(" real ", err, value = TRUE)))
  } else {
    rss <- as.numeric(sub(".*: *", "", grep("Maximum resident set size", err, value = TRUE))) / 1024
    w <- sub(".*\\): *", "", grep("Elapsed \\(wall clock\\)", err, value = TRUE))
    wall <- if (length(w)) sum(as.numeric(strsplit(w, ":")[[1]]) * rev(c(1, 60, 3600)[seq_along(strsplit(w, ":")[[1]])])) else numeric()
  }
  list(mb = if (length(rss)) rss[1] else NA_real_, wall = if (length(wall)) wall[1] else NA_real_)
}

write_conditions <- function(stem, start_uptime, extra = character()) {
  cpu <- bench_cpu()
  mem <- bench_mem_gb()
  lines <- c(
    paste("date:", format(Sys.time(), "%Y-%m-%d %H:%M:%S %Z")),
    paste("uptime at start:", start_uptime),
    paste("uptime at end:", bench_uptime()),
    paste("R:", R.version.string),
    paste("ggplot2:", as.character(utils::packageVersion("ggplot2"))),
    paste("ggfast:", as.character(utils::packageVersion("ggfast"))),
    paste("ragg:", as.character(utils::packageVersion("ragg"))),
    paste("cpu:", cpu, if (!is.na(mem)) sprintf("(%d cores, %s GB)", parallel::detectCores(), mem)),
    extra,
    paste("note: timings are minima of interleaved runs (one untimed warm-up per arm,",
          "then the arms in turn, gc() before each run); median and max",
          "are in the results file. Runs per arm: 20 under 1 s,",
          "15 under 2 s, 10 under 10 s, 5 under 120 s, else 3."))
  f <- paste0(stem, "_conditions.txt")
  writeLines(lines, f)
  invisible(f)
}
