# analysis.R -- the full analysis: every table under results/tables/, from the data in data/.
#
# Runs on two selections of the same sessions:
#   no_floors  every session that passes the exclusions other than timing (screen, withdrawal, duplicate, completeness,
#              attention); the primary selection
#   floors     the same, with the timing floors of timing_floors.R also applied
# and writes one folder of tables per selection, plus the tables that compare them. Sections:
#
#   1  random-effects structure: is the artifact penalty slope zero, and what does keeping it do
#   2  specification table: the penalties and the main tests under each alternative model
#        (intercepts only; rater slope; domain-specific residual variance; one fit per domain; labeled ratings only;
#         position as a factor; domain-specific drift; within-session differences with no model; ordinal)
#   3  finite-sample inference: Satterthwaite on the pooled fit, Kenward-Roger on the per-domain fits
#   4  timing: does the randomised label predict falling under a floor
#   5  artifact quality as a moderator
#   6  AI penetration: the four points, leave-one-domain-out, and the uncertainty in the ranks
#   7  inferential hierarchy: families and the multiplicity adjustment within each
#   8  further analyses: opinion by collection, opinion agreement, AI use, pairwise domain differences, label decomposition
#
# Usage: Rscript analysis/analysis.R      (about 15 minutes; run timing_floors.R first; build_report.py makes the page)
ROOT <- normalizePath(file.path(dirname(normalizePath(sub("--file=", "", grep("--file=", commandArgs(), value = TRUE)))), ".."))
for (f in c("model.R", "load_data.R", "tables.R")) source(file.path(ROOT, "analysis", "R", f))
suppressPackageStartupMessages({ library(glmmTMB); library(ordinal) })   # lmerTest and pbkrtest are used through emmeans
emm_options(lmerTest.limit = 1e5, pbkrtest.limit = 1e5)
set.seed(20261205)
OUT <- file.path(ROOT, "results", "tables")

DOMAINS <- c("creative_writing", "code", "painting", "legal", "opinion")
FLOORS <- read.csv(file.path(OUT, "timing_floors.csv"))   # timing_floors.R
floors <- function(d) unlist(FLOORS[FLOORS$domain == d, c("min_median_ms", "min_rating_ms")])
OPINION_SECOND <- "2026-09-28"   # opinion was collected twice: 26 September and 1 October 2026
TOOL_SCORE <- c("Rarely or never" = 1, "A few times a month" = 2, "A few times a week" = 3, "Most days" = 4, "Daily" = 5)
CODE_SCORE <- c("Never" = 1, "Rarely" = 2, "Sometimes" = 3, "Most times" = 4, "Always" = 5)
AGREE_SCORE <- c("Strongly disagree" = -2, "Disagree" = -1, "Neither agree nor disagree" = 0, "Agree" = 1, "Strongly agree" = 2)

# --- assemble ------------------------------------------------------------------------------------------------------------
exports <- setNames(lapply(DOMAINS, function(d) read_export(file.path(ROOT, "data", d, "responses"))), DOMAINS)
assemble <- function(with_floors) {
  parts <- lapply(names(exports), function(d) {
    ex <- exports[[d]]; fl <- floors(d)
    a <- if (with_floors) assemble_ratings(ex, fl[["min_median_ms"]], fl[["min_rating_ms"]]) else assemble_ratings(ex)
    r <- a$ratings; s <- a$sessions
    lab <- ex$labeled[file_set(ex$labeled) %in% file_set(s), ]; unl <- ex$unlabeled[file_set(ex$unlabeled) %in% file_set(s), ]
    lkey <- paste(lab$session_id, lab$artifact_id, lab$survey_pos); ukey <- paste(unl$session_id, unl$artifact_id, unl$survey_pos)
    rkey <- paste(r$evaluator, r$artifact, r$position); is_unl <- r$label == "none"
    r$time_ms <- ifelse(is_unl, unl$rating_time_spent[match(rkey, ukey)], lab$time_spent[match(rkey, lkey)])
    m <- match(r$evaluator, s$session_id)
    r$batch <- if (d == "opinion") ifelse(substr(s$start_time[m], 1, 10) < OPINION_SECOND, "first", "second") else NA_character_
    use <- if (d == "code") CODE_SCORE[s$demo_ai_coding_use] else if (d == "creative_writing") rep(NA_real_, nrow(s)) else TOOL_SCORE[s$demo_ai_tool_use]
    r$ai_use_score <- unname(use[m])
    r$agreement_score <- if (d == "opinion") unname(AGREE_SCORE[ifelse(is_unl, unl$demo_agreement[match(rkey, ukey)], lab$demo_agreement[match(rkey, lkey)])]) else NA_real_
    list(ratings = r, exclusions = cbind(domain = d, a$exclusions))
  })
  r <- do.call(rbind, lapply(parts, `[[`, "ratings")); r$domain <- factor(as.character(r$domain))
  list(ratings = prep(r), exclusions = do.call(rbind, lapply(parts, `[[`, "exclusions")))
}

# --- helpers -------------------------------------------------------------------------------------------------------------
quiet <- function(e) suppressMessages(suppressWarnings(e))
FIXED <- "rating ~ label * domain + drift_c"
RE <- c(RE_FORMS, list(artifact_and_evaluator_penalty_slopes = "(1 | artifact) + (0 + pen_c | artifact) + (1 | evaluator) + (0 + pen_c | evaluator)"))
lmm <- function(fixed, re, d) quiet(lmer(as.formula(paste(fixed, "+", re)), data = d, control = CTRL))
ci_names <- function(s) { names(s)[grepl("LCL$|lower", names(s))] <- "ci_lo"; names(s)[grepl("UCL$|upper", names(s))] <- "ci_hi"; s }   # emmeans' interval columns
sd_of <- function(f, grp, var1 = "(Intercept)") { v <- as.data.frame(VarCorr(f)); x <- v$sdcor[grepl(paste0("^", grp), v$grp) & is.na(v$var2) & (if (is.na(var1)) is.na(v$var1) else !is.na(v$var1) & v$var1 == var1)]; if (length(x)) x[1] else NA_real_ }

# The per-domain penalties of a fit (any class emmeans takes) and their covariance. `...` goes to emmeans (lmer.df, mode).
pen_grid <- function(fit, k = 3, ...) {   # k: label levels in the fit (3 with the unlabeled block, 2 on labeled ratings only)
  contrast(emmeans(fit, ~ label | domain, ...), method = list(penalty = if (k == 3) c(0, 1, -1) else c(1, -1)))
}
pen_vec <- function(fit, k = 3, ...) { g <- pen_grid(fit, k, ...); s <- as.data.frame(g); list(est = setNames(s$estimate, as.character(s$domain)), V = as.matrix(vcov(g))) }

# The main tests and the per-domain penalties from a vector of penalties and its covariance (Wald, z-based).
# Domain groups: code against the mean of the others; the arts (painting and creative writing) against the rest.
weights_for <- function(doms, members) ifelse(doms %in% members, 1 / sum(doms %in% members), -1 / sum(!doms %in% members))
wald <- function(pv, spec) {
  e <- pv$est; V <- pv$V; doms <- names(e); k <- length(e)
  lin <- function(name, w, one_sided = FALSE) { est <- sum(w * e); se <- sqrt(drop(t(w) %*% V %*% w)); z <- est / se
    data.frame(spec = spec, quantity = name, estimate = est, SE = se, ci_lo = est - qnorm(.975) * se, ci_hi = est + qnorm(.975) * se,
               statistic = z, df = NA_real_, p = if (one_sided) pnorm(z, lower.tail = FALSE) else 2 * pnorm(-abs(z))) }
  C <- cbind(1, -diag(k - 1)); d <- C %*% e; chi <- drop(t(d) %*% solve(C %*% V %*% t(C)) %*% d)
  rbind(do.call(rbind, lapply(doms, function(dm) lin(paste("penalty,", dm), as.numeric(doms == dm)))),
        lin("penalty, mean of domains", rep(1 / k, k)),
        lin(T_CW, as.numeric(doms == "creative_writing"), one_sided = TRUE),
        data.frame(spec = spec, quantity = T_EQUAL, estimate = NA, SE = NA, ci_lo = NA, ci_hi = NA, statistic = chi, df = k - 1, p = pchisq(chi, k - 1, lower.tail = FALSE)),
        lin(T_CODE, weights_for(doms, "code")),
        lin(T_ARTS, weights_for(doms, c("painting", "creative_writing"))))
}

run_selection <- function(sel) {
  out <- file.path(OUT, sel); dir.create(out, showWarnings = FALSE, recursive = TRUE)
  tab <- function(d, name) write_table(d, out, name)
  a <- assemble(sel == "floors"); r <- a$ratings; DOMS <- levels(r$domain)
  lab <- r[r$label != "none", ]; lab$label <- droplevels(lab$label)
  cat("\n==========", sel, ":", nrow(r), "ratings,", length(unique(r$evaluator)), "sessions\n")
  write.csv(r, file.path(out, "ratings.csv"), row.names = FALSE)

  # standard tables (tables.R): penalties, tests, unlabeled block, actual provenance, exclusions, fitted model
  reg <- standard_tables(r, a$exclusions, file.path(out, "standard"))
  primary <- reg$fit$fit; cat("primary fit:", reg$fit$spec, "\n")

  # --- 1. random-effects structure -------------------------------------------------------------------------------------------
  fits <- lapply(RE, function(re) lmm(FIXED, re, r))
  ladder <- do.call(rbind, lapply(names(fits), function(nm) { f <- fits[[nm]]
    data.frame(model = nm, random_effects = RE[[nm]], singular = isSingular(f, tol = 1e-4), convergence_messages = length(f@optinfo$conv$lme4$messages),
               accepted = fit_ok(f), reml_deviance = REMLcrit(f), sd_artifact_penalty_slope = sd_of(f, "artifact", "pen_c"), sd_evaluator_penalty_slope = sd_of(f, "evaluator", "pen_c"),
               sd_residual = sd_of(f, "Residual", NA), mean_penalty_SE = mean(sqrt(diag(pen_vec(f)$V)))) }))
  tab(ladder, "re_ladder")
  # Is the artifact penalty slope variance zero? REML likelihood ratio against intercepts only (same fixed effects), with the
  # 50:50 chi-square(0):chi-square(1) reference for a variance on its boundary, and a profile interval for the slope SD.
  # Pooled, and for each domain alone (no domain terms in the fixed part).
  slope_test <- function(d, scope) {
    pooled <- nlevels(d$domain) > 1
    fixed <- if (pooled) FIXED else "rating ~ label + drift_c"
    f0 <- lmm(fixed, RE$intercepts_only, d); f1 <- lmm(fixed, RE$artifact_penalty_slope, d)
    lrt <- max(0, REMLcrit(f0) - REMLcrit(f1))
    pci <- tryCatch(quiet(confint(f1, parm = "theta_", method = "profile", oldNames = FALSE)), error = function(e) NULL)
    row <- if (is.null(pci)) c(NA, NA) else pci[grep("pen_c", rownames(pci))[1], ]
    mean_se <- function(f) if (pooled) mean(sqrt(diag(pen_vec(f)$V))) else with_ci(contrast(emmeans(f, ~ label), method = CONTRASTS["penalty"]))$SE
    data.frame(scope = scope, sd_penalty_slope = sd_of(f1, "artifact", "pen_c"), profile_lo = row[[1]], profile_hi = row[[2]], lrt = lrt, p_boundary = 0.5 * pchisq(lrt, 1, lower.tail = FALSE),
               singular = isSingular(f1, tol = 1e-4), mean_SE_intercepts_only = mean_se(f0), mean_SE_with_slope = mean_se(f1))
  }
  one_dom <- function(d) { x <- r[r$domain == d, ]; x$domain <- droplevels(x$domain); x }
  slope_tests <- rbind(slope_test(r, "pooled (one slope SD for all domains)"),
                       do.call(rbind, lapply(DOMS, function(d) slope_test(one_dom(d), d))))
  tab(slope_tests, "artifact_slope")

  # --- 2. specification table ---------------------------------------------------------------------------------------------
  specs <- list()
  add <- function(name, pv) { specs[[name]] <<- wald(pv, name); cat("  spec done:", name, "\n") }
  add("primary: artifact penalty slope", pen_vec(fits$artifact_penalty_slope))
  add("intercepts only", pen_vec(fits$intercepts_only))
  add("artifact and evaluator penalty slopes", pen_vec(fits$artifact_and_evaluator_penalty_slopes))
  # residual variance by domain (glmmTMB, REML), same random effects as the primary fit
  fh <- quiet(glmmTMB(rating ~ label * domain + drift_c + (1 | artifact) + (0 + pen_c | artifact) + (1 | evaluator), dispformula = ~ domain, data = r, REML = TRUE))
  add("residual variance by domain", pen_vec(fh))
  sig <- tapply(predict(fh, type = "disp"), r$domain, mean)[DOMS]   # residual SD per domain (predict(type = "disp") is on the SD scale for a Gaussian fit; checked against sigma())
  f_hom <- quiet(glmmTMB(rating ~ label * domain + drift_c + (1 | artifact) + (0 + pen_c | artifact) + (1 | evaluator), data = r, REML = TRUE))
  tab(data.frame(domain = DOMS, residual_sd = as.numeric(sig), lrt_vs_common_variance = as.numeric(2 * (logLik(fh) - logLik(f_hom))), df = nlevels(r$domain) - 1,
                 p = pchisq(as.numeric(2 * (logLik(fh) - logLik(f_hom))), nlevels(r$domain) - 1, lower.tail = FALSE)), "residual_sd_by_domain")
  # one fit per domain: every variance component, the drift slope and the random-effects rung are the domain's own. Domains share
  # no rater and no artifact, so the fits are independent and the cross-domain tests take a diagonal covariance.
  strat <- lapply(DOMS, function(d) fit_primary(one_dom(d)))
  names(strat) <- DOMS
  sp <- lapply(strat, function(s) { p <- penalty_pooled(s$fit); p[p$contrast == "penalty", ] })
  add("one fit per domain", list(est = sapply(sp, `[[`, "estimate"), V = diag(sapply(sp, `[[`, "SE")^2)))
  tab(data.frame(domain = DOMS, spec = sapply(strat, `[[`, "spec"), estimate = sapply(sp, `[[`, "estimate"), SE = sapply(sp, `[[`, "SE"), ci_lo = sapply(sp, `[[`, "lower.CL"), ci_hi = sapply(sp, `[[`, "upper.CL"),
                 sd_evaluator = sapply(strat, function(s) sd_of(s$fit, "evaluator")), sd_artifact = sapply(strat, function(s) sd_of(s$fit, "artifact")),
                 sd_artifact_penalty_slope = sapply(strat, function(s) sd_of(s$fit, "artifact", "pen_c")), sd_residual = sapply(strat, function(s) sd_of(s$fit, "Residual", NA)),
                 drift_per_position = sapply(strat, function(s) fixef(s$fit)[["drift_c"]])), "per_domain_fits")
  # the four randomised ratings only: the unlabeled rating (always last) no longer informs the variances or the drift slope
  add("labeled ratings only", pen_vec(lmm(FIXED, RE$artifact_penalty_slope, lab), k = 2))
  lab$position_f <- factor(lab$position)
  add("labeled only, position as a factor by domain", pen_vec(lmm("rating ~ label * domain + position_f * domain", RE$artifact_penalty_slope, lab), k = 2))
  add("drift slope by domain", pen_vec(lmm("rating ~ label * domain + drift_c * domain", RE$artifact_penalty_slope, r)))
  # no model: each session's mean rating under the human label minus its mean under the AI label (two artifacts each), averaged
  # per domain. Randomisation of the label within the session is the only assumption; it generalises over raters, not artifacts.
  dd <- aggregate(cbind(d = ifelse(label == "human", rating, -rating) / 2) ~ evaluator + domain, lab, sum)
  add("within-session differences, no model", list(est = tapply(dd$d, dd$domain, mean)[DOMS], V = diag(as.numeric(tapply(dd$d, dd$domain, function(x) var(x) / length(x))[DOMS]))))
  # ordinal: cumulative probit mixed model, same terms. Penalties are in latent SD units, so only its tests compare with the others.
  r$rating_o <- factor(r$rating, levels = sort(unique(r$rating)), ordered = TRUE)
  fo <- tryCatch(quiet(clmm(rating_o ~ label * domain + drift_c + (1 | artifact) + (1 | evaluator), data = r, link = "probit")), error = function(e) NULL)
  if (!is.null(fo)) add("ordinal probit (latent SD units)", pen_vec(fo, mode = "latent"))
  spec_tab <- do.call(rbind, specs); rownames(spec_tab) <- NULL
  tab(spec_tab, "specifications")

  # --- 3. finite-sample inference ----------------------------------------------------------------------------------------------
  fs <- function(method) {
    g <- pen_grid(primary, 3, lmer.df = method); s <- ci_names(as.data.frame(summary(g, infer = TRUE)))
    j <- as.data.frame(test(contrast(g, "eff", by = NULL), joint = TRUE))
    doms <- as.character(s$domain)
    ct <- ci_names(as.data.frame(summary(contrast(g, method = setNames(list(weights_for(doms, "code"), weights_for(doms, c("painting", "creative_writing"))), c(T_CODE, T_ARTS)), by = NULL), infer = TRUE)))
    cw <- s[doms == "creative_writing", ]
    rbind(data.frame(method = method, quantity = paste("penalty,", doms), estimate = s$estimate, SE = s$SE, df = s$df, ci_lo = s$ci_lo, ci_hi = s$ci_hi, statistic = s$estimate / s$SE, p = s$p.value),
          data.frame(method = method, quantity = T_CW, estimate = cw$estimate, SE = cw$SE, df = cw$df, ci_lo = cw$ci_lo, ci_hi = cw$ci_hi, statistic = cw$estimate / cw$SE,
                     p = if (is.finite(cw$df)) pt(cw$estimate / cw$SE, cw$df, lower.tail = FALSE) else pnorm(cw$estimate / cw$SE, lower.tail = FALSE)),
          data.frame(method = method, quantity = sprintf("%s (F on %d df)", T_EQUAL, j$df1), estimate = NA, SE = NA, df = j$df2, ci_lo = NA, ci_hi = NA, statistic = j$F.ratio, p = j$p.value),
          data.frame(method = method, quantity = ct$contrast, estimate = ct$estimate, SE = ct$SE, df = ct$df, ci_lo = ct$ci_lo, ci_hi = ct$ci_hi, statistic = ct$estimate / ct$SE, p = ct$p.value))
  }
  finite <- rbind(fs("asymptotic"), fs("satterthwaite"))
  # Kenward-Roger on the per-domain fits (the pooled fit is too large for it): the interval of each domain's own penalty
  kr <- do.call(rbind, lapply(DOMS, function(d) do.call(rbind, lapply(c("asymptotic", "satterthwaite", "kenward-roger"), function(m) {
    s <- ci_names(as.data.frame(summary(contrast(emmeans(strat[[d]]$fit, ~ label, lmer.df = m), method = CONTRASTS["penalty"]), infer = TRUE)))
    data.frame(domain = d, spec = strat[[d]]$spec, method = m, estimate = s$estimate, SE = s$SE, df = s$df, ci_lo = s$ci_lo, ci_hi = s$ci_hi, p = s$p.value) }))))
  tab(finite, "finite_sample_pooled"); tab(kr, "finite_sample_per_domain")

  # --- 5. artifact quality as a moderator ------------------------------------------------------------------------------------
  # The simplest measure is the mean of every other rating of the artifact. Those ratings were given under the randomised
  # labels and with unequal numbers per label, so the measure carries some of the label effect. Alternatives:
  #   unlabeled      the artifact's mean unlabeled rating: other raters, no label (but always last in the session, and few per artifact)
  #   balanced       mean of the artifact's human-label mean and AI-label mean, leaving the modelled rating out: equal weight per label
  #   split-half     balanced quality computed from one random half of the raters and used for the other half's ratings, both ways
  centre <- function(x, g) x - ave(x, g, FUN = function(v) mean(v, na.rm = TRUE))
  q_slope <- function(d, q, name) {
    d$q_c <- centre(q, d$domain); d <- d[!is.na(d$q_c), ]
    f <- lmm("rating ~ label * domain + label * q_c + domain * q_c + drift_c", RE$intercepts_only, d); cf <- summary(f)$coefficients
    e <- -cf["labelai:q_c", "Estimate"]; s <- cf["labelai:q_c", "Std. Error"]
    data.frame(quality = name, n_ratings = nrow(d), n_artifacts = length(unique(d$artifact)), estimate = e, SE = s, ci_lo = e - 1.96 * s, ci_hi = e + 1.96 * s, p = 2 * pnorm(-abs(e / s)))
  }
  sums <- tapply(r$rating, r$artifact, sum); ns <- tapply(r$rating, r$artifact, length)
  q_loo <- as.numeric((sums[lab$artifact] - lab$rating) / (ns[lab$artifact] - 1))
  unl <- r[r$label == "none", ]; q_unl <- as.numeric(tapply(unl$rating, unl$artifact, mean)[lab$artifact])
  bal <- function(x, drop_self = TRUE) {   # per rating of x: mean over the two labels of the artifact's label means, optionally leaving the rating out
    key <- paste(x$artifact, x$label); s <- tapply(x$rating, key, sum); n <- tapply(x$rating, key, length)
    m <- function(lbl) { k <- paste(x$artifact, lbl); own <- drop_self & x$label == lbl
      as.numeric((s[k] - ifelse(own, x$rating, 0)) / (n[k] - ifelse(own, 1, 0))) }
    (m("human") + m("ai")) / 2
  }
  q_bal <- bal(lab)
  split_once <- function() {
    ev <- unique(lab[c("evaluator", "domain")]); half <- ave(seq_len(nrow(ev)), ev$domain, FUN = function(i) sample(rep(1:2, length.out = length(i))))
    h <- half[match(lab$evaluator, ev$evaluator)]; q <- rep(NA_real_, nrow(lab))
    for (k in 1:2) { src <- lab[h != k, ]; mh <- tapply(src$rating[src$label == "human"], src$artifact[src$label == "human"], mean); ma <- tapply(src$rating[src$label == "ai"], src$artifact[src$label == "ai"], mean)
      q[h == k] <- as.numeric((mh[lab$artifact[h == k]] + ma[lab$artifact[h == k]]) / 2) }
    a1 <- tapply(q[h == 1], lab$artifact[h == 1], mean); a2 <- tapply(q[h == 2], lab$artifact[h == 2], mean); both <- intersect(names(a1), names(a2))
    dm <- lab$domain[match(both, lab$artifact)]   # agreement of the two half-sample qualities across artifacts, within domain
    c(unlist(q_slope(lab, q, "split")[c("estimate", "SE", "n_ratings", "n_artifacts")]), reliability = cor(centre(a1[both], dm), centre(a2[both], dm), use = "complete.obs"))
  }
  splits <- t(replicate(20, split_once()))
  e <- mean(splits[, "estimate"]); s <- mean(splits[, "SE"])
  quality <- rbind(q_slope(lab, q_loo, "leave-one-out mean of all other ratings"), q_slope(lab, q_unl, "unlabeled mean"),
                   q_slope(lab, q_bal, "label-balanced mean, leave-one-out"),
                   data.frame(quality = "label-balanced mean from the other half of raters (20 random splits, mean)", n_ratings = mean(splits[, "n_ratings"]), n_artifacts = mean(splits[, "n_artifacts"]),
                              estimate = e, SE = s, ci_lo = e - 1.96 * s, ci_hi = e + 1.96 * s, p = 2 * pnorm(-abs(e / s))))
  quality$note <- c("", sprintf("%.1f unlabeled ratings per artifact on average", mean(table(unl$artifact))), "",
                    sprintf("estimate ranges %.2f to %.2f over splits; half-sample qualities correlate %.2f across artifacts", min(splits[, "estimate"]), max(splits[, "estimate"]), mean(splits[, "reliability"])))
  tab(quality, "quality_moderation")

  # --- 6. AI penetration ----------------------------------------------------------------------------------------------------
  pv <- pen_vec(primary); se <- sqrt(diag(pv$V)); pts <- data.frame(domain = names(pv$est), penalty = pv$est, SE = se, ci_lo = pv$est - 1.96 * se, ci_hi = pv$est + 1.96 * se, penetration = unname(PENETRATION[names(pv$est)]))
  tab(pts, "penetration_points")
  wp <- pts[!is.na(pts$penetration), ]; rho <- function(x) cor(x$penalty, x$penetration, method = "spearman")
  sims <- replicate(20000, cor(rnorm(nrow(wp), wp$penalty, wp$SE), wp$penetration, method = "spearman"))
  tab(rbind(data.frame(domains = "all with a score", n = nrow(wp), spearman_rho = rho(wp), pearson_r = cor(wp$penalty, wp$penetration)),
            do.call(rbind, lapply(wp$domain, function(d) { x <- wp[wp$domain != d, ]; data.frame(domains = paste("without", d), n = nrow(x), spearman_rho = rho(x), pearson_r = cor(x$penalty, x$penetration)) }))), "penetration_leave_one_out")
  tab(data.frame(rho = sort(unique(round(sims, 3))), share_of_draws = as.numeric(table(round(sims, 3))) / length(sims)), "penetration_rho_uncertainty")

  # --- 8. further analyses ------------------------------------------------------------------------------------------------------
  # opinion: first collection (26 September) against the second (1 October)
  op <- one_dom("opinion"); op$batch <- factor(op$batch)
  fo2 <- lmm("rating ~ label * batch + drift_c", RE$intercepts_only, op)
  g <- contrast(emmeans(fo2, ~ label | batch), method = CONTRASTS["penalty"])
  ob <- rbind(with_ci(g)[c("batch", "estimate", "SE", "lower.CL", "upper.CL", "p.value")],
              data.frame(batch = "second minus first", with_ci(contrast(g, "revpairwise", by = NULL))[c("estimate", "SE", "lower.CL", "upper.CL", "p.value")]))
  ob$n_sessions <- c(as.integer(tapply(op$evaluator, op$batch, function(e) length(unique(e)))), length(unique(op$evaluator)))
  tab(ob, "opinion_by_collection")
  # opinion: the label beside agreement with the argument's position
  oa <- op[op$label != "none" & !is.na(op$agreement_score), ]; oa$label <- droplevels(oa$label)
  fa <- lmm("rating ~ label + agreement_score + drift_c", RE$intercepts_only, oa); cf <- summary(fa)$coefficients
  fi <- lmm("rating ~ label * agreement_score + drift_c", RE$intercepts_only, oa); ci_ <- summary(fi)$coefficients
  row <- function(term, e, s) data.frame(term = term, estimate = e, SE = s, ci_lo = e - 1.96 * s, ci_hi = e + 1.96 * s, p = 2 * pnorm(-abs(e / s)))
  tab(rbind(row("human label minus AI label", -cf["labelai", 1], cf["labelai", 2]), row("agreement, per step of the 5-point scale", cf["agreement_score", 1], cf["agreement_score", 2]),
            row("agreement, strongly agree minus strongly disagree", 4 * cf["agreement_score", 1], 4 * cf["agreement_score", 2]),
            row("change in penalty per agreement step", -ci_["labelai:agreement_score", 1], ci_["labelai:agreement_score", 2])), "opinion_agreement")
  # self-reported AI use (four domains; creative writing did not ask): change in penalty per step of the five-point frequency
  u <- lab[!is.na(lab$ai_use_score), ]; u$domain <- droplevels(u$domain); u$use_c <- centre(u$ai_use_score, u$domain)
  fu <- lmm("rating ~ label * domain + label * use_c + domain * use_c + drift_c", RE$intercepts_only, u); cu <- summary(fu)$coefficients
  tab(cbind(row("change in penalty per step of AI use (four domains)", -cu["labelai:use_c", 1], cu["labelai:use_c", 2]), n_raters = length(unique(u$evaluator))), "ai_use_trend")
  # pairwise domain differences in the penalty, Holm-adjusted (exploratory)
  pw <- ci_names(as.data.frame(summary(contrast(pen_grid(primary), "pairwise", by = NULL), infer = TRUE, adjust = "none")))
  pw$p_holm <- p.adjust(pw$p.value, "holm"); tab(pw[c("contrast", "estimate", "SE", "ci_lo", "ci_hi", "p.value", "p_holm")], "pairwise_domains")
  # label means against the unlabeled block (human premium, AI discount): rests on extrapolating drift to the last position
  dc <- with_ci(contrast(emmeans(primary, ~ label | domain), method = CONTRASTS)); tab(dc[c("domain", "contrast", "estimate", "SE", "lower.CL", "upper.CL", "p.value")], "label_decomposition")
  raw <- aggregate(rating ~ domain + label, r, function(x) c(mean = mean(x), sd = sd(x), n = length(x)))
  tab(data.frame(domain = raw$domain, label = raw$label, mean = raw$rating[, "mean"], sd = raw$rating[, "sd"], n = raw$rating[, "n"]), "raw_means")
  invisible(list(spec = spec_tab, reg = reg))
}

res <- lapply(c(no_floors = "no_floors", floors = "floors"), run_selection)

# --- 4. timing: does the randomised label predict falling under a floor? ------------------------------------------------------
# Population: sessions that pass every exclusion but timing. A session holds two ratings under each label, so its exclusion cannot
# depend on how many of each it saw; what can differ by label is how long a rating took and which label came first.
tm <- do.call(rbind, lapply(names(exports), function(d) {
  ex <- exports[[d]]; fl <- floors(d); s <- assemble_ratings(ex)$sessions
  s$under_floor <- s$median_time_spent < fl[["min_median_ms"]] | s$min_time_spent < fl[["min_rating_ms"]]
  l <- ex$labeled[file_set(ex$labeled) %in% file_set(s), ]; m <- match(l$session_id, s$session_id)
  data.frame(domain = d, evaluator = l$session_id, artifact = l$artifact_id, label = factor(l$stated_author, levels = c("human", "ai")), position = l$survey_pos, time_ms = l$time_spent, rating = l$rating,
             fast = l$time_spent < fl[["min_rating_ms"]], session_under_floor = s$under_floor[m])
}))
tm$domain <- factor(tm$domain); TD <- levels(tm$domain)
first <- tm[tm$position == 1, ]
by_first <- do.call(rbind, lapply(c(TD, "all"), function(d) { x <- if (d == "all") first else first[first$domain == d, ]
  t <- table(x$label, x$session_under_floor); ft <- fisher.test(t)
  data.frame(domain = d, sessions = nrow(x), share_excluded_first_label_human = mean(x$session_under_floor[x$label == "human"]), share_excluded_first_label_ai = mean(x$session_under_floor[x$label == "ai"]),
             odds_ratio_ai_first = unname(ft$estimate), ci_lo = ft$conf.int[1], ci_hi = ft$conf.int[2], p = ft$p.value) }))
write_table(by_first, OUT, "timing_exclusion_by_first_label")
fast <- do.call(rbind, lapply(c(TD, "all"), function(d) { x <- if (d == "all") tm else tm[tm$domain == d, ]
  # paired within session: fast ratings under the AI label minus under the human label (each session has two of each)
  n <- tapply(ifelse(x$label == "ai", 1, -1) * x$fast, x$evaluator, sum); n <- n[n != 0]
  bt <- if (length(n)) binom.test(sum(n > 0), length(n)) else list(p.value = NA)
  lt <- tapply(ifelse(x$label == "ai", 1, -1) * log(x$time_ms) / 2, x$evaluator, sum); tt <- t.test(lt)
  data.frame(domain = d, ratings = nrow(x), share_under_rating_floor_human_label = mean(x$fast[x$label == "human"]), share_under_rating_floor_ai_label = mean(x$fast[x$label == "ai"]),
             sessions_more_fast_under_ai = sum(n > 0), sessions_more_fast_under_human = sum(n < 0), p_sign_test = bt$p.value,
             time_ratio_ai_over_human = exp(tt$estimate), ratio_ci_lo = exp(tt$conf.int[1]), ratio_ci_hi = exp(tt$conf.int[2]), p_time = tt$p.value) }))
write_table(fast, OUT, "timing_by_label")
# and the penalty among the sessions the floors remove, beside those they keep (within-session differences, no model)
dd <- aggregate(cbind(d = ifelse(label == "human", rating, -rating) / 2) ~ evaluator + domain + session_under_floor, tm, sum)
write_table(do.call(rbind, lapply(TD, function(d) do.call(rbind, lapply(c(FALSE, TRUE), function(u) { x <- dd$d[dd$domain == d & dd$session_under_floor == u]; tt <- t.test(x)
  data.frame(domain = d, sessions = ifelse(u, "under a floor (removed by the timing rule)", "above both floors (kept)"), n = length(x), penalty = mean(x), ci_lo = tt$conf.int[1], ci_hi = tt$conf.int[2]) })))), OUT, "penalty_by_timing_status")

# --- 7. inferential hierarchy -------------------------------------------------------------------------------------------------
# Calibration (the creative-writing penalty, against prior work) is one test. Domain dependence is a gate (penalties equal)
# followed by its two planned contrasts, Holm-adjusted within the pair and read only if the gate rejects. The per-domain tests
# against zero are a descriptive family, Holm over the domains. Everything else is exploratory: intervals, no claims.
hier <- do.call(rbind, lapply(names(res), function(sel) { s <- res[[sel]]$spec; s <- s[s$spec == "primary: artifact penalty slope", ]
  g <- function(q) s[s$quantity == q, ]
  cal <- g(T_CW); eq <- g(T_EQUAL)
  ct <- s[s$quantity %in% c(T_CODE, T_ARTS), ]; dz <- s[grepl("^penalty, ", s$quantity) & !grepl("mean of domains", s$quantity), ]
  gate <- eq$p < 0.05
  conf <- rbind(cal, eq, ct); all4 <- p.adjust(conf$p, "holm")
  rbind(data.frame(selection = sel, family = "1 calibration", test = cal$quantity, estimate = cal$estimate, ci_lo = cal$ci_lo, ci_hi = cal$ci_hi, p_unadjusted = cal$p, p_family = cal$p, rule = "single test, alpha 0.05 one-sided", p_holm_all_main_tests = all4[1]),
        data.frame(selection = sel, family = "2 domain dependence: gate", test = eq$quantity, estimate = NA, ci_lo = NA, ci_hi = NA, p_unadjusted = eq$p, p_family = eq$p, rule = "single omnibus test, alpha 0.05; gates family 3", p_holm_all_main_tests = all4[2]),
        data.frame(selection = sel, family = "3 planned domain contrasts", test = ct$quantity, estimate = ct$estimate, ci_lo = ct$ci_lo, ci_hi = ct$ci_hi, p_unadjusted = ct$p, p_family = if (gate) p.adjust(ct$p, "holm") else NA,
                   rule = "Holm over the two contrasts, read only if the gate rejects", p_holm_all_main_tests = all4[3:4]),
        data.frame(selection = sel, family = "4 per-domain penalty against zero (descriptive)", test = dz$quantity, estimate = dz$estimate, ci_lo = dz$ci_lo, ci_hi = dz$ci_hi, p_unadjusted = dz$p, p_family = p.adjust(dz$p, "holm"),
                   rule = "Holm over the five domains", p_holm_all_main_tests = NA)) }))
write_table(hier, OUT, "inferential_hierarchy")

for (sel in names(res)) { cat("\n==", sel, "\n"); s <- res[[sel]]$spec; print(s[s$quantity %in% c(T_CW, T_EQUAL, T_CODE, T_ARTS) | grepl("^penalty, ", s$quantity), c("spec", "quantity", "estimate", "ci_lo", "ci_hi", "p")], digits = 3, row.names = FALSE) }
cat("\nTables written to", OUT, "\n")
si <- capture.output(sessionInfo()); writeLines(si[!grepl("^(BLAS|LAPACK|Matrix products)", si)], file.path(ROOT, "results", "session_info.txt"))   # versions behind these tables (library paths left out)
