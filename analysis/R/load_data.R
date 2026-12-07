# load_data.R -- from the survey's per-session files to the analysis table.
#
# Each domain's data is a folder of per-session files, `session_<id>_<start>.csv`, `labeled_<id>_<start>.csv` and
# `unlabeled_<id>_<start>.csv` (data/README.md). `read_export()` stacks them, searching subfolders too.
# `assemble_ratings()` applies the session exclusions and returns the one-row-per-rating table the model in model.R
# takes, together with the exclusion counts.

ID_COLS <- c("session_id", "study_id", "artifact_id", "start_time")   # never numbers, whatever they look like
REQUIRED <- list(
  sessions  = c("domain", "session_id", "start_time", "protocol_version", "domain_version", "evaluator_class", "wave", "withdrawn",
                "attention_passed", "n_labeled", "n_unlabeled", "labeled_artifacts_per_session", "unlabeled_per_session", "min_time_spent", "median_time_spent"),
  labeled   = c("domain", "session_id", "start_time", "artifact_id", "actual_author", "stated_author", "survey_pos", "rating"),
  unlabeled = c("domain", "session_id", "start_time", "artifact_id", "actual_author", "predicted_author", "survey_pos", "rating"))

read_export <- function(dirs) {
  stack <- function(prefix, key = prefix) {
    files <- list.files(dirs, sprintf("^%s_.*\\.csv$", prefix), full.names = TRUE, recursive = TRUE)
    if (length(files) == 0) stop("no ", prefix, "_*.csv files under ", paste(dirs, collapse = ", "))
    # files can differ in columns (a screened-out session has no demographics); missing ones are filled with NA
    parts <- lapply(files, read.csv, colClasses = "character")
    cols <- unique(unlist(lapply(parts, names)))
    d <- do.call(rbind, lapply(parts, function(p) { p[setdiff(cols, names(p))] <- NA_character_; p[cols] }))
    for (col in names(d)) {
      x <- sub("^'", "", d[[col]])   # the survey prefixes cells starting with = + - @ so spreadsheets do not evaluate them
      seen <- x[!is.na(x) & x != ""]   # a column filled in above, or empty on a path, is NA there
      d[[col]] <- if (col %in% ID_COLS) x else if (length(seen) && all(seen %in% c("true", "false"))) as.logical(x) else type.convert(x, as.is = TRUE)
    }
    missing <- setdiff(REQUIRED[[key]], names(d))
    if (length(missing)) stop(prefix, " files lack columns: ", paste(missing, collapse = ", "))
    d
  }
  ex <- list(sessions = stack("session", "sessions"), labeled = stack("labeled"), unlabeled = stack("unlabeled"))
  validate_export(ex)
  ex
}

# Anything the survey could not have written stops the run for inspection rather than entering the model.
validate_export <- function(ex) {
  bad <- function(cond, what) if (any(cond, na.rm = TRUE) || anyNA(cond)) stop(sum(cond | is.na(cond)), " rows with ", what, "; inspect the export")
  for (nm in c("labeled", "unlabeled")) {
    d <- ex[[nm]]
    bad(!(d$rating %in% 1:10), paste(nm, "rating outside 1..10"))
    bad(!(d$actual_author %in% c("human", "ai")), paste(nm, "actual_author not human/ai"))
    bad(!(d$survey_pos == round(d$survey_pos) & d$survey_pos >= 1), paste(nm, "survey_pos not a positive integer"))
    bad(!grepl("^[A-Za-z0-9_-]{1,128}$", d$session_id), paste(nm, "malformed session_id"))
  }
  bad(!(ex$labeled$stated_author %in% c("human", "ai")), "stated_author not human/ai")
  bad(!(ex$unlabeled$predicted_author %in% c("human", "ai")), "predicted_author not human/ai")
  bad(!is.logical(ex$sessions$withdrawn) | !is.logical(ex$sessions$attention_passed), "non-boolean withdrawn/attention_passed")
  bad(is.na(ex$sessions$withdrawn) | is.na(ex$sessions$attention_passed), "missing withdrawn/attention_passed")
  orphans <- setdiff(c(file_set(ex$labeled), file_set(ex$unlabeled)), file_set(ex$sessions))
  if (length(orphans)) warning(length(orphans), " response file set(s) with no session file are ignored: ", paste(head(orphans, 5), collapse = "; "))
  invisible(TRUE)
}

file_set <- function(d) paste(d$session_id, d$start_time)

# Exclusions, applied to whole sessions in this order, each session counted once under the first that applies:
#   screened_out failed the expertise screen of an expert domain (`prescreen_passed` false in any file set of the
#                session id): a session file with no ratings, since the survey ends there. A reload that passes on a
#                second answer is excluded too; a session file without the column (a domain with no screen) passes
#   withdrawn    the debrief withdrawal box was ticked in any file set of the session id. First, so a withdrawal
#                is never hidden behind another reason
#   duplicate    any later file set for a session id that already has one (a reload-and-redo), complete or not.
#                The earliest set by `start_time` is the one that counts; a redo is a second exposure to the same
#                artifacts and is never used, even when the first set's upload was incomplete
#   incomplete   a file set without both response files, or with fewer rows than the session row says it has
#   attention    any attention check failed
#   timing       median time per artifact below `min_median_ms`, or any single rating below `min_rating_ms`
#                (timing_floors.R); NULL means no timing exclusion
assemble_ratings <- function(ex, min_median_ms = NULL, min_rating_ms = NULL) {
  s <- ex$sessions; s <- s[order(s$start_time), ]
  n_lab <- table(file_set(ex$labeled)); n_unl <- table(file_set(ex$unlabeled))
  count <- function(tab, key) { n <- as.integer(tab[key]); n[is.na(n)] <- 0L; n }
  complete <- count(n_lab, file_set(s)) == s$n_labeled & count(n_unl, file_set(s)) == s$n_unlabeled &
              s$n_labeled == s$labeled_artifacts_per_session & s$n_unlabeled == s$unlabeled_per_session
  too_fast <- rep(FALSE, nrow(s))
  if (!is.null(min_median_ms)) too_fast <- too_fast | s$median_time_spent < min_median_ms
  if (!is.null(min_rating_ms)) too_fast <- too_fast | s$min_time_spent < min_rating_ms
  reason <- rep("kept", nrow(s))
  assign <- function(cond, label) reason[reason == "kept" & cond] <<- label
  assign(s$session_id %in% s$session_id[screened_out(s)], "screened_out")
  assign(s$session_id %in% s$session_id[s$withdrawn & reason == "kept"], "withdrawn")
  assign(duplicated(replace(s$session_id, reason != "kept", NA), incomparables = NA), "duplicate")   # s is in start_time order
  assign(!complete, "incomplete")
  assign(!s$attention_passed, "attention")
  assign(too_fast, "timing")
  kept <- s[reason == "kept", ]

  cols <- c("domain", "session_id", "artifact_id", "actual_author", "survey_pos", "rating", "evaluator_class", "wave", "protocol_version", "domain_version")
  lab <- ex$labeled[file_set(ex$labeled) %in% file_set(kept), ]
  unl <- ex$unlabeled[file_set(ex$unlabeled) %in% file_set(kept), ]
  ratings <- rbind(data.frame(lab[cols], label = lab$stated_author, belief = rep(NA_character_, nrow(lab))),
                   data.frame(unl[cols], label = rep("none", nrow(unl)), belief = unl$predicted_author))
  names(ratings)[match(c("session_id", "artifact_id", "actual_author", "survey_pos"), names(ratings))] <-
    c("evaluator", "artifact", "actual_provenance", "position")
  ratings$label <- factor(ratings$label, levels = c("none", "human", "ai"))
  ratings$domain <- factor(ratings$domain)
  ratings <- ratings[order(ratings$domain, ratings$evaluator, ratings$position), ]
  rownames(ratings) <- NULL

  exclusions <- data.frame(reason = EXCLUSION_ORDER, sessions = as.integer(table(factor(reason, levels = EXCLUSION_ORDER))))
  s$reason <- reason; s$complete <- complete
  list(ratings = ratings, sessions = kept, exclusions = exclusions, all_sessions = s)   # all_sessions: every file set, with its reason
}

EXCLUSION_ORDER <- c("screened_out", "withdrawn", "duplicate", "incomplete", "attention", "timing", "kept")

# TRUE for a session row that failed the expertise screen; FALSE when the column is absent or empty.
screened_out <- function(s) if (is.null(s$prescreen_passed)) rep(FALSE, nrow(s)) else !is.na(s$prescreen_passed) & !s$prescreen_passed
