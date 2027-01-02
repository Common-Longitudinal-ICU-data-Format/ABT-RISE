# Coordinating center: the Results section of the paper, filled from the pooled results.
#
# The sentences are those of the first draft of the paper. They state numbers only: what the numbers mean belongs in the
# Discussion. Each number has the text and the censoring of the tables (paper_tables.R), so the two cannot differ.
# manuscript.R writes the paragraphs to results_text.docx. They are a start for the authors, not the final text.

# "0.56 (0.42-0.75)" in a sentence is "0.56 (95% CI, 0.42-0.75)", with what follows the interval after it. Without an interval it is "0.56".
in_sentence <- function(cell, unit = "", after = "") {
  cell <- without_marks(cell)
  ifelse(cell == NOT_ESTIMATED, "not estimated", ifelse(cell == NOT_REPORTED, "not reported", ifelse(grepl("(", cell, fixed = TRUE),
         sub("^(\\S+) \\((.*)\\)$", paste0("\\1", unit, " (95% CI, \\2", after, ")"), cell), paste0(cell, unit))))
}

p_in_sentence <- function(p) {
  text <- p_text(p)
  ifelse(startsWith(text, "<") | startsWith(text, ">"), paste("P", sub("^([<>])", "\\1 ", text)), paste("P =", text))
}

# "a", "a and b", "a, b, and c"
listed <- function(items) {
  if (length(items) < 3) return(paste(items, collapse = " and "))
  paste0(paste(head(items, -1), collapse = ", "), ", and ", tail(items, 1))
}

population_text <- function(flow, table1, delivery) {
  n <- function(diagram, step, line) count_text(flow_number(flow, diagram, step, line))
  age <- number_cell(table1[table1$variable == "Age" & table1$group == "Overall", ], "median")
  sex <- table1[table1$variable == "Sex" & table1$group == "Overall", ]
  female <- sub(")", "%)", level_cells(sex, sex)[sex$level == "Female"], fixed = TRUE)
  eligible <- function(group) count_text(table1$n_group[table1$variable == "Age" & table1$group == group])
  paste0("The study included ", n("vent_days", "vent_days", "hospitalizations"), " hospitalizations of ", n("vent_days", "vent_days", "patients"), " patients with ",
         n("vent_days", "vent_days", "days"), " ventilator days at ", max(delivery$n_hospitals), " hospitals of ", max(table1$n_sites), " sites. ",
         "Of these days, ", n("sat_days", "eligible", "days"), " were SAT eligible and ", n("sbt_days", "eligible", "days"), " were SBT eligible (Figure 1). ",
         "On ventilator days 1 to 28, ", eligible("SAT-Eligible"), " hospitalizations had an SAT-eligible day and ", eligible("SBT-Eligible"), " an SBT-eligible day. ",
         "The median age was ", sub("(", "(IQR, ", age, fixed = TRUE), " years, and the patient was female in ", female, " hospitalizations (Table 1).")
}

# What the signature found on eligible days, and how far the hospitals differ.
delivery_text <- function(delivery) {
  of_trial <- function(trial) {
    row <- delivery[delivery$trial == trial & delivery$definition == "Main", ]
    instead <- censor_of(row$events, row$total)
    days <- paste(count_text(row$total), "eligible days")
    if (instead != "") return(paste0("The signature found an ", trial, " on ", instead, " of ", days, "."))
    average <- in_sentence(share_cell(row$share_pooled, row$conf.low, row$conf.high), "%")
    range <- if (is.na(row$hospital_min)) "" else paste0("; it was ", decimals(row$hospital_min, 1), "% at the lowest and ", decimals(row$hospital_max, 1), "% at the highest hospital")
    paste0("The signature found an ", trial, " on ", count_text(row$events), " of ", days, " (", percent_text(100 * row$events / row$total, row$total), "%). ",
           if (is_summed(row$method)) "Over all days" else "At a hospital with an average effect", ", delivery was ", average, range, ".")
  }
  sub("^The", "On ventilator days 1 to 28, the", with_source(vapply(intersect(c("SAT", "SBT"), delivery$trial), of_trial, ""), "Figure 2 and eTable 8"))
}

# The agreement of the signature with the flowsheet.
agreement_text <- function(agreement, measures, years) {
  of_trial <- function(trial) {
    get <- function(metric) agreement_row(agreement, trial, metric)
    days <- days_of(agreement, trial)
    if (is.null(days) && without_days(agreement, trial) == NOT_ESTIMATED) return(paste0("The agreement for the ", trial, " could not be estimated, because each hospital had a cell of 1 to 10 days."))
    if (is.null(days)) return(paste0("No hospital charted the ", trial, " in the flowsheet."))
    hide <- counts_hidden(agreement, years, trial)
    share <- function(metric) in_sentence(agreement_cell(get(metric), hidden = hide, days = days), "%")
    measure <- function(name, unit = "") in_sentence(measure_cell(measures, trial, name), unit)
    used <- years[years$trial == trial, ]
    if (hide) {
      parts <- c("positive percent agreement of the signature" = share("Positive percent agreement"),
                 "negative percent agreement" = share("Negative percent agreement"),
                 "positive predictive value" = share("Positive predictive value"))
      shown <- parts[parts != "not reported"]
      summary_line <- if (length(shown)) paste0("The ", listed(paste(names(shown), "was", shown)), "; other summed-day measures were not reported to protect counts of 1 to 10 days.")
        else "Summed-day agreement measures were not reported to protect counts of 1 to 10 days."
      return(paste0("The ", trial, " was charted in the flowsheet at ", used$n_hospitals_used, " of ", used$n_hospitals, " hospitals (", used$n_years_used, " of ", used$n_years, " hospital-years). ", summary_line))
    }
    paste0("The ", trial, " was charted in the flowsheet at ", used$n_hospitals_used, " of ", used$n_hospitals, " hospitals (", used$n_years_used, " of ", used$n_years, " hospital-years and ", count_text(sum(days)), " eligible days). ",
           "The signature found an ", trial, " on ", measure("Days with a trial, signature", "%"), " of these days, and the flowsheet on ", measure("Days with a trial, flowsheet", "%"), ". ",
           "The positive percent agreement of the signature was ", share("Positive percent agreement"), ", the negative percent agreement ", share("Negative percent agreement"),
           ", the positive predictive value ", share("Positive predictive value"), ", the F1 score ", measure("F1 score"), ", and Cohen \u03ba ", measure("Kappa"), ".")
  }
  with_source(vapply(c("SAT", "SBT"), of_trial, ""), "Table 2")
}

# One sentence for each outcome of a role, with the SAT and the SBT.
outcomes_text <- function(models, role) {
  rows <- models[models$role == role, ]
  ratio <- function(model, trial) {
    row <- rows[rows$model == model & substr(rows$term, 1, 3) == trial, ]
    cell <- in_sentence(ratio_cell(row$estimate, row$conf.low, row$conf.high), after = paste0("; ", p_in_sentence(row$p.value), if (!row$pooled) "; 1 site"))
    paste0(cell, " for the ", trial)
  }
  one <- function(model) {
    name <- outcome_label(model)
    name <- ifelse(startsWith(name, "ICU"), name, paste0(tolower(substr(name, 1, 1)), substring(name, 2)))
    paste0("For ", name, ", the ", tolower(rows$measure[rows$model == model][1]), " was ", listed(vapply(c("SAT", "SBT"), function(trial) ratio(model, trial), "")), ".")
  }
  with_source(vapply(unique(rows$model), one, ""), "Table 3")
}

# A paragraph of sentences. The last one names the table that holds the numbers.
with_source <- function(sentences, source) sub("[.]$", paste0(" (", source, ")."), paste(sentences, collapse = " "))

# The paragraphs, named with their headings.
results_text <- function(flow, table1, delivery, agreement, measures, years, models) c(
  "Study Population" = population_text(flow, table1, delivery),
  "Delivery of the Trials" = delivery_text(delivery),
  "Agreement With the Flowsheet" = agreement_text(agreement, measures, years),
  "Primary Outcomes" = outcomes_text(models, "primary"),
  "Secondary Outcomes" = outcomes_text(models, "secondary"))
