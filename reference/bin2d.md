# 2D count binning to a w x h grid (Rust)

Orientation: returns an integer matrix with `w` rows and `h` columns.
Element (`i`, `j`) is the number of points in x-bin `i` (left to right)
and y-bin `j` (bottom to top), i.e. the same layout as
`table(xbin, ybin)`. The bin of a value `v` is the floor of
`(v - lo) * n / (hi - lo)`, clamped to the last bin, so points exactly
on `xmax` or `ymax` land in the last bin. Points that are non-finite, or
outside the x range (`xmin` to `xmax`) or the y range (`ymin` to
`ymax`), are skipped.

## Usage

``` r
bin2d(x, y, xmin, xmax, ymin, ymax, w, h, parallel = FALSE)
```

## Arguments

- x, y:

  Numeric vectors of equal length.

- xmin, xmax, ymin, ymax:

  Finite binning range (inclusive).

- w, h:

  Number of bins in x and y.

- parallel:

  Use the rayon multi-threaded kernel.

## Value

Integer matrix `w x h`.
