library(ggplot2)

# bins_awkward() plus discrete columns of every kind
bars_awkward <- function() {
  d <- bins_awkward()
  set.seed(12)
  n <- nrow(d)
  d$lg <- sample(c(TRUE, FALSE, NA), n, TRUE)
  d$ch <- sample(c("b", "a", NA, "c"), n, TRUE)
  d$fa <- factor(sample(c("lo", "mid", NA), n, TRUE), levels = c("mid", "lo", "unused"))
  d$xi <- sample(-3:5, n, TRUE)
  d$dt <- as.Date("2024-01-01") + sample(0:20, n, TRUE)
  d$tm <- as.POSIXct("2024-03-30 12:00:00", tz = "UTC") + sample(0:9, n, TRUE) * 3600
  d
}

expect_bar_same <- function(base, ..., mode = "reduced", tolerance = NULL) {
  expect_bins_same(base, geom_bar(...), geom_bar_fast(...), mode = mode,
                   tolerance = tolerance, rust = mode == "reduced")
}

test_that("same bars as geom_bar() for x of every class", {
  d <- bars_awkward()
  for (v in c("g", "ch", "fa", "k", "lg", "xi", "x", "dt", "tm")) {
    expect_bar_same(ggplot(d, aes(.data[[v]])))
  }
  # NA level dropped or kept, unused levels dropped or kept
  expect_bar_same(ggplot(d, aes(fa)) + scale_x_discrete(drop = FALSE))
  expect_bar_same(ggplot(d, aes(ch)), na.rm = TRUE)
  expect_bar_same(ggplot(d, aes(x)), na.rm = TRUE)
})

test_that("positions, fill and colour groups, width and just", {
  d <- bars_awkward()
  for (pos in c("stack", "dodge", "dodge2", "fill", "identity")) {
    expect_bar_same(ggplot(d, aes(g, fill = f)), position = pos)
    expect_bar_same(ggplot(d, aes(xi, fill = f)), position = pos)
  }
  expect_bar_same(ggplot(d, aes(g, fill = f, colour = k)))
  expect_bar_same(ggplot(d, aes(g, group = f, fill = k)))
  expect_bar_same(ggplot(d, aes(g, fill = f)), width = 0.4)
  expect_bar_same(ggplot(d, aes(g, fill = f)), just = 0, position = "dodge")
  expect_bar_same(ggplot(d, aes(x, fill = f)), fill = "grey40", colour = "white")
  # legends and labels are the same objects
  p <- ggplot(d, aes(g, fill = f)) + geom_bar()
  q <- ggplot(d, aes(g, fill = f)) + geom_bar_fast()
  bp <- ggplot_build(p); bq <- ggplot_build(q)
  expect_identical(bq$plot@labels, bp$plot@labels)
  expect_identical(get_guide_data(bq, "fill"), get_guide_data(bp, "fill"))
})

test_that("orientation, coords and after_stat mappings", {
  d <- bars_awkward()
  expect_bar_same(ggplot(d, aes(y = g, fill = f)))
  expect_bar_same(ggplot(d, aes(y = x)))
  expect_bar_same(ggplot(d, aes(g)), orientation = "x")
  expect_bar_same(ggplot(d, aes(g, fill = f)) + coord_flip())
  expect_bar_same(ggplot(d, aes(g)) + coord_polar())
  expect_bar_same(ggplot(d, aes(g, y = after_stat(prop), group = 1)))
  expect_bar_same(ggplot(d, aes(g, fill = after_stat(count))))
  expect_bar_same(ggplot(d, aes(g, y = after_stat(count / max(count)), fill = f)),
                  position = "dodge")
})

test_that("weights: integer weights exact, double weights to 1e-12", {
  d <- bars_awkward()
  expect_bar_same(ggplot(d, aes(g, weight = wi, fill = f)))
  # sums of doubles: ggplot2 adds in rowsum() order, Rust per row chunk
  expect_bar_same(ggplot(d, aes(g, weight = w, fill = f)), tolerance = 1e-12)
  expect_bar_same(ggplot(d, aes(x, weight = w)), tolerance = 1e-12)
  # a weight constant within a group is kept as a column, as in ggplot2
  d$wc <- ifelse(d$g == "a", 2L, 1L)
  r <- expect_bar_same(ggplot(d, aes(g, weight = wc)))
  d$wc[d$g == "a"][7] <- 3L
  expect_bar_same(ggplot(d, aes(g, weight = wc)))
  # missing or infinite weights, and integer sums that overflow: ggplot2 counts
  d$wn <- d$wi; d$wn[c(3, 50)] <- NA
  expect_bar_same(ggplot(d, aes(g, weight = wn)), mode = "full")
  d$wbig <- rep(.Machine$integer.max, nrow(d))
  expect_bar_same(ggplot(d, aes(g, weight = wbig)), mode = "full")
})

test_that("facets with fixed and free scales, grid and margins", {
  d <- bars_awkward()
  base <- ggplot(d, aes(g, fill = f))
  expect_bar_same(base + facet_wrap(~k))
  expect_bar_same(base + facet_wrap(~ch, scales = "free"))
  expect_bar_same(ggplot(d, aes(x, fill = f)) + facet_wrap(~k, scales = "free_x"))
  expect_bar_same(base + facet_grid(k ~ lg, margins = TRUE), position = "dodge")
  # a facet variable the layer data does not have: the layer is repeated
  other <- data.frame(g = c("a", "b", "c"), f = c("p", "q", "q"))
  expect_bins_same(ggplot(other, aes(g)) + facet_wrap(~f) + geom_point(aes(y = 1)),
                   geom_bar(data = d[, c("g", "k")], aes(g)),
                   geom_bar_fast(data = d[, c("g", "k")], aes(g)))
})

test_that("transformed and limited scales", {
  d <- bars_awkward()
  pos <- d[is.finite(d$x) & d$x > 0, , drop = FALSE]
  expect_bar_same(ggplot(pos, aes(x)) + scale_x_log10())
  expect_bar_same(ggplot(d, aes(x)) + scale_x_log10())
  expect_bar_same(ggplot(d, aes(x)) + scale_x_reverse())
  # limits drop rows (each reported): not reduced
  expect_bar_same(ggplot(d, aes(x)) + xlim(-1, 2), mode = "full")
  expect_bar_same(ggplot(d, aes(g)) + scale_x_discrete(limits = c("a", "b")), mode = "full")
  expect_bar_same(ggplot(d, aes(ch)) + scale_x_discrete(na.translate = FALSE), mode = "full")
  # no NA, so na.translate = FALSE changes nothing: reduced
  expect_bar_same(ggplot(d, aes(g)) + scale_x_discrete(na.translate = FALSE))
})

test_that("cases that are not reduced still match", {
  d <- bars_awkward()
  expect_bar_same(ggplot(d, aes(g, fill = w)), mode = "full")
  expect_bar_same(ggplot(d, aes(stage(g, after_stat = x))), mode = "full")
  expect_bar_same(ggplot(d, aes(x)) + scale_x_binned(), mode = "full")
  d$hm <- as.difftime(d$xi, units = "mins")
  expect_bar_same(ggplot(d, aes(hm)), mode = "full")
  # x and y: ggplot2's error
  expect_error(layer_data(ggplot(d, aes(g, x)) + geom_bar_fast()), "must only have")
  # another stat: geom_bar()'s layer, with a message
  expect_message(l <- geom_bar_fast(stat = "identity"), "counts only")
  expect_identical(l$stat, StatIdentity)
})

test_that("empty and all-missing data", {
  na <- data.frame(x = c(NA, NaN, NA))
  expect_identical(bins_build(ggplot(na, aes(x)) + geom_bar_fast()),
                   bins_build(ggplot(na, aes(x)) + geom_bar()))
  na2 <- data.frame(x = c(NA_character_, NA))
  expect_bar_same(ggplot(na2, aes(x)))
  e <- data.frame(x = character())
  expect_identical(bins_build(ggplot(e, aes(x)) + geom_bar_fast()),
                   bins_build(ggplot(e, aes(x)) + geom_bar()))
})

test_that("the reduction keeps one row per bar and frees its values after the build", {
  set.seed(1)
  d <- data.frame(g = sample(letters[1:5], 1e4, TRUE), f = sample(c("a", "b"), 1e4, TRUE))
  l <- geom_bar_fast()
  invisible(layer_data(ggplot(d, aes(g, fill = f)) + l))
  st <- ggfast:::bins_last_build(l)
  expect_identical(st$mode, "reduced")
  expect_identical(st$n_out, 10L)
  expect_identical(st$rust, 10L)
  expect_null(l$ggfast_bins$sums)
  expect_null(l$ggfast_bins$standin_key)
  expect_identical(layer_data(ggplot(d, aes(g, fill = f)) + l),
                   layer_data(ggplot(d, aes(g, fill = f)) + geom_bar()))
})

test_that("draws the same pixels as geom_bar()", {
  skip_if_not_installed("ragg")
  d <- bars_awkward()
  png_of <- function(p) {
    f <- tempfile(fileext = ".png"); on.exit(unlink(f))
    ragg::agg_png(f, 400, 300); suppressWarnings(print(p)); grDevices::dev.off()
    readBin(f, "raw", file.size(f))
  }
  expect_identical(png_of(ggplot(d, aes(g, fill = f)) + geom_bar_fast(position = "dodge")),
                   png_of(ggplot(d, aes(g, fill = f)) + geom_bar(position = "dodge")))
})

test_that("large data: counts over several row chunks equal ggplot2's", {
  skip_on_cran()
  set.seed(7)
  n <- 2.5e6
  d <- data.frame(x = round(rnorm(n), 2), g = sample(c("a", "b", "c"), n, TRUE),
                  w = rep(1L, n))
  # the only differing weight is in the second chunk of rows (2^20 rows each)
  d$w[2e6] <- 2L
  expect_bar_same(ggplot(d, aes(g, fill = g, weight = w)))
  expect_bar_same(ggplot(d, aes(x, fill = g)))
})
