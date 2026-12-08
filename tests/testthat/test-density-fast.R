library(ggplot2)

test_that("same curves as geom_density() for kernels, bandwidths, adjust, n and trim", {
  d <- dens_awkward()
  base <- ggplot(d, aes(x))
  args <- c(
    list(list()),
    lapply(ggfast:::dens_kernels, function(k) list(kernel = k)),
    list(
      list(kernel = "epan", adjust = 0.3),               # partial kernel name, as density()
      list(bw = "nrd"), list(bw = "NRD0"), list(bw = 0.25), list(bw = c(0.4, 9)),
      list(bw = "ucv"), list(bw = "bcv"), list(bw = "SJ"), list(bw = "sj-dpi"),
      list(adjust = 2.5, n = 64), list(n = 2000),        # n rounded up to 2048 inside
      list(n = 3), list(trim = TRUE), list(trim = TRUE, bw = "nrd", n = 700)))
  for (a in args) {
    expect_dens_same(base, do.call(geom_density, a), do.call(geom_density_fast, a))
  }
})

test_that("bounds: reflection, removed points and their warning", {
  d <- dens_awkward()
  base <- ggplot(d, aes(x))
  for (b in list(c(0, Inf), c(-Inf, 2), c(-1, 3), c(-10, 10), c(-Inf, Inf))) {
    expect_dens_same(base, geom_density(bounds = b), geom_density_fast(bounds = b))
    expect_dens_same(base, geom_density(bounds = b, trim = TRUE, kernel = "biweight"),
                     geom_density_fast(bounds = b, trim = TRUE, kernel = "biweight"))
  }
  # reversed bounds keep no point (ggplot2 checks them unsorted): ggplot2's code
  expect_dens_same(base, geom_density(bounds = c(3, -1)), geom_density_fast(bounds = c(3, -1)),
                   stock_groups = 1L)
  r <- expect_dens_same(ggplot(d, aes(x, weight = w, colour = g)),
                        geom_density(bounds = c(0, 4)), geom_density_fast(bounds = c(0, 4)))
  expect_true(any(grepl("outside of `bounds`", r$fast$msgs)))
})

test_that("weights, groups, positions, facets and orientation", {
  d <- dens_awkward()
  # double and integer weights; weights with zeros
  expect_dens_same(ggplot(d, aes(x, weight = w)), geom_density(), geom_density_fast())
  expect_dens_same(ggplot(d, aes(x, weight = wi)), geom_density(), geom_density_fast())
  expect_dens_same(ggplot(d, aes(x, weight = wi, fill = g)), geom_density(bw = "SJ"),
                   geom_density_fast(bw = "SJ"))
  for (pos in c("identity", "stack", "fill")) {
    expect_dens_same(ggplot(d, aes(x, fill = g)), geom_density(position = pos),
                     geom_density_fast(position = pos))
  }
  expect_dens_same(ggplot(d, aes(x, colour = g, linetype = f)) + facet_wrap(~f),
                   geom_density(adjust = 0.7), geom_density_fast(adjust = 0.7))
  expect_dens_same(ggplot(d, aes(x, fill = g)) + facet_grid(f ~ g, scales = "free"),
                   geom_density(position = "stack", trim = TRUE),
                   geom_density_fast(position = "stack", trim = TRUE))
  expect_dens_same(ggplot(d, aes(y = x, fill = g)), geom_density(position = "stack"),
                   geom_density_fast(position = "stack"))
  expect_dens_same(ggplot(d, aes(x, group = f, colour = g)), geom_density(),
                   geom_density_fast())
  # computed variables mapped
  expect_dens_same(ggplot(d, aes(x, after_stat(count), fill = g)),
                   geom_density(position = "stack"), geom_density_fast(position = "stack"))
  expect_dens_same(ggplot(d, aes(x, after_stat(scaled), weight = w, colour = g)),
                   geom_density(), geom_density_fast())
})

test_that("transformed scales, Date and date-time x", {
  d <- dens_awkward()
  pos <- d[is.finite(d$x) & d$x > 0, , drop = FALSE]
  expect_dens_same(ggplot(pos, aes(x)) + scale_x_log10(), geom_density(), geom_density_fast())
  expect_dens_same(ggplot(pos, aes(x, fill = g)) + scale_x_sqrt(),
                   geom_density(bounds = c(0, Inf)), geom_density_fast(bounds = c(0, Inf)))
  set.seed(3)
  dd <- data.frame(x = as.Date("2024-01-01") + sample(0:400, 2000, TRUE))
  expect_dens_same(ggplot(dd, aes(x)), geom_density(), geom_density_fast())
  dt <- data.frame(x = as.POSIXct("2024-03-30", tz = "UTC") + runif(2000, 0, 86400 * 3))
  expect_dens_same(ggplot(dt, aes(x)), geom_density(bw = "nrd"), geom_density_fast(bw = "nrd"))
})

test_that("missing and infinite values: the same rows removed and reported", {
  d <- dens_awkward()
  r <- expect_dens_same(ggplot(d, aes(x)), geom_density(), geom_density_fast())
  expect_true(any(grepl("Removed 4 rows", r$fast$msgs)))
  expect_dens_same(ggplot(d, aes(x)), geom_density(na.rm = TRUE), geom_density_fast(na.rm = TRUE))
  # only missing values: nothing reaches the stat
  na <- data.frame(x = c(NA, NaN, NA))
  a <- bins_build(ggplot(na, aes(x)) + geom_density())
  b <- bins_build(ggplot(na, aes(x)) + geom_density_fast())
  expect_identical(b, a)
})

test_that("not reduced: limits, stage(), continuous aesthetics, missing weights", {
  d <- dens_awkward()
  expect_dens_same(ggplot(d, aes(x)) + xlim(-1, 4), geom_density(), geom_density_fast(),
                   mode = "full")
  expect_dens_same(ggplot(d, aes(x)) + scale_x_continuous(limits = c(-1, 4)),
                   geom_density(bounds = c(0, Inf)), geom_density_fast(bounds = c(0, Inf)),
                   mode = "full")
  expect_dens_same(ggplot(d, aes(stage(x, after_scale = x))), geom_density(),
                   geom_density_fast(), mode = "full")
  expect_dens_same(ggplot(d, aes(x, alpha = y)), geom_density(), geom_density_fast(),
                   mode = "full")
  # missing weights: density() stops, ggplot2 reports the failed computation
  d$wn <- d$w
  d$wn[3] <- NA
  expect_dens_same(ggplot(d, aes(x, weight = wn)), geom_density(), geom_density_fast(),
                   mode = "full", stock_groups = 1L)
})

test_that("cases handed to ggplot2's code give its results, warnings and errors", {
  d <- dens_awkward()
  # fewer than two points in a group
  one <- data.frame(x = c(1, 2, 3, 4, 5), g = c("a", "a", "a", "a", "b"))
  expect_dens_same(ggplot(one, aes(x, colour = g)), geom_density(), geom_density_fast(),
                   stock_groups = 1L)
  # fewer than two points inside the bounds
  expect_dens_same(ggplot(one, aes(x)), geom_density(bounds = c(4.5, Inf)),
                   geom_density_fast(bounds = c(4.5, Inf)), stock_groups = 1L)
  # negative weights, a bad bandwidth, an unknown rule or kernel
  d$wneg <- d$w - 1
  expect_dens_same(ggplot(d, aes(x, weight = wneg)), geom_density(), geom_density_fast(),
                   stock_groups = 1L)
  expect_dens_same(ggplot(d, aes(x)), geom_density(bw = -1), geom_density_fast(bw = -1),
                   stock_groups = 1L)
  expect_dens_same(ggplot(d, aes(x)), geom_density(bw = "nope"), geom_density_fast(bw = "nope"),
                   stock_groups = 1L)
  expect_dens_same(ggplot(d, aes(x)), geom_density(kernel = "box"),
                   geom_density_fast(kernel = "box"), stock_groups = 1L)
  # weights all zero inside the bounds
  z <- data.frame(x = c(-2, -1, 1, 2, 3), w = c(1, 1, 0, 0, 0))
  expect_dens_same(ggplot(z, aes(x, weight = w)), geom_density(bounds = c(0, Inf)),
                   geom_density_fast(bounds = c(0, Inf)), stock_groups = 1L)
})

test_that("bandwidth rules on ties: zero spread and zero IQR", {
  same <- data.frame(x = rep(2.5, 300))
  expect_dens_same(ggplot(same, aes(x)), geom_density(), geom_density_fast())
  zero <- data.frame(x = rep(0, 300))
  expect_dens_same(ggplot(zero, aes(x)), geom_density(), geom_density_fast())
  ties <- data.frame(x = c(rep(1, 200), 0, 5, 9))
  expect_dens_same(ggplot(ties, aes(x)), geom_density(), geom_density_fast())
  # bw.nrd() is 0 here: ggplot2 stops, and reports the failed computation
  expect_dens_same(ggplot(ties, aes(x)), geom_density(bw = "nrd"), geom_density_fast(bw = "nrd"),
                   stock_groups = 1L)
})

test_that("stat_density() drawn as areas, lines and points", {
  d <- dens_awkward()
  for (g in c("area", "line", "point", "path")) {
    st <- stat_density(geom = g)
    expect_identical(st$stat, StatDensity)
    fast <- ggfast:::dens_fast_layer(stat_density(geom = g), "density", NULL, "test")
    expect_dens_same(ggplot(d, aes(x, fill = g)), st, fast)
  }
})

test_that("other stats are drawn by geom_density(), with a message", {
  ggfast:::compat_reset()
  expect_message(l <- geom_density_fast(stat = "identity"), "computes only")
  expect_identical(l$stat, StatIdentity)
  ggfast:::compat_reset()
})

test_that("measured accuracy at 1e5 rows is far inside the stated tolerance", {
  set.seed(9)
  d <- data.frame(x = c(rnorm(5e4), rgamma(5e4, 2)), g = rep(c("a", "b"), each = 5e4),
                  w = runif(1e5))
  a <- layer_data(ggplot(d, aes(x, weight = w, fill = g)) + geom_density(bounds = c(-5, Inf)))
  b <- layer_data(ggplot(d, aes(x, weight = w, fill = g)) +
                    geom_density_fast(bounds = c(-5, Inf)))
  expect_lt(dens_max_rel(a, b), 1e-12)
})
