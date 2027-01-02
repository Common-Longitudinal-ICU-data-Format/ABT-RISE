# Coordinating center: the figures of the pooled results, in the style that JAMA asks for.
#
# The style in short:
#   - one sans-serif font, Arial or the nearest installed one; 8 point text and 10 point axis titles at the final size
#   - a figure is made at its final width, 3.5, 5 or 7 inches, and is never scaled afterwards
#   - open axes (left and bottom only), ticks outward, no gridlines, white background
#   - colours that colour-blind readers can tell apart (Okabe-Ito), and marks that also read in grey
#   - a ratio on a log axis with a solid line at 1; a share on an axis from 0 to 100
#   - any legend outside the data, without a frame
#   - no title inside the figure: JAMA puts the title in the legend below the figure
#   - a vector PDF for the journal and a PNG copy to look at
# The devices are chosen by trying them (choose_devices()): a computer without the Cairo devices draws its PDF
# with pdf() in Helvetica, which has the widths of Arial.
#
# The caller attaches ggplot2 and patchwork. combine_sites.R and manuscript.R of this folder call these functions,
# and tests/test_coordinating.R and tests/test_manuscript.R draw each figure once from made-up numbers.

# ---- the style ------------------------------------------------------------------------------

FIGURE_WIDTHS <- c(3.5, 5, 7)     # inches: one column, one and a half, two columns
FIGURE_MAX_HEIGHT <- 9            # inches
TEXT_SIZE <- 8                    # points; the smallest text in a figure
AXIS_TITLE_SIZE <- 10             # points

# Blue, vermilion, bluish green, orange, reddish purple, sky blue. Black is for reference lines.
OKABE_ITO <- c("#0072B2", "#D55E00", "#009E73", "#E69F00", "#CC79A7", "#56B4E9")

# The font that is asked for: Arial, or the first installed font with the same widths.
# Without the package systemfonts it is the default sans-serif of the device.
installed_font <- function() {
  if (!requireNamespace("systemfonts", quietly = TRUE)) return("sans")
  installed <- unique(systemfonts::system_fonts()$family)
  wanted <- c("Arial", "Helvetica", "Liberation Sans", "DejaVu Sans")
  found <- wanted[wanted %in% installed]
  if (length(found)) found[1] else "sans"
}

# The devices that can write a figure, in the order in which they are tried.
#   PDF  cairo_pdf embeds the font that was asked for; pdf() has its own fonts, so it draws in Helvetica
#   PNG  the Cairo type of png(), then the type that this system uses by default
PDF_DEVICES <- list(
  "cairo_pdf" = function(path, width, height) grDevices::cairo_pdf(path, width = width, height = height),
  "pdf with Helvetica" = function(path, width, height) grDevices::pdf(path, width = width, height = height, family = "Helvetica"))
PNG_DEVICES <- list(
  "png, type cairo" = function(path, width, height) grDevices::png(path, width = width, height = height, units = "in", res = 600, bg = "white", type = "cairo"),
  "png" = function(path, width, height) grDevices::png(path, width = width, height = height, units = "in", res = 600, bg = "white"))

# Opens a device and says whether one was opened. R may say that it has the Cairo devices when their module
# cannot be loaded: the call then gives a warning and opens nothing.
opens <- function(open, path, width, height) {
  before <- grDevices::dev.cur()
  tryCatch(suppressWarnings(open(path, width, height)), error = function(e) NULL)
  !identical(grDevices::dev.cur(), before)
}

# Does this device write a file with text in this font? It is tried on a small drawing in a temporary file.
device_writes <- function(open, family, extension) {
  path <- tempfile(fileext = extension)
  if (!opens(open, path, 2, 2)) return(FALSE)
  drawn <- tryCatch({ grid::grid.text("Abc", gp = grid::gpar(fontfamily = family, fontsize = 8)); TRUE }, error = function(e) FALSE)
  grDevices::dev.off()
  drawn && file.exists(path) && file.size(path) > 0
}

# The name of the first device of a list that writes a file. `family` is one font for all devices, or one for
# each device by its name.
working_device <- function(devices, family, extension) {
  for (name in names(devices)) {
    font <- if (length(family) > 1) family[[name]] else family
    if (device_writes(devices[[name]], font, extension)) return(name)
  }
  stop("No device of this computer can write a ", extension, " figure")
}

# Chooses the font and the two devices of the figures by trying them. `skip` names devices that are not tried.
# cairo_pdf is tried with the font that was asked for, and pdf() with Helvetica, the font it has.
choose_devices <- function(skip = character(0)) {
  font <- installed_font()
  pdf <- working_device(PDF_DEVICES[setdiff(names(PDF_DEVICES), skip)], c("cairo_pdf" = font, "pdf with Helvetica" = "Helvetica"), ".pdf")
  if (pdf != "cairo_pdf") font <- "Helvetica"
  png <- working_device(PNG_DEVICES[setdiff(names(PNG_DEVICES), skip)], font, ".png")
  list(font = font, pdf = pdf, png = png)
}

# The devices in use. They are chosen once, at the first figure.
FIGURE_STATE <- new.env()
use_devices <- function(devices) FIGURE_STATE$devices <- devices
figure_devices <- function() {
  if (is.null(FIGURE_STATE$devices)) use_devices(choose_devices())
  FIGURE_STATE$devices
}

# The font of the figures.
figure_font <- function() figure_devices()$font

# ggplot2 draws a line of linewidth 1 about 2.13 points wide. This gives the linewidth for a width in points.
line_width <- function(points) points / 2.13

# The size of text in a geom, for a size in points.
text_size <- function(points = TEXT_SIZE) points / ggplot2::.pt

# The theme of every figure.
theme_jama <- function(family = figure_font()) {
  black_line <- element_line(colour = "black", linewidth = line_width(0.75))
  theme_classic(base_size = TEXT_SIZE, base_family = family) +
    theme(text = element_text(colour = "black"),
          axis.title = element_text(size = AXIS_TITLE_SIZE),
          axis.text = element_text(size = TEXT_SIZE, colour = "black"),
          axis.line = black_line,
          axis.ticks = black_line,
          axis.ticks.length = unit(3, "pt"),
          panel.grid = element_blank(),
          panel.border = element_blank(),
          panel.background = element_blank(),
          legend.position = "bottom",
          legend.title = element_blank(),
          legend.text = element_text(size = TEXT_SIZE),
          legend.background = element_blank(),
          legend.key = element_blank(),
          strip.background = element_blank(),
          strip.text = element_text(size = TEXT_SIZE, face = "bold", hjust = 0),
          plot.title = element_blank(),
          plot.subtitle = element_blank(),
          plot.tag = element_text(size = 12, face = "bold"),
          plot.background = element_rect(fill = "white", colour = NA),
          plot.margin = margin(4, 6, 4, 4, "pt"))
}

# A figure as the drawing that grid puts on a device.
figure_drawing <- function(plot) if (inherits(plot, "patchwork")) patchwork::patchworkGrob(plot) else ggplotGrob(plot)

# Draws on one device and closes it. Stops when no file came out: a figure is never taken as made without its file.
draw_on <- function(open, path, width, height, drawing) {
  if (!opens(open, path, width, height)) stop("The figure could not be opened: ", path)
  written <- tryCatch({ grid::grid.draw(drawing()); TRUE }, error = function(e) conditionMessage(e))
  grDevices::dev.off()
  if (!isTRUE(written)) stop("The figure could not be drawn: ", path, " (", written, ")")
  if (!file.exists(path) || file.size(path) == 0) stop("The figure was not written: ", path)
}

# Writes a figure as <file>.pdf (vector, fonts embedded) and <file>.png (600 dpi), at its final size.
# `file` has no extension. The figure is built once, on the first device, and drawn on both. Gives the two paths back.
save_figure <- function(plot, file, width = 7, height = 4) {
  force(plot)                            # build it before a device is open: the sizes of its text depend on the device
  if (!width %in% FIGURE_WIDTHS) stop("A figure is 3.5, 5 or 7 inches wide, not ", width)
  if (height > FIGURE_MAX_HEIGHT) stop("A figure is at most ", FIGURE_MAX_HEIGHT, " inches high, not ", round(height, 1))
  devices <- figure_devices()
  paths <- paste0(file, c(".pdf", ".png"))
  built <- NULL
  drawing <- function() {
    if (is.null(built)) built <<- figure_drawing(plot)
    built
  }
  draw_on(PDF_DEVICES[[devices$pdf]], paths[1], width, height, drawing)
  draw_on(PNG_DEVICES[[devices$png]], paths[2], width, height, drawing)
  paths
}

# ---- the axis of a ratio --------------------------------------------------------------------

# How far the axis reaches on each side of 1, and its breaks. The axis is symmetric on the log scale.
RATIO_AXES <- list(
  list(reach = 1.25, breaks = c(0.8, 1, 1.25)),
  list(reach = 1.5,  breaks = c(0.67, 1, 1.5)),
  list(reach = 2,    breaks = c(0.5, 1, 2)),
  list(reach = 4,    breaks = c(0.25, 0.5, 1, 2, 4)),
  list(reach = 8,    breaks = c(0.125, 0.25, 0.5, 1, 2, 4, 8)),
  list(reach = 16,   breaks = c(0.0625, 0.25, 1, 4, 16)),
  list(reach = 64,   breaks = c(1 / 64, 0.0625, 0.25, 1, 4, 16, 64)))

# How many times a ratio is away from 1, in either direction.
fold <- function(ratio) exp(abs(log(ratio)))

# The axis for a set of ratios.
#   must   the ratios that the axis holds when it can: every estimate, and the limits of the pooled estimate
#   would  the limits of the other intervals. They widen the axis up to 4 times away from 1 and no further:
#          a very wide interval of one site is cut at the end of the axis, with an arrow, so that the other
#          rows stay readable
ratio_axis <- function(must, would) {
  furthest <- function(ratios) suppressWarnings(max(c(1, fold(ratios[is.finite(ratios) & ratios > 0])), na.rm = TRUE))
  needed <- max(furthest(must), min(furthest(would), 4))
  reaches <- vapply(RATIO_AXES, function(axis) axis$reach, numeric(1))
  chosen <- RATIO_AXES[[min(which(reaches >= needed), length(RATIO_AXES))]]
  list(limits = c(1 / chosen$reach, chosen$reach), breaks = chosen$breaks)
}

# A break of the axis as text: 0.25, 1, 16, and 0.0625 for 1/16.
break_text <- function(breaks) vapply(breaks, function(b) format(signif(b, 3), drop0trailing = TRUE, scientific = FALSE), "")

# A ratio as text: two decimals below 10, one below 100, none above.
ratio_text <- function(ratio) {
  text <- rep("", length(ratio))
  known <- !is.na(ratio)
  digits <- ifelse(ratio[known] >= 100, 0, ifelse(ratio[known] >= 10, 1, 2))
  text[known] <- mapply(function(value, d) formatC(value, format = "f", digits = d), ratio[known], digits)
  text[text %in% "0.00"] <- "<0.01"                      # a ratio is never 0
  text
}

# ---- the forest plot ------------------------------------------------------------------------

# The name of an interval at a level: "95% CI". Every label of a figure takes it from here.
interval_name <- function(level = 0.95) paste0(100 * level, "% CI")

# The heading of the column of estimates in a forest plot.
forest_header <- function(level = 0.95) paste0("Estimate (", interval_name(level), ")")

# The height of a forest plot with this many rows, in inches.
forest_height <- function(n_rows) min(FIGURE_MAX_HEIGHT, 0.25 * (n_rows + 1) + 0.7)

# The text at the right of each row: "estimate (low-high)", the interval alone for a prediction interval,
# and "Not estimated" for a row without an estimate.
forest_text <- function(rows) {
  interval <- paste0(ratio_text(rows$conf.low), "-", ratio_text(rows$conf.high))
  text <- paste0(ratio_text(rows$estimate), " (", interval, ")")
  text[rows$kind == "prediction"] <- interval[rows$kind == "prediction"]
  text[is.na(rows$estimate) & rows$kind != "prediction"] <- "Not estimated"
  text[rows$kind == "heading"] <- ""
  text
}

# The labels at the left. Rows under a heading are indented.
forest_labels <- function(rows, label_title, family) {
  indent <- if (any(rows$kind == "heading")) ifelse(rows$kind == "heading", 0, 0.04) else 0
  bold <- rows$kind %in% c("heading", "pooled")
  ggplot(rows, aes(y = y)) +
    geom_text(aes(x = indent, label = label), hjust = 0, size = text_size(), family = family,
              fontface = ifelse(bold, "bold", "plain")) +
    annotate("text", x = 0, y = nrow(rows) + 1, label = label_title, hjust = 0, size = text_size(), family = family,
             fontface = "bold") +
    scale_x_continuous(limits = c(0, 1), expand = c(0, 0)) +
    scale_y_continuous(limits = c(0.5, nrow(rows) + 1.5), expand = c(0, 0)) +
    theme_void()
}

# The estimates at the right, as text, and the weights when asked for.
forest_numbers <- function(rows, show_weights, family, level = 0.95) {
  weights <- ifelse(is.na(rows$weight), "", formatC(rows$weight, format = "f", digits = 1))
  plot <- ggplot(rows, aes(y = y)) +
    geom_text(aes(x = 0, label = text), hjust = 0, size = text_size(), family = family) +
    annotate("text", x = 0, y = nrow(rows) + 1, label = forest_header(level), hjust = 0, size = text_size(),
             family = family, fontface = "bold") +
    scale_x_continuous(limits = c(0, 1), expand = c(0, 0)) +
    scale_y_continuous(limits = c(0.5, nrow(rows) + 1.5), expand = c(0, 0)) +
    theme_void()
  if (!show_weights) return(plot)
  plot +
    geom_text(aes(x = 1, label = weights), hjust = 1, size = text_size(), family = family) +
    annotate("text", x = 1, y = nrow(rows) + 1, label = "Weight, %", hjust = 1, size = text_size(), family = family,
             fontface = "bold")
}

# The four corners of the diamond of a pooled estimate: it spans the confidence interval.
diamond <- function(row, limits) {
  inside <- function(x) pmin(pmax(x, limits[1]), limits[2])
  data.frame(x = inside(c(row$conf.low, row$estimate, row$conf.high, row$estimate)), y = row$y + c(0, 0.3, 0, -0.3))
}

# The marks in the middle: a square with its interval for each estimate, a diamond for the pooled estimate,
# and a line for the prediction interval. A filled square is a pooled estimate or a site in the pool; an open
# square is a single site's estimate or a site outside the pool. An interval that leaves the axis ends in an arrow.
forest_marks <- function(rows, axis, x_title, family) {
  low <- axis$limits[1]
  high <- axis$limits[2]
  lines <- rows[rows$kind %in% c("estimate", "single", "prediction") & !is.na(rows$conf.low) & !is.na(rows$conf.high), ]
  lines$cut <- paste0(ifelse(lines$conf.low < low, "low", ""), ifelse(lines$conf.high > high, "high", ""))
  lines$from <- pmax(lines$conf.low, low)
  lines$to <- pmin(lines$conf.high, high)
  squares <- rows[rows$kind %in% c("estimate", "single") & !is.na(rows$estimate) & rows$estimate >= low & rows$estimate <= high, ]
  largest <- suppressWarnings(max(squares$weight, na.rm = TRUE))
  squares$size <- if (is.finite(largest)) 1.4 + 2.2 * sqrt(ifelse(is.na(squares$weight), 0.25 * largest, squares$weight) / largest) else rep(2.2, nrow(squares))
  diamonds <- bind_rows(lapply(which(rows$kind == "pooled" & !is.na(rows$estimate)), function(i) cbind(diamond(rows[i, ], axis$limits), row = i)))

  interval <- function(which_cut, ends) {
    part <- lines[lines$cut == which_cut, ]
    if (!nrow(part)) return(NULL)
    head <- if (is.null(ends)) NULL else grid::arrow(length = unit(3, "pt"), ends = ends)
    geom_segment(data = part, aes(x = from, xend = to, y = y, yend = y), linewidth = line_width(0.5), arrow = head)
  }
  plot <- ggplot() +
    annotate("segment", x = 1, xend = 1, y = 0.5, yend = nrow(rows) + 0.5, linewidth = line_width(0.5), colour = "black") +
    interval("", NULL) + interval("low", "first") + interval("high", "last") + interval("lowhigh", "both") +
    geom_point(data = squares, aes(x = estimate, y = y, size = size, shape = kind), colour = "black") +
    scale_shape_manual(values = c(estimate = 15, single = 0), guide = "none") +
    scale_size_identity() +
    scale_x_log10(limits = axis$limits, breaks = axis$breaks, labels = break_text(axis$breaks), expand = c(0, 0)) +
    scale_y_continuous(limits = c(0.5, nrow(rows) + 1.5), expand = c(0, 0)) +
    labs(x = x_title, y = NULL) +
    theme_jama(family) +
    theme(axis.line.y = element_blank(), axis.ticks.y = element_blank(), axis.text.y = element_blank(),
          plot.margin = margin(4, 8, 4, 8, "pt"))
  if (nrow(diamonds)) plot <- plot + geom_polygon(data = diamonds, aes(x = x, y = y, group = row), fill = "black")
  plot
}

# A forest plot of ratios. One row of `rows` is one line of the figure, from top to bottom:
#   label      the text at the left
#   kind       "heading" (bold text only), "estimate" (filled square), "single" (open square),
#              "pooled" (diamond) or "prediction" (the prediction interval, a line)
#   estimate, conf.low, conf.high   the ratio and its limits. NA gives "Not estimated"
#   weight     optional, in percent: the squares are sized by it, and it is printed with show_weights
# The axis is a log axis with a solid line at 1. The estimate and its interval are printed at the right, under
# a heading that names the level of the interval.
forest_plot <- function(rows, x_title, label_title = "", show_weights = FALSE, width = 7, family = figure_font(), level = 0.95) {
  if (!"weight" %in% names(rows)) rows$weight <- NA_real_
  rows$y <- rev(seq_len(nrow(rows)))
  rows$text <- forest_text(rows)
  is_pooled <- rows$kind == "pooled"
  axis <- ratio_axis(must = c(rows$estimate, rows$conf.low[is_pooled], rows$conf.high[is_pooled]),
                     would = c(rows$conf.low, rows$conf.high))
  label_width <- min(max(0.9, 0.062 * max(nchar(c(rows$label, label_title))) + 0.15), 0.4 * width)
  numbers_width <- if (show_weights) 1.95 else 1.3
  widths <- c(label_width, width - label_width - numbers_width - 0.1, numbers_width)
  wrap_plots(forest_labels(rows, label_title, family), forest_marks(rows, axis, x_title, family),
             forest_numbers(rows, show_weights, family, level), widths = widths)
}

# The rows of the forest plot of one association: one row per site, then the pooled row.
#   by_site  the rows of one model and term from pool_ratios()$by_site
#   pooled   the row of that model and term from pool_ratios()$pooled
# A site in the pool has a filled square. A site with an estimate that is left out has an open square.
# One site alone has no pooled row.
site_forest_rows <- function(by_site, pooled) {
  by_site <- by_site[order(by_site$site), ]
  rows <- data.frame(label = by_site$site, kind = ifelse(by_site$used, "estimate", "single"), estimate = by_site$estimate,
                     conf.low = by_site$conf.low, conf.high = by_site$conf.high, weight = by_site$weight, stringsAsFactors = FALSE)
  if (!isTRUE(pooled$pooled)) return(rows)
  summary <- data.frame(label = "Pooled, random effects", kind = "pooled", estimate = pooled$estimate,
                        conf.low = pooled$conf.low, conf.high = pooled$conf.high, weight = 100, stringsAsFactors = FALSE)
  if (is.na(pooled$pi.low)) return(rbind(rows, summary))
  prediction <- data.frame(label = "Prediction interval", kind = "prediction", estimate = NA_real_, conf.low = pooled$pi.low,
                           conf.high = pooled$pi.high, weight = NA_real_, stringsAsFactors = FALSE)
  rbind(rows, summary, prediction)
}

# The forest plot of one outcome association: the sites and the pooled estimate.
site_forest <- function(by_site, pooled, x_title, show_weights = FALSE, width = 7, level = 0.95) {
  forest_plot(site_forest_rows(by_site, pooled), x_title, label_title = "Site", show_weights = show_weights, width = width, level = level)
}

# The definitions in their order: Main, then S1 to S14 by number.
definition_order <- function(definition) {
  number <- suppressWarnings(as.numeric(sub("^S([0-9]+).*$", "\\1", definition)))
  order(ifelse(definition == "Main", 0, number), definition)
}

# What each definition of the trials changes, in the words of a figure (docs/outcomes.md has the full rules).
DEFINITION_LABELS <- c(
  Main                 = "Main definition",
  S1_modified_SAT      = "S1: sedatives off, opioids not considered",
  S2_5min_SBT          = "S2: SBT of 5 minutes",
  S3_dex_off_SAT       = "S3: dexmedetomidine must stop",
  S4_30min_SBT         = "S4: SBT of 30 minutes",
  S5_5h_eligible       = "S5: 5 eligible hours",
  S6_sedative_only_SAT = "S6: S1 on days with a sedative",
  S7_missing_ok_SBT    = "S7: settings not charted pass",
  S8_or_extubated_SAT  = "S8: extubation after the stop counts",
  S9_paralytic_24h     = "S9: paralytic off after 24 hours",
  S10_trial_peep5_SBT  = "S10: trial at PEEP of 5 or less",
  S11_night_peep5_SBT  = "S11: night at PEEP of 5 or less",
  S12_hours_added_up   = "S12: eligible hours added up",
  S13_carry_6h         = "S13: doses carried for 6 hours",
  S14_nee_01_SBT       = "S14: vasopressor limit of 0.1")

# The label of a definition in a figure. A name without a label is shown as it is, without its underscores.
definition_label <- function(definition) {
  label <- unname(DEFINITION_LABELS[definition])
  ifelse(is.na(label), gsub("_", " ", definition), label)
}

# The rows of the forest plot of all definitions of the trials for one outcome: a heading for each trial,
# then Main and S1 to S14. `pooled` holds the rows of one outcome from the pooled table of the definitions.
# A pooled estimate has a filled square. The estimate of one site alone has an open square.
definition_forest_rows <- function(pooled) {
  one_trial <- function(trial) {
    part <- pooled[pooled$trial == trial, ]
    part <- part[definition_order(part$definition), ]
    heading <- data.frame(label = trial, kind = "heading", estimate = NA_real_, conf.low = NA_real_, conf.high = NA_real_,
                          stringsAsFactors = FALSE)
    rows <- data.frame(label = definition_label(part$definition), kind = ifelse(part$pooled, "estimate", "single"),
                       estimate = part$estimate, conf.low = part$conf.low, conf.high = part$conf.high, stringsAsFactors = FALSE)
    rbind(heading, rows)
  }
  bind_rows(lapply(sort(unique(pooled$trial)), one_trial))
}

# The forest plot of all definitions of the trials for one outcome.
definition_forest <- function(pooled, x_title, width = 7, level = 0.95) {
  forest_plot(definition_forest_rows(pooled), x_title, label_title = "Definition", width = width, level = level)
}

# ---- factors of delivery --------------------------------------------------------------------

# The covariates of Analysis 6, in the order of the figure: the name of the term, its label, and the step for which the
# odds ratio is shown. The value of the day before is used for all from SOFA on.
DELIVERY_FACTORS <- data.frame(
  term  = c("age", "sexMale", "CCI", "SOFA_prior", "FiO2_prior", "PEEP_prior", "sedation_prior", "NEE_prior"),
  label = c("Age, per 10 y", "Male sex", "Charlson index, per point", "SOFA score, per point", "FiO2, per 0.1", "PEEP, per cm H2O", "Sedative, opioid, or paralytic", "Vasopressor"),
  step  = c(10, 1, 1, 1, 0.1, 1, 1, 1), stringsAsFactors = FALSE)

# The rows of the forest plot of the factors: a heading for each trial, then the factors. An odds ratio for one unit
# becomes that for a step: its power.
factor_forest_rows <- function(pooled) {
  one_trial <- function(trial) {
    part <- pooled[pooled$trial == trial, ]
    part <- part[match(DELIVERY_FACTORS$term, part$term), ]
    for (column in c("estimate", "conf.low", "conf.high")) part[[column]] <- part[[column]]^DELIVERY_FACTORS$step
    rbind(data.frame(label = trial, kind = "heading", estimate = NA_real_, conf.low = NA_real_, conf.high = NA_real_, stringsAsFactors = FALSE),
          data.frame(label = DELIVERY_FACTORS$label, kind = ifelse(part$pooled %in% TRUE, "estimate", "single"), part[c("estimate", "conf.low", "conf.high")]))
  }
  bind_rows(lapply(sort(unique(pooled$trial)), one_trial))
}

# The forest plot of the factors of delivery.
factor_forest <- function(pooled, x_title, width = 7, level = 0.95) {
  forest_plot(factor_forest_rows(pooled), x_title, label_title = "Factor", width = width, level = level)
}

# ---- delivery by hospital -------------------------------------------------------------------

# Breaks at whole numbers for the rank of the hospitals.
rank_breaks <- function(limits) {
  breaks <- unique(round(pretty(c(1, limits[2]))))
  breaks[breaks >= 1 & breaks <= limits[2]]
}

# Delivery of the trials in each hospital: the share of eligible days with a trial.
#   hospitals  one row per hospital and trial: trial, share, conf.low, conf.high, in percent (pool_delivery()$hospitals)
#   pooled     one row per trial: trial, share_pooled, conf.low, conf.high, in percent (pool_delivery()$pooled)
# One panel for each trial. A dot with its interval for each hospital, ordered from the lowest share to the
# highest. The solid line is the pooled share and the dashed lines are its 95% CI. The hospitals are numbered
# by their rank, not named.
delivery_plot <- function(hospitals, pooled, family = figure_font(), y_title = "Eligible days with a trial, %", n_rows = 1) {
  hospitals <- hospitals %>%
    group_by(trial) %>%
    mutate(rank = rank(share, ties.method = "first")) %>%
    ungroup()
  pooled_ci <- filter(pooled, !is.na(conf.low), !is.na(conf.high))
  hospital_ci <- filter(hospitals, !is.na(conf.low), !is.na(conf.high))
  ggplot(hospitals, aes(x = rank, y = share)) +
    geom_hline(data = pooled, aes(yintercept = share_pooled), linewidth = line_width(0.75), colour = "black") +
    geom_hline(data = pooled_ci, aes(yintercept = conf.low), linewidth = line_width(0.5), colour = "black", linetype = "dashed") +
    geom_hline(data = pooled_ci, aes(yintercept = conf.high), linewidth = line_width(0.5), colour = "black", linetype = "dashed") +
    geom_linerange(data = hospital_ci, aes(ymin = conf.low, ymax = conf.high), linewidth = line_width(0.5), colour = OKABE_ITO[1]) +
    geom_point(size = 1.2, colour = OKABE_ITO[1]) +
    facet_wrap(~ trial, nrow = n_rows, scales = "free_x", axes = "all", axis.labels = "margins") +
    scale_x_continuous(breaks = rank_breaks, expand = expansion(add = 0.6)) +
    scale_y_continuous(breaks = seq(0, 100, 25), expand = c(0, 0)) +
    coord_cartesian(ylim = c(0, 100), clip = "off") +
    labs(x = "Hospital, rank by share", y = y_title) +
    theme_jama(family) +
    theme(panel.spacing = unit(14, "pt"))
}

# ---- the flow diagram -----------------------------------------------------------------------

FLOW_LINE <- TEXT_SIZE * 1.2 / 72     # the height of a line of text, in inches
FLOW_PADDING <- 0.06                  # between the text and the edge of its box
FLOW_GAP <- 0.16                      # between two boxes
FLOW_COLUMNS <- list(main = c(0, 3.3), side = c(3.7, 7), left = c(0, 3.3), right = c(3.7, 7))     # where a box starts and ends

# Breaks the lines of a box so that they fit in it. A line that goes on is indented further than it began.
wrap_box <- function(text, characters = 52) {
  one_line <- function(line) {
    start <- nchar(line) - nchar(trimws(line, "left"))
    strwrap(line, width = characters, indent = start, exdent = start + 2)
  }
  paste(unlist(lapply(strsplit(text, "\n")[[1]], one_line)), collapse = "\n")
}

# The place of each box, in inches from the top left corner of the figure.
#   boxes  place ("main", "side", "left" or "right") and text, from top to bottom. "right" stands beside "left"
flow_layout <- function(boxes) {
  boxes$text <- vapply(boxes$text, wrap_box, "", USE.NAMES = FALSE)
  boxes$height <- (lengths(strsplit(boxes$text, "\n")) * FLOW_LINE) + 2 * FLOW_PADDING
  beside <- boxes$place == "right"
  boxes$height[boxes$place %in% c("left", "right")] <- max(boxes$height[boxes$place %in% c("left", "right")], 0)
  step <- ifelse(beside, 0, boxes$height + FLOW_GAP)
  boxes$top <- cumsum(step) - step
  boxes$top[beside] <- boxes$top[which(beside) - 1]
  boxes$bottom <- boxes$top + boxes$height
  boxes$from <- vapply(boxes$place, function(place) FLOW_COLUMNS[[place]][1], numeric(1))
  boxes$to <- vapply(boxes$place, function(place) FLOW_COLUMNS[[place]][2], numeric(1))
  boxes
}

# The flow diagram of the cohort: who stays in the left column, who left and why at the right, and the two trials at
# the end. Gives the plot and its height in inches. The figure is 7 inches wide.
flow_figure <- function(boxes, family = figure_font()) {
  boxes <- flow_layout(boxes)
  main <- boxes[boxes$place == "main", ]
  side <- boxes[boxes$place == "side", ]
  ends <- boxes[boxes$place %in% c("left", "right"), ]
  middle <- mean(FLOW_COLUMNS$main)
  last <- main[nrow(main), ]
  branch <- last$bottom + FLOW_GAP / 2
  arrows <- rbind(
    data.frame(x = middle, xend = middle, y = head(main$bottom, -1), yend = main$top[-1]),                                            # down the left column
    data.frame(x = rep(middle, nrow(side)), xend = side$from, y = (side$top + side$bottom) / 2, yend = (side$top + side$bottom) / 2), # to those who left
    data.frame(x = (ends$from + ends$to) / 2, xend = (ends$from + ends$to) / 2, y = rep(branch, nrow(ends)), yend = ends$top))        # to the two trials
  lines <- data.frame(x = c(middle, middle), xend = c(middle, mean(FLOW_COLUMNS$right)), y = c(last$bottom, branch), yend = c(branch, branch))
  if (!nrow(ends)) lines <- lines[0, ]
  height <- max(boxes$bottom) + 0.1
  plot <- ggplot() +
    geom_segment(data = lines, aes(x = x, xend = xend, y = y, yend = yend), linewidth = line_width(0.75)) +
    geom_segment(data = arrows, aes(x = x, xend = xend, y = y, yend = yend), linewidth = line_width(0.75),
                 arrow = grid::arrow(length = unit(4, "pt"), type = "closed")) +
    geom_rect(data = boxes, aes(xmin = from, xmax = to, ymin = top, ymax = bottom), fill = "white", colour = "black", linewidth = line_width(0.75)) +
    geom_text(data = boxes, aes(x = from + FLOW_PADDING, y = (top + bottom) / 2, label = text), hjust = 0, vjust = 0.5, size = text_size(), lineheight = 1,
              family = family) +
    scale_x_continuous(limits = c(0, 7), expand = expansion(add = 0.05)) +
    scale_y_reverse(limits = c(height - 0.05, -0.05), expand = c(0, 0)) +
    theme_void()
  list(plot = plot, height = height)
}
