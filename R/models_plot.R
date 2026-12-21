# The two plots of the Models page (plans/0045-models-faq-asteroid-slice.md): inline SVG written by string building, no package and no
# image file, so both dashboard builds carry the same figure by construction. Every size comes from the geometry list `g`
# (CONFIG_MODELS$plot in config.R); every axis range comes from the data; colours come only from the dashboard's own classes
# (s-primary, l-muted, ... in dashboard/css/dashboard.css), so dark mode works. The only numbers typed in this file are 0, 1 and 2
# (the empty or first element, an identity, a half); a test fails on any other.

MODELS_SVG_ID_PREFIX <- "models-"

models_svg_attr <- function(...) {
  a <- list(...)
  paste0(" ", names(a), "=\"", vapply(a, function(v) gl_h(as.character(v)), character(1)), "\"", collapse = "")
}

# One number as SVG text, to the decimals the unit-less coordinate needs.
models_svg_num <- function(x) formatC(x, format = "f", digits = 1L)

# Ticks of an axis from the data: pretty() of the range, the text of each tick written with the decimals its step needs.
models_svg_ticks <- function(values, n) {
  at <- pretty(range(values), n = n)
  step <- if (length(at) > 1L) min(diff(at)) else 1
  list(at = at, text = formatC(at, format = "f", digits = max(0, -floor(log10(step)))))
}

models_svg_text <- function(x, y, text, ..., class = "s-label") {
  paste0("<text", models_svg_attr(x = models_svg_num(x), y = models_svg_num(y), ..., class = class), ">", gl_h(text), "</text>")
}

models_svg_line <- function(x1, y1, x2, y2, class = "l-muted", ...) {
  paste0("<line", models_svg_attr(x1 = models_svg_num(x1), y1 = models_svg_num(y1), x2 = models_svg_num(x2), y2 = models_svg_num(y2), class = class, ...), "/>")
}

# One marker: a circle, a square or a diamond centred on (x, y), in the class of its condition (the shape is a second cue besides colour).
models_svg_marker <- function(x, y, condition, g) {
  r <- g$point_r
  cls <- unname(g$condition_class[condition])
  shape <- unname(g$condition_shape[condition])
  if (identical(shape, "circle")) {
    return(paste0("<circle", models_svg_attr(cx = models_svg_num(x), cy = models_svg_num(y), r = r, class = cls), "/>"))
  }
  if (identical(shape, "square")) {
    side <- r - 1
    return(paste0("<rect", models_svg_attr(x = models_svg_num(x - side), y = models_svg_num(y - side), width = models_svg_num(side * 2),
                                           height = models_svg_num(side * 2), class = cls), "/>"))
  }
  if (identical(shape, "triangle")) { # a fourth shape, for the line plot of plan 0048 (four series)
    pts <- paste(c(paste(models_svg_num(x), models_svg_num(y - r)), paste(models_svg_num(x + r), models_svg_num(y + r)),
                   paste(models_svg_num(x - r), models_svg_num(y + r))), collapse = " ")
    return(paste0("<polygon", models_svg_attr(points = pts, class = cls), "/>"))
  }
  pts <- paste(c(paste(models_svg_num(x), models_svg_num(y - r)), paste(models_svg_num(x + r), models_svg_num(y)),
                 paste(models_svg_num(x), models_svg_num(y + r)), paste(models_svg_num(x - r), models_svg_num(y))), collapse = " ")
  paste0("<polygon", models_svg_attr(points = pts, class = cls), "/>")
}

# The key: one marker and its condition's name, spread along the top of the plot.
models_svg_key <- function(conditions, g) {
  step <- (g$width - g$left - g$right) / max(1, length(conditions))
  paste(vapply(seq_along(conditions), function(i) {
    x <- g$left + (i - 1) * step
    y <- g$top / 2
    paste0(models_svg_marker(x, y, conditions[i], g), models_svg_text(x + g$point_r + g$gap, y + g$point_r, conditions[i], `text-anchor` = "start"))
  }, character(1)), collapse = "")
}

# The wrapper: role, title, description and the ids that join them. The title and the description are made by the caller from the data.
models_svg_wrap <- function(name, title, desc, body, g) {
  id <- function(part) paste0(MODELS_SVG_ID_PREFIX, name, "-", part)
  paste0("<svg", models_svg_attr(role = "img", viewBox = paste(0, 0, g$width, g$height), width = g$width, height = g$height,
                                 `aria-labelledby` = paste(id("title"), id("desc"))), ">",
         "<title id=\"", id("title"), "\">", gl_h(title), "</title><desc id=\"", id("desc"), "\">", gl_h(desc), "</desc>", body, "</svg>")
}

# An empty set is drawn as a frame that says so, never as an empty frame that looks like a result.
models_svg_nothing <- function(name, title, g) {
  models_svg_wrap(name, title, paste("There is no hit window to draw:", title),
                  models_svg_text(g$width / 2, g$height / 2, "No hit in the table to draw.", `text-anchor` = "middle"), g)
}

# The axes: a bottom line with ticks and their text, a left line (with ticks when `yticks` is given), and the two titles.
models_svg_axes <- function(xticks, yticks, xlab, ylab, px, py, g) {
  y0 <- g$height - g$bottom
  x0 <- g$left
  out <- c(models_svg_line(x0, y0, g$width - g$right, y0, class = "l-muted axis"), models_svg_line(x0, g$top, x0, y0, class = "l-muted axis"))
  for (i in seq_along(xticks$at)) {
    x <- px(xticks$at[i])
    out <- c(out, models_svg_line(x, y0, x, y0 + g$tick_len, class = "l-muted axis"),
             models_svg_text(x, y0 + g$tick_len + g$gap * 2, xticks$text[i], `text-anchor` = "middle", class = "s-label tick"))
  }
  if (!is.null(yticks)) {
    for (i in seq_along(yticks$at)) {
      y <- py(yticks$at[i])
      out <- c(out, models_svg_line(x0 - g$tick_len, y, x0, y, class = "l-muted axis"),
               models_svg_text(x0 - g$tick_len - g$gap, y + g$point_r, yticks$text[i], `text-anchor` = "end", class = "s-label tick"))
    }
  }
  out <- c(out, models_svg_text((x0 + g$width - g$right) / 2, g$height - g$gap, xlab, `text-anchor` = "middle"),
           models_svg_text(g$gap * 2, (g$top + y0) / 2, ylab, `text-anchor` = "middle", transform = paste0("rotate(-90 ", models_svg_num(g$gap * 2), " ", models_svg_num((g$top + y0) / 2), ")")))
  paste(out, collapse = "")
}

# Plot 1: V of the best matched object against the limit of its own window, one marker per hit window, with the line V = V_lim.
# `hits`: columns condition, best_vmag, best_v_lim. Both axes cover the same range, taken from the data.
models_svg_counted <- function(hits, g, name, title, desc) {
  if (nrow(hits) == 0L) {
    return(models_svg_nothing(name, title, g))
  }
  ticks <- models_svg_ticks(c(hits$best_vmag, hits$best_v_lim), g$ticks)
  lo <- min(ticks$at)
  hi <- max(ticks$at)
  px <- function(v) g$left + (v - lo) / (hi - lo) * (g$width - g$left - g$right)
  py <- function(v) g$top + (hi - v) / (hi - lo) * (g$height - g$top - g$bottom)
  conds <- intersect(names(g$condition_class), unique(hits$condition))
  dots <- vapply(seq_len(nrow(hits)), function(i) models_svg_marker(px(hits$best_v_lim[i]), py(hits$best_vmag[i]), hits$condition[i], g), character(1))
  body <- paste0(models_svg_axes(ticks, ticks, "Brightness limit of the window, V_lim (magnitude)", "V of the matched object (magnitude)", px, py, g),
                 models_svg_line(px(lo), py(lo), px(hi), py(hi), class = "l-muted", `stroke-dasharray` = g$tick_len),
                 paste(dots, collapse = ""), models_svg_key(conds, g))
  models_svg_wrap(name, title, desc, body, g)
}

# Plot 2: the room of each hit, V_lim minus V, sorted (a Cleveland dot plot), with a vertical line at `ref` (the value of v_minus_t).
# `hits`: columns condition, best_vmag, best_v_lim.
models_svg_room <- function(hits, ref, ref_label, g, name, title, desc) {
  if (nrow(hits) == 0L) {
    return(models_svg_nothing(name, title, g))
  }
  room <- hits$best_v_lim - hits$best_vmag
  o <- order(room, hits$condition)
  room <- room[o]
  cond <- hits$condition[o]
  ticks <- models_svg_ticks(c(room, ref), g$ticks)
  lo <- min(ticks$at)
  hi <- max(ticks$at)
  px <- function(v) g$left + (v - lo) / (hi - lo) * (g$width - g$left - g$right)
  n <- length(room)
  py <- function(i) g$top + (i - 1) / max(1, n - 1) * (g$height - g$top - g$bottom)
  rows <- vapply(seq_len(n), function(i) {
    paste0(models_svg_line(px(lo), py(i), px(room[i]), py(i), class = "l-muted", `stroke-dasharray` = g$tick_len), models_svg_marker(px(room[i]), py(i), cond[i], g))
  }, character(1))
  body <- paste0(models_svg_axes(ticks, NULL, "Room: V_lim minus V of the matched object (magnitude)", "Hit windows, the least room first", px, NULL, g),
                 models_svg_line(px(ref), g$top, px(ref), g$height - g$bottom, class = "l-secondary", `stroke-dasharray` = g$tick_len),
                 models_svg_text(px(ref) + g$gap, g$top + g$point_r, ref_label, `text-anchor` = "start"),
                 paste(rows, collapse = ""), models_svg_key(intersect(names(g$condition_class), unique(cond)), g))
  models_svg_wrap(name, title, desc, body, g)
}

# Problems of one SVG (empty = fine): a role, a title and a description joined by aria-labelledby, ids with the page's prefix, no colour
# but the dashboard's own, and only classes the dashboard's stylesheet defines (`cfg$plot$classes`).
models_svg_problems <- function(svg, cfg) {
  p <- character()
  add <- function(...) p <<- c(p, paste0(...))
  if (!grepl("^<svg ", svg)) add("the text is not an <svg> element")
  if (!grepl("role=\"img\"", svg)) add("no role=\"img\"")
  if (!grepl("<title id=\"[^\"]+\">[^<]+</title>", svg)) add("no <title> with an id and a text")
  if (!grepl("<desc id=\"[^\"]+\">[^<]+</desc>", svg)) add("no <desc> with an id and a text")
  lab <- regmatches(svg, regexec("aria-labelledby=\"([^\"]+)\"", svg))[[1L]]
  ids <- sub("^.id=\"(.*)\"$", "\\1", regmatches(svg, gregexpr("[ <]id=\"[^\"]+\"", svg))[[1L]])
  if (length(lab) != 2L || !all(strsplit(lab[2L], " ")[[1L]] %in% ids)) add("aria-labelledby does not name the title and the desc")
  if (length(ids) > 0L && !all(startsWith(ids, MODELS_SVG_ID_PREFIX))) add("an id without the prefix ", MODELS_SVG_ID_PREFIX)
  if (grepl("#[0-9A-Fa-f]{3,8}\\b|\\brgba?\\(|\\bhsla?\\(", svg)) add("a literal colour (hex, rgb or hsl)")
  attrs <- regmatches(svg, gregexpr("\\b(fill|stroke|color|stop-color)=\"[^\"]*\"", svg))[[1L]]
  value <- sub("^[a-z-]+=\"(.*)\"$", "\\1", attrs)
  bad <- value[!(value %in% c("none", "currentColor") | startsWith(value, "var(--"))]
  if (length(bad) > 0L) add("a colour that is not a dashboard token: ", paste(unique(bad), collapse = ", "))
  if (grepl("style=\"[^\"]*(color|fill|stroke)", svg)) add("a colour set in a style attribute")
  cls <- unique(unlist(strsplit(sub("^class=\"", "", unlist(regmatches(svg, gregexpr("class=\"[^\"]+", svg)))), " ")))
  unknown <- setdiff(cls, cfg$plot$classes)
  if (length(unknown) > 0L) add("class ", paste(unknown, collapse = ", "), " is not a class of the dashboard stylesheet")
  p
}

# ---- the generic builders of the second slice (plans/0046-models-search-prep-slice.md) -------------------------------------------------
# Two plots drawn from committed tables, in the same inline SVG as the first slice's, with the same wrapper, ticks and classes: a line and points
# plot against a numeric setting with the configured value marked, and a count plot. `g` is the geometry (CONFIG_MODELS$plot with the model's
# plot_extra). Every range comes from the data; a mark outside the data widens the axis.

# An empty plot says so.
models_svg_empty <- function(name, title, g) {
  models_svg_wrap(name, title, paste("There is nothing to draw:", title), models_svg_text(g$width / 2, g$height / 2, "There is nothing to draw.", `text-anchor` = "middle"), g)
}

# `panels`: a list of list(ylab, x, series = list(<label> = y values)), stacked from the top, with the same x axis. `mark`: the configured value of x,
# drawn as a dashed line through every panel with `mark_label` (NULL: no mark, for a plot with no configured x). Each series has a colour class, a shape and a line.
models_svg_line_plot <- function(panels, mark, mark_label, xlab, g, name, title, desc) {
  if (length(panels) == 0L) {
    return(models_svg_empty(name, title, g))
  }
  labels <- unique(unlist(lapply(panels, function(p) names(p$series))))
  g2 <- g
  g2$condition_class <- stats::setNames(g$series_class[seq_along(labels)], labels)
  g2$condition_shape <- stats::setNames(g$series_shape[seq_along(labels)], labels)
  xt <- models_svg_ticks(c(unlist(lapply(panels, function(p) p$x)), mark), g$ticks)
  xlo <- min(xt$at)
  xhi <- max(xt$at)
  px <- function(v) g$left + (v - xlo) / (xhi - xlo) * (g$width - g$left - g$right)
  n <- length(panels)
  gap <- g$gap * 2
  area <- g$height - g$top - g$bottom - gap * (n - 1)
  h <- area / n
  out <- character()
  for (k in seq_len(n)) {
    p <- panels[[k]]
    top <- g$top + (k - 1) * (h + gap)
    yt <- models_svg_ticks(c(0, unlist(p$series)), g$ticks)
    ylo <- min(yt$at)
    yhi <- max(yt$at)
    py <- function(v) top + (yhi - v) / (yhi - ylo) * h
    out <- c(out, models_svg_line(g$left, top + h, g$width - g$right, top + h, class = "l-muted axis"), models_svg_line(g$left, top, g$left, top + h, class = "l-muted axis"))
    for (i in seq_along(yt$at)) {
      out <- c(out, models_svg_line(g$left - g$tick_len, py(yt$at[i]), g$left, py(yt$at[i]), class = "l-muted axis"),
               models_svg_text(g$left - g$tick_len - g$gap, py(yt$at[i]) + g$point_r, yt$text[i], `text-anchor` = "end", class = "s-label tick"))
    }
    out <- c(out, models_svg_text(g$gap * 2, top + h / 2, p$ylab, `text-anchor` = "middle",
                                  transform = paste0("rotate(-90 ", models_svg_num(g$gap * 2), " ", models_svg_num(top + h / 2), ")")))
    for (s in names(p$series)) {
      cls <- sub("^s-", "l-", g2$condition_class[[s]])
      pts <- paste(paste(models_svg_num(px(p$x)), models_svg_num(py(p$series[[s]]))), collapse = " ")
      out <- c(out, paste0("<polyline", models_svg_attr(points = pts, class = cls, fill = "none"), "/>"),
               vapply(seq_along(p$x), function(i) models_svg_marker(px(p$x[i]), py(p$series[[s]][i]), s, g2), character(1)))
    }
  }
  y0 <- g$height - g$bottom
  for (i in seq_along(xt$at)) {
    out <- c(out, models_svg_line(px(xt$at[i]), y0, px(xt$at[i]), y0 + g$tick_len, class = "l-muted axis"),
             models_svg_text(px(xt$at[i]), y0 + g$tick_len + g$gap * 2, xt$text[i], `text-anchor` = "middle", class = "s-label tick"))
  }
  out <- c(out, models_svg_text((g$left + g$width - g$right) / 2, g$height - g$gap, xlab, `text-anchor` = "middle"))
  if (!is.null(mark)) {
    out <- c(out, models_svg_line(px(mark), g$top, px(mark), y0, class = "l-secondary", `stroke-dasharray` = g$tick_len),
             models_svg_text(px(mark) + g$gap, g$top + g$point_r, mark_label, `text-anchor` = "start"))
  }
  out <- c(out, models_svg_key(labels, g2))
  models_svg_wrap(name, title, desc, paste(out, collapse = ""), g)
}

# A dot plot of counts on a logarithmic axis: one row per class, the first at the top, a dot at its count and the count written beside it. The
# dashed line is drawn between row `mark_after` and the next, labelled `mark_label`; an NA position is not drawn, and the plot says it was not determined.
models_svg_count_plot <- function(labels, counts, mark_after, mark_label, xlab, g, name, title, desc) {
  if (length(labels) == 0L) {
    return(models_svg_empty(name, title, g))
  }
  g2 <- g
  g2$condition_class <- c(dot = g$series_class[1L])
  g2$condition_shape <- c(dot = "circle")
  pos <- counts[counts > 0]
  lo <- if (length(pos) == 0L) 0 else floor(log(min(pos), base = g$log_base))
  hi <- if (length(pos) == 0L) 1 else ceiling(log(max(pos), base = g$log_base))
  if (hi <= lo) hi <- lo + 1
  px <- function(v) g$left + ((if (v > 0) log(v, base = g$log_base) else lo) - lo) / (hi - lo) * (g$width - g$left - g$right)
  n <- length(labels)
  py <- function(i) g$top + (i - 1) / max(1, n - 1) * (g$height - g$top - g$bottom)
  y0 <- g$height - g$bottom
  out <- c(models_svg_line(g$left, y0, g$width - g$right, y0, class = "l-muted axis"), models_svg_line(g$left, g$top, g$left, y0, class = "l-muted axis"))
  for (k in lo:hi) {
    x <- px(g$log_base^k)
    out <- c(out, models_svg_line(x, y0, x, y0 + g$tick_len, class = "l-muted axis"),
             models_svg_text(x, y0 + g$tick_len + g$gap * 2, formatC(g$log_base^k, format = "f", digits = 0L, big.mark = ","), `text-anchor` = "middle", class = "s-label tick"))
  }
  for (i in seq_len(n)) {
    out <- c(out, models_svg_line(g$left, py(i), px(counts[i]), py(i), class = "l-muted", `stroke-dasharray` = g$tick_len), models_svg_marker(px(counts[i]), py(i), "dot", g2),
             models_svg_text(g$left - g$tick_len - g$gap, py(i) + g$point_r, labels[i], `text-anchor` = "end", class = "s-label tick"),
             models_svg_text(px(counts[i]) + g$point_r + g$gap, py(i) + g$point_r, faq_fmt(counts[i]), `text-anchor` = "start"))
  }
  out <- c(out, models_svg_text((g$left + g$width - g$right) / 2, g$height - g$gap, xlab, `text-anchor` = "middle"))
  if (is.na(mark_after) || mark_after < 1L || mark_after >= n) {
    out <- c(out, models_svg_text(g$width - g$right, g$top / 2, "The place of the configured limit is not determined.", `text-anchor` = "end"))
  } else {
    y <- (py(mark_after) + py(mark_after + 1L)) / 2
    out <- c(out, models_svg_line(g$left, y, g$width - g$right, y, class = "l-secondary", `stroke-dasharray` = g$tick_len),
             models_svg_text(g$width - g$right, y - g$gap, mark_label, `text-anchor` = "end"))
  }
  models_svg_wrap(name, title, desc, paste(out, collapse = ""), g)
}
