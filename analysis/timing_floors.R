# timing_floors.R -- the two timing floors of each domain, from artifact lengths alone (no ratings, no timing data).
#
# A session is excluded under the floors when its median time over its five ratings is below the median floor, or any
# single rating took less than the absolute floor. Both come from a reading-speed rule on the artifacts' length:
#   median floor   = the median-length artifact read at the domain's slower speed (wpm_median)
#   absolute floor = the shortest artifact read at its faster speed (wpm_min)
# each rounded up to whole seconds. 300 and 400 words per minute are the top of the normal range for silent prose
# reading (Rayner et al. 2016). Opinion uses 400 and 500, because many of its arguments are short. What is counted:
#   creative writing  words of the poem
#   code              whitespace-separated tokens of the solution
#   legal             words of the answer (the question above it is the same for the human and the AI answer)
#   opinion           words of the argument (its title states the position and is shared by both arguments)
#   painting          words of the longer of the two labels (the image itself has no reading time)
#
# Usage: Rscript analysis/timing_floors.R      (writes results/tables/timing_floors.csv)
ROOT <- normalizePath(file.path(dirname(normalizePath(sub("--file=", "", grep("--file=", commandArgs(), value = TRUE)))), ".."))
source(file.path(ROOT, "analysis", "R", "tables.R"))   # write_table()
DATA <- file.path(ROOT, "data")
OUT <- file.path(ROOT, "results", "tables")

RULES <- list(
  creative_writing = list(file = "artifacts.csv", column = "words",          unit = "words",  wpm_median = 300, wpm_min = 400),
  code             = list(file = "artifacts.csv", column = "tokens",         unit = "tokens", wpm_median = 300, wpm_min = 400),
  legal            = list(file = "artifacts.csv", column = "answer_words",   unit = "words",  wpm_median = 300, wpm_min = 400),
  opinion          = list(file = "artifacts.csv", column = "argument_words", unit = "words",  wpm_median = 400, wpm_min = 500),
  painting         = list(file = "labels.csv",    column = "words",          unit = "label words", wpm_median = 300, wpm_min = 400))

floors <- do.call(rbind, lapply(names(RULES), function(d) {
  r <- RULES[[d]]
  x <- read.csv(file.path(DATA, d, r$file))[[r$column]]
  # painting: both floors come from the longer label
  med <- if (d == "painting") max(x) else median(x); short <- if (d == "painting") max(x) else min(x)
  data.frame(domain = d, length_measure = r$unit, n = length(x), median_length = med, shortest_length = short,
             per_minute_median = r$wpm_median, per_minute_shortest = r$wpm_min,
             min_median_ms = ceiling(med / r$wpm_median * 60) * 1000, min_rating_ms = ceiling(short / r$wpm_min * 60) * 1000)
}))
dir.create(OUT, showWarnings = FALSE, recursive = TRUE)
write_table(floors, OUT, "timing_floors")
print(floors, row.names = FALSE)
