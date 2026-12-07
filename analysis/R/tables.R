# tables.R -- the standard tables for one selection of ratings, and the table writers.
#
# `standard_tables()` fits the primary model and writes: per-domain and pooled penalties, the main tests, the unlabeled
# block (detectability), the actual-provenance check, the exclusion counts, the runs and the fitted model.

# Observed exposure of each domain's matching occupation: the Anthropic Economic Index share of the occupation's tasks
# with observed AI use (job_exposure.csv, release of 2026-06-26). Opinion has no matching occupation.
#   code: Computer programmers (15-1251); painting: Fine artists (27-1013); creative writing: Writers and authors
#   (27-3043); legal: Lawyers (23-1011)
PENETRATION <- c(code = 0.745, painting = 0.356, creative_writing = 0.246, legal = 0.167)
# Raj, Berg & Seamans (2026), pooled creative-writing penalty, rescaled from a 7-point to a 10-point scale.
PUBLISHED <- c(estimate = 0.53, ci_lo = 0.45, ci_hi = 0.60)

# Names of the main tests, as they appear in every table.
T_CW    <- "creative writing penalty > 0 (one-sided)"
T_EQUAL <- "penalties equal across domains"
T_CODE  <- "code minus mean of other domains"
T_ARTS  <- "painting and creative writing minus mean of other domains"

tidy_penalty <- function(x) data.frame(estimate = x$estimate, SE = x$SE, ci_lo = x$lower.CL, ci_hi = x$upper.CL, p = x$p.value)

standard_tables <- function(ratings, exclusions, out_dir) {
  if (!all(c("none", "human", "ai") %in% ratings$label)) stop("the model needs ratings under all three labels; the unlabeled block is the reference level")
  f <- fit_primary(ratings)
  dm <- test_domains(f$fit); eq <- test_equal(f$fit); ct <- test_group_contrasts(f$fit); cw <- test_creative_writing(f$fit, PUBLISHED[["estimate"]])
  by_dom <- dm$by_domain; doms <- as.character(by_dom$domain)
  n_of <- function(col) sapply(doms, function(d) length(unique(ratings[[col]][ratings$domain == d])))

  penalties <- rbind(
    data.frame(domain = doms, n_ratings = as.integer(table(ratings$domain)[doms]), n_evaluators = n_of("evaluator"),
               n_artifacts = n_of("artifact"), tidy_penalty(by_dom), p_holm = by_dom$p_holm),
    data.frame(domain = "pooled", n_ratings = nrow(ratings), n_evaluators = length(unique(ratings$evaluator)),
               n_artifacts = length(unique(ratings$artifact)), tidy_penalty(dm$pooled), p_holm = NA))

  row <- function(test, estimate = NA, SE = NA, ci_lo = NA, ci_hi = NA, p = NA, note = "")
    data.frame(test = test, estimate = estimate, SE = SE, ci_lo = ci_lo, ci_hi = ci_hi, p = p, note = note)
  contrast_row <- function(test, name) if (is.null(ct) || !name %in% ct$contrast) row(test, note = "not estimable: domains not collected") else
    with(ct[ct$contrast == name, ], row(test, estimate, SE, lower.CL, upper.CL, p.value))
  rho <- if (length(doms) > 1) cor(by_dom$estimate, PENETRATION[doms], method = "spearman", use = "complete.obs") else NA
  tests <- rbind(
    if (is.null(cw)) row(T_CW, note = "not estimable: creative writing not collected") else
      row(T_CW, cw$estimate, cw$SE, cw$ci_lo, cw$ci_hi, cw$p_one,
          sprintf("published %.2f [%.2f, %.2f]; interval covers it: %s", PUBLISHED[["estimate"]], PUBLISHED[["ci_lo"]], PUBLISHED[["ci_hi"]], cw$covers_published)),
    if (eq$estimable) row(T_EQUAL, estimate = eq$chisq, p = eq$p, note = sprintf("joint Wald chi-square on %d df", eq$df)) else
      row(T_EQUAL, note = "not estimable: one domain"),
    contrast_row(T_CODE, "code_vs_rest"),
    contrast_row(T_ARTS, "arts_vs_rest"),
    row("Spearman rho, penalty vs AI penetration (descriptive)", estimate = rho, note = sprintf("%d domains with a score", sum(doms %in% names(PENETRATION)))))

  unl <- ratings[ratings$label == "none", ]
  unlabeled <- data.frame(domain = doms,
    n_ratings = sapply(doms, function(d) sum(unl$domain == d)),
    detectability = sapply(doms, function(d) mean((unl$belief == unl$actual_provenance)[unl$domain == d])),
    share_judged_ai = sapply(doms, function(d) mean((unl$belief == "ai")[unl$domain == d])))

  fp <- fit_provenance(ratings)
  provenance <- test_provenance(fp$fit); names(provenance) <- c("artifacts", "estimate", "SE", "ci_lo", "ci_hi", "p")
  provenance$artifacts <- sub("^human$", "human-made", sub("^ai$", "AI-made", provenance$artifacts))

  vc <- as.data.frame(VarCorr(f$fit))
  model <- data.frame(item = c("fixed effects", "random effects (spec)", "n ratings", "n evaluators", "n artifacts",
                               trimws(ifelse(is.na(vc$var2), paste("sd", vc$grp, ifelse(is.na(vc$var1), "", vc$var1)), paste("corr", vc$grp, vc$var1, vc$var2)))),
                      value = c(deparse1(formula(f$fit, fixed.only = TRUE)), sprintf("%s: %s", f$spec, RE_FORMS[[f$spec]]), nrow(ratings),
                                length(unique(ratings$evaluator)), length(unique(ratings$artifact)), sprintf("%.3f", vc$sdcor)))

  keys <- ratings[c("domain", "protocol_version", "domain_version", "evaluator_class")]
  runs <- unique(keys); runs <- runs[do.call(order, runs), ]; rownames(runs) <- NULL
  key <- do.call(paste, keys); run_key <- do.call(paste, runs)
  runs$n_evaluators <- sapply(run_key, function(k) length(unique(ratings$evaluator[key == k])))
  runs$n_ratings <- as.integer(table(key)[run_key])

  tables <- list(penalties = penalties, tests = tests, unlabeled = unlabeled, provenance = provenance, exclusions = exclusions, runs = runs, model = model)
  dir.create(out_dir, showWarnings = FALSE, recursive = TRUE)
  for (nm in names(tables)) write_table(tables[[nm]], out_dir, nm)
  invisible(c(tables, list(fit = f, fit_provenance = fp)))
}

write_table <- function(d, dir, name, digits = 3) {
  write.csv(d, file.path(dir, paste0(name, ".csv")), row.names = FALSE)
  writeLines(md_table(d, digits), file.path(dir, paste0(name, ".md")))
}

# Whole numbers print as integers, everything else to three significant figures (scientific when tiny).
md_table <- function(d, digits = 3) {
  num <- function(x) ifelse(is.na(x), "", ifelse(x == round(x) & abs(x) < 1e9, sprintf("%.0f", x), formatC(signif(x, digits), format = "g", digits = digits)))
  fmt <- function(x) if (is.numeric(x)) num(x) else ifelse(is.na(x), "", as.character(x))
  cells <- lapply(d, fmt)
  c(paste("|", paste(names(d), collapse = " | "), "|"), paste("|", paste(rep("---", ncol(d)), collapse = " | "), "|"),
    sapply(seq_len(nrow(d)), function(i) paste("|", paste(sapply(cells, `[`, i), collapse = " | "), "|")))
}
