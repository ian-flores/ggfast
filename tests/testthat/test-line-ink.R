library(ggplot2)

# geom_line_fast() and geom_step_fast() raster mode: the full line is drawn
# by the path kernel (rows sorted as GeomLine sorts them, steps expanded as
# stairstep() expands them), so these tests compare against ragg pixel by
# pixel, as test-path-ink.R does for geom_path_fast().

li_walk <- function(n, seed = 5, groups = 1L) {
  set.seed(seed)
  data.frame(x = seq_len(n) + runif(n), y = cumsum(rnorm(n)),
             g = rep(letters[seq_len(groups)], length.out = n),
             f = rep(c("p", "q"), each = ceiling(n / 2))[seq_len(n)])
}

li_render <- function(p, w = 500, h = 350, res = 72) {
  f <- withr::local_tempfile(fileext = ".png")
  ragg::agg_png(f, w, h, res = res)
  tryCatch(print(p), finally = grDevices::dev.off())
  png::readPNG(f) * 255
}

li_mode <- function(p) p@layers[[1]]$last_reduction$mode

# Identical except where the coverage is exactly 128 of 255: black at alpha
# 128 cannot be stored in a nativeRaster (it is NA_integer_), so the kernel
# stores it with red 1, one level off in red (see test-path-ink.R).
expect_same_png <- function(A, B, label) {
  expect_lte(max(abs(A - B)), 1, label = label)
  expect_identical(A[, , -1], B[, , -1], label = label)
}

test_that("raster mode draws a line and its steps exactly like geom_line() / geom_step()", {
  # Measured 2026-12-08 (macOS, ragg 1.5.0): identical PNGs (but for the
  # alpha 128 note) at every panel offset and both resolutions below.
  d <- li_walk(2e4)
  base <- theme_minimal()
  for (res in c(72, 144)) for (sh in c(0, 0.3, 0.7)) {
    # the first ragg render at a new resolution in a session can lay out
    # text differently: warm up once per resolution
    if (sh == 0) li_render(ggplot(d[1:10, ], aes(x, y)) + geom_line() + base, res = res)
    th <- base + theme(plot.margin = margin(5.5 + sh, 5.5 + sh * 0.6, 5.5 + sh, 5.5 + sh))
    lab <- paste("res", res, "shift", sh)
    p <- ggplot(d, aes(x, y)) + geom_line_fast(raster = TRUE, n_bins = 100) + th
    expect_same_png(li_render(ggplot(d, aes(x, y)) + geom_line() + th, res = res),
                    li_render(p, res = res), lab)
    expect_identical(li_mode(p), "raster")
    for (dir in c("hv", "vh", "mid")) {
      p <- ggplot(d, aes(x, y)) + geom_step_fast(raster = TRUE, n_bins = 100, direction = dir) + th
      expect_same_png(li_render(ggplot(d, aes(x, y)) + geom_step(direction = dir) + th, res = res),
                      li_render(p, res = res), paste(lab, dir))
      expect_identical(li_mode(p), "raster")
    }
  }
})

test_that("raster mode: row order, ties, groups and orientation follow ggplot2", {
  d <- li_walk(2e4, groups = 3L)
  sh <- d[sample(nrow(d)), ]
  # ties in x: the rows of one x are joined in data order
  ties <- data.frame(x = rep(seq_len(1000), each = 20), y = cumsum(rnorm(2e4)))
  ties <- ties[sample(nrow(ties)), ]
  cases <- list(
    shuffled = list(sh, aes(x, y), NULL),
    ties = list(ties, aes(x, y), NULL),
    groups = list(sh, aes(x, y, colour = g), NULL),
    alpha = list(sh, aes(x, y, colour = g), NULL, list(alpha = 0.6, linewidth = 1.3)),
    reverse = list(sh, aes(x, y), scale_x_reverse()),
    flip = list(sh, aes(x, y), coord_flip()),
    facets = list(sh, aes(x, y, colour = g), facet_wrap(~f, scales = "free")))
  for (nm in names(cases)) {
    cs <- cases[[nm]]
    extra <- if (length(cs) > 3) cs[[4]] else list()
    for (geom in c("line", "step")) {
      stock <- if (geom == "line") geom_line else geom_step
      fast <- if (geom == "line") geom_line_fast else geom_step_fast
      p <- ggplot(cs[[1]], cs[[2]]) + do.call(fast, c(extra, raster = TRUE, n_bins = 100)) + cs[[3]]
      A <- li_render(ggplot(cs[[1]], cs[[2]]) + do.call(stock, extra) + cs[[3]])
      B <- li_render(p)
      lab <- paste(nm, geom)
      expect_identical(li_mode(p), "raster", label = lab)
      if (nm %in% c("groups", "alpha", "facets")) {
        # overlapping groups of different colours (or alpha below 1) are
        # composited in floating point (ragg: 8 bits per group), within 3
        # levels (measured max 3, in 1.5 percent of pixels)
        expect_lte(max(abs(A - B)), 3 + 3, label = lab)
      } else {
        expect_same_png(A, B, lab)
      }
    }
  }
  # orientation = "y": sorted along y; for steps "hv" and "vh" swap
  o <- data.frame(y = seq_len(2e4) + runif(2e4), x = cumsum(rnorm(2e4)))
  o <- o[sample(nrow(o)), ]
  p <- ggplot(o, aes(x, y)) + geom_line_fast(orientation = "y", raster = TRUE, n_bins = 100)
  expect_same_png(li_render(ggplot(o, aes(x, y)) + geom_line(orientation = "y")), li_render(p), "line y")
  for (dir in c("hv", "vh", "mid")) {
    p <- ggplot(o, aes(x, y)) + geom_step_fast(orientation = "y", direction = dir, raster = TRUE, n_bins = 100)
    expect_same_png(li_render(ggplot(o, aes(x, y)) + geom_step(orientation = "y", direction = dir)),
                    li_render(p), paste("step y", dir))
  }
})

test_that("raster mode: NA, Inf, limits and log scales, with geom_line()'s warning", {
  d <- li_walk(2e4)
  d <- d[sample(nrow(d)), ]
  d$x[c(3, 700, 9000)] <- NA
  d$y[c(1, 2, 5000, 5001, 12000)] <- NA
  d$y[7000] <- Inf
  d$y[8000] <- -Inf
  l <- transform(d, x = exp(x / 4000))
  cases <- list(
    na = list(d, NULL),
    limits = list(d, scale_x_continuous(limits = c(2000, 15000))),
    ylimits = list(d, scale_y_continuous(limits = c(-60, 20))),
    zoom = list(d, coord_cartesian(xlim = c(2000, 15000), ylim = c(-60, 20))),
    log = list(l, scale_x_log10()))
  warns <- function(p) {
    w <- character()
    withCallingHandlers(li_render(p), warning = function(e) {
      w <<- c(w, conditionMessage(e)); invokeRestart("muffleWarning")
    })
    w
  }
  for (nm in names(cases)) {
    cs <- cases[[nm]]
    for (geom in c("line", "step")) {
      stock <- if (geom == "line") geom_line() else geom_step()
      fast <- if (geom == "line") geom_line_fast(raster = TRUE, n_bins = 100) else
        geom_step_fast(raster = TRUE, n_bins = 100)
      lab <- paste(nm, geom)
      p <- ggplot(cs[[1]], aes(x, y)) + fast + cs[[2]]
      A <- suppressWarnings(li_render(ggplot(cs[[1]], aes(x, y)) + stock + cs[[2]]))
      B <- suppressWarnings(li_render(p))
      expect_identical(li_mode(p), "raster", label = lab)
      # Inf rows map to the panel edge in floating point here and in grid
      # (as for geom_path_fast(): max 1 level, headroom 2)
      expect_lte(max(abs(A - B)), 2, label = lab)
      # the same "Removed n rows" warning, at draw time
      expect_identical(warns(p), warns(ggplot(cs[[1]], aes(x, y)) + stock + cs[[2]]), label = lab)
    }
  }
  # a step drops the rows outside its first and last complete row in data
  # order before stairstep() sorts the rest: here rows 1 and 2 (x in the
  # middle of the line) are dropped, not drawn as a break
  s <- li_walk(2e4)
  s <- s[c(10000:10001, 1:9999, 10002:2e4), ]
  s$y[1:2] <- NA
  p <- ggplot(s, aes(x, y)) + geom_step_fast(raster = TRUE, n_bins = 100)
  expect_same_png(suppressWarnings(li_render(ggplot(s, aes(x, y)) + geom_step())),
                  suppressWarnings(li_render(p)), "step leading NA")
})

test_that("raster = NA draws a noisy line as an image and a smooth one from its M4 rows", {
  withr::local_options(ggfast.raster = NA)
  # with no device open the layer assumes 2000 x 1250 px
  n <- 3e5
  t <- seq_len(n)
  smooth <- data.frame(x = t, y = sin(t / n * 6 * pi))
  walk <- data.frame(x = t, y = cumsum(rnorm(n)))
  for (fast in list(geom_line_fast, geom_step_fast)) {
    p <- ggplot(smooth, aes(x, y)) + fast()
    invisible(ggplot_build(p))
    expect_identical(li_mode(p), "rows")
    expect_lte(p@layers[[1]]$last_reduction$excess_travel, 0.05)
    p <- ggplot(walk, aes(x, y)) + fast()
    invisible(ggplot_build(p))
    expect_identical(li_mode(p), "raster")
    expect_gt(p@layers[[1]]$last_reduction$excess_travel, 1)
    p <- ggplot(walk, aes(x, y)) + fast(raster = FALSE)
    invisible(ggplot_build(p))
    expect_identical(li_mode(p), "rows")
  }
  # small data is drawn as it is (no reduction, no image)
  p <- ggplot(walk[1:1000, ], aes(x, y)) + geom_line_fast(raster = TRUE)
  expect_identical(nrow(layer_data(p)), 1000L)
  expect_error(geom_line_fast(raster = "yes"), "raster")
  expect_error(geom_step_fast(raster = c(TRUE, FALSE)), "raster")
})

test_that("raster mode hands ggplot2 a few rows, independent of the data size", {
  for (n in c(2e4, 2e5)) {
    d <- li_walk(n, groups = 3L)
    p <- ggplot(d, aes(x, y, colour = g)) + geom_line_fast(raster = TRUE, n_bins = 100) + facet_wrap(~f)
    ld <- layer_data(p)
    r <- p@layers[[1]]$last_reduction
    expect_lte(r$n_out, 2 * 2 + 3 * 2)
    expect_identical(nrow(ld), r$n_out)
    expect_identical(r$n_in, as.integer(n))
    expect_identical(sort(unique(ld$colour)), sort(unique(layer_data(
      ggplot(d[1:10, ], aes(x, y, colour = g)) + geom_line())$colour)))
  }
})

test_that("unsupported combinations draw the M4 rows, with one message", {
  d <- li_walk(2e4)
  d$z <- seq_len(nrow(d))
  cases <- list(
    linetype = list(aes(x, y), list(linetype = "dashed"), "linetype other than solid"),
    mapped_linetype = list(aes(x, y, linetype = f), list(), "mapped linetype"),
    arrow = list(aes(x, y), list(arrow = grid::arrow()), "arrows"),
    mitre = list(aes(x, y), list(linejoin = "mitre"), "linejoin"),
    colour_varies = list(aes(x, y, colour = z), list(), "colour that varies within a group"),
    position = list(aes(x, y), list(position = position_nudge(y = 1)), "position"))
  for (geom in c("line", "step")) for (nm in names(cases)) {
    ggfast:::compat_reset()
    cs <- cases[[nm]]
    fast <- if (geom == "line") geom_line_fast else geom_step_fast
    p <- ggplot(d, cs[[1]]) + do.call(fast, c(cs[[2]], raster = TRUE, n_bins = 100))
    lab <- paste(geom, nm)
    expect_message(ld <- layer_data(p), cs[[3]], label = lab)
    expect_identical(li_mode(p), "rows", label = lab)
    expect_identical(nrow(ld), p@layers[[1]]$last_reduction$n_out, label = lab)
  }
  ggfast:::compat_reset()
})

test_that("draw time: clip = 'off' draws the M4 rows as geom_line_fast(raster = FALSE) does", {
  ggfast:::compat_reset()
  on.exit(ggfast:::compat_reset())
  d <- li_walk(2e4)
  d <- d[sample(nrow(d)), ]
  for (geom in c("line", "step")) {
    fast <- if (geom == "line") geom_line_fast else geom_step_fast
    off <- coord_cartesian(clip = "off")
    p <- ggplot(d, aes(x, y)) + fast(raster = TRUE, n_bins = 200) + off
    expect_message(B <- li_render(p), "does not clip", label = geom)
    A <- li_render(ggplot(d, aes(x, y)) + fast(raster = FALSE, n_bins = 200) + off)
    expect_identical(A, B, label = geom)
  }
})

test_that("C13 failing: lines and steps draw their M4 rows, with one message", {
  ggfast:::compat_reset()
  on.exit(ggfast:::compat_reset())
  local_mocked_bindings(compat_path_ink_probe = function() stop("simulated"), .package = "ggfast")
  d <- li_walk(2e4)
  p <- ggplot(d, aes(x, y)) + geom_line_fast(raster = TRUE, n_bins = 100)
  expect_message(layer_data(p), "does not behave as expected")
  expect_identical(li_mode(p), "rows")
  p <- ggplot(d, aes(x, y)) + geom_step_fast(raster = TRUE, n_bins = 100)
  expect_message(layer_data(p), "does not behave as expected")
  expect_identical(li_mode(p), "rows")
})

test_that("line_na_removed_raw counts the rows GeomPath$handle_na() drops after sorting", {
  set.seed(3)
  for (k in 1:30) {
    n <- 40
    x <- sample(c(1:8, NA), n, TRUE)
    y <- sample(c(rnorm(5), NA), n, TRUE)
    g <- sample(1:3, n, TRUE)
    df <- data.frame(x = x, y = y, group = g, PANEL = factor(1))
    df <- df[order(df$PANEL, df$group, df$x), ]
    kept <- ggplot2::GeomLine$handle_na(df, list(na.rm = TRUE))
    expect_identical(ggfast:::line_na_removed_raw(as.double(x), y, g, 3L),
                     nrow(df) - nrow(kept), label = k)
  }
})

test_that("the option ggfast.raster sets the default of raster; the argument overrides it", {
  n <- 3e5
  walk <- data.frame(x = seq_len(n), y = cumsum(rnorm(n)))
  mode_of <- function(l) {
    p <- ggplot(walk, aes(x, y)) + l
    invisible(ggplot_build(p))
    p@layers[[1]]$last_reduction$mode
  }
  # with no device open the layers assume 2000 x 1250 px; n_bins makes the
  # path's reduction keep most rows (dense) so its raster = NA gives an image
  fast <- list(line = function(...) geom_line_fast(...),
               step = function(...) geom_step_fast(...),
               path = function(...) geom_path_fast(n_bins = 2000, ...))
  for (k in names(fast)) {
    withr::with_options(list(ggfast.raster = FALSE), {
      expect_identical(mode_of(fast[[k]]()), "rows", label = paste(k, "option FALSE"))
      expect_identical(mode_of(fast[[k]](raster = TRUE)), "raster", label = paste(k, "argument TRUE"))
      expect_identical(mode_of(fast[[k]](raster = NA)), "raster", label = paste(k, "argument NA"))
    })
    withr::with_options(list(ggfast.raster = TRUE), {
      expect_identical(mode_of(fast[[k]]()), "raster", label = paste(k, "option TRUE"))
      expect_identical(mode_of(fast[[k]](raster = FALSE)), "rows", label = paste(k, "argument FALSE"))
    })
    withr::with_options(list(ggfast.raster = NA), {
      expect_identical(mode_of(fast[[k]]()), "raster", label = paste(k, "option NA"))
    })
    # invalid values, as argument or option
    expect_error(fast[[k]](raster = "no"), "must be NA, TRUE or FALSE")
    withr::with_options(list(ggfast.raster = "no"), {
      expect_error(fast[[k]](), "ggfast.raster")
    })
    withr::with_options(list(ggfast.raster = c(TRUE, FALSE)), {
      expect_error(fast[[k]](), "ggfast.raster")
    })
  }
})
