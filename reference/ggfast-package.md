# ggfast: Fast 'ggplot2' Layers for Large Data

Line and scatter plot layers for 'ggplot2' that reduce large data to
what the output device can show before 'ggplot2' processes it.
geom_line_fast() keeps the first, last, lowest and highest point of each
line in each of a few buckets per pixel (M4 decimation).
geom_point_fast() counts the points in each pixel and draws one count
image per panel, with a count legend and optional blending of discrete
colours. Histogram, 2D bin and hexagon layers give the same output as
'ggplot2' and count in 'Rust'; density layers give the same curves and
contours up to rounding. The reduction runs in 'Rust' code. The layers
can also read 'DuckDB', database and 'Arrow' data in batches of rows.

## See also

Useful links:

- <https://github.com/ian-flores/ggfast>

- <https://ian-flores.github.io/ggfast/>

- Report bugs at <https://github.com/ian-flores/ggfast/issues>

## Author

Ian Flores (maintainer; contact address in the DESCRIPTION file).
Copyright of ported and vendored code is in the COPYRIGHTS file.
