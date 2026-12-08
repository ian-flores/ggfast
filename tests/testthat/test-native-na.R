# Black at alpha 128 packs to -2^31 in a nativeRaster, the bit pattern of
# NA_integer_. Devices read it as that colour; packing it must not warn.
test_that("black at half alpha packs without a warning and draws as itself", {
  expect_no_warning(v <- colours_to_native(c("#00000080", "#000000FF", "#FF000080")))
  expect_identical(v[1], NA_integer_)
  expect_false(anyNA(v[-1]))
  skip_if_not_installed("ragg")
  cap <- ragg::agg_capture(width = 20, height = 20, units = "px", background = "white")
  on.exit(grDevices::dev.off())
  m <- matrix(v[1], 4, 4)
  class(m) <- "nativeRaster"
  attr(m, "channels") <- 4L
  grid::grid.raster(m, interpolate = FALSE)
  px <- grDevices::col2rgb(cap()[10, 10])[, 1]
  expect_true(all(abs(px - 127.5) <= 1))
})
