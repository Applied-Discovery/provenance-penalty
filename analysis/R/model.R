# model.R -- the mixed model, the penalty contrasts and the cross-domain tests.
#
# Takes the one-row-per-rating table of load_data.R. The penalty is the rating under the human label minus the
# rating under the AI label; contrasts are taken on estimated marginal means.

suppressPackageStartupMessages({ library(lme4); library(emmeans) })
emm_options(lmer.df = "asymptotic",   # z-based intervals; analysis.R adds Satterthwaite and Kenward-Roger
            msg.interaction = FALSE)  # the pooled penalty averages over label:domain on purpose

CTRL <- lmerControl(optimizer = "bobyqa", calc.derivs = FALSE)

# Drift enters as a centred linear term in artifact position. The unlabeled rating comes last, so the unlabeled level
# is separated from drift only by extrapolating the trend fitted on the labeled part of the session; the
# human-minus-AI penalty does not depend on that, since the two labels are balanced over position.
prep <- function(d) {
  d$drift_c <- d$position - mean(d$position); d$domain <- droplevels(d$domain)
  d$pen_c <- unname(c(none = 0, human = 0.5, ai = -0.5)[as.character(d$label)])   # the penalty contrast as a covariate, for the artifact penalty slope
  d
}

# Random-effects structures, richest first. The primary model is the first that converges without a singular fit:
#   full                    correlated label slopes for artifact and rater
#   no_eval_slope           correlated label slopes for artifact only
#   artifact_penalty_slope  one variance for the human-minus-AI slope per artifact (`pen_c`: +0.5 human, -0.5 AI,
#                           0 unlabeled), uncorrelated with the artifact intercept
#   intercepts_only         random intercepts for artifact and rater
# Single-domain data (one domain's own fit) drop the domain terms.
RE_FORMS <- list(
  full                   = "(1 + label | artifact) + (1 + label | evaluator)",
  no_eval_slope          = "(1 + label | artifact) + (1 | evaluator)",
  artifact_penalty_slope = "(1 | artifact) + (0 + pen_c | artifact) + (1 | evaluator)",
  intercepts_only        = "(1 | artifact) + (1 | evaluator)")
label_terms <- function(d) if (nlevels(d$domain) > 1) "label * domain" else "label"
fit_primary <- function(d) {
  d <- prep(d)
  forms <- lapply(RE_FORMS, function(re) as.formula(paste("rating ~", label_terms(d), "+ drift_c +", re)))
  f <- fit_fallback(forms, d)
  if (nlevels(d$domain) == 1) attr(f$fit, "domain") <- levels(d$domain)   # the contrast functions need the name
  f
}
single_domain <- function(fit) !"domain" %in% all.vars(formula(fit))

# A fit is accepted when it converged without messages and is not singular.
fit_ok <- function(fit) !isSingular(fit, tol = 1e-4) && length(fit@optinfo$conv$lme4$messages) == 0

fit_fallback <- function(forms, d) {
  last <- names(forms)[length(forms)]
  for (nm in names(forms)) {
    fit <- suppressMessages(suppressWarnings(lmer(forms[[nm]], data = d, control = CTRL)))
    if (fit_ok(fit) || nm == last) return(list(fit = fit, spec = nm))
  }
}

# Contrasts on emmeans over label levels ordered (none, human, ai).
CONTRASTS <- list(penalty = c(0, 1, -1), ai_discount = c(1, 0, -1), human_premium = c(-1, 1, 0))

# Each returns estimate, SE, 95% interval (lower.CL, upper.CL) and the two-sided p, one row per contrast.
with_ci <- function(ct) {
  out <- as.data.frame(summary(ct, infer = c(TRUE, TRUE), level = 0.95, adjust = "none"))
  names(out)[grepl("LCL$", names(out))] <- "lower.CL"; names(out)[grepl("UCL$", names(out))] <- "upper.CL"   # emmeans says asymp.LCL under z
  out
}
penalties_by_domain <- function(fit) {
  if (single_domain(fit)) { out <- penalty_pooled(fit); out$domain <- factor(attr(fit, "domain")); return(out) }
  with_ci(contrast(emmeans(fit, ~ label | domain), method = CONTRASTS))
}
penalty_pooled <- function(fit) with_ci(contrast(emmeans(fit, ~ label), method = CONTRASTS))

# The creative-writing penalty, one-sided (greater than 0), with its 95% interval and whether that interval covers
# the published value.
test_creative_writing <- function(fit, published = 0.5) {
  pen <- contrast(emmeans(fit, "label", by = if (single_domain(fit)) NULL else "domain"), method = CONTRASTS["penalty"])
  ci <- with_ci(pen)
  if (single_domain(fit)) ci$domain <- attr(fit, "domain")
  p1 <- as.data.frame(test(pen, side = ">"))
  i <- which(ci$domain == "creative_writing")
  if (length(i) == 0) return(NULL)   # creative writing not in the data
  list(estimate = ci$estimate[i], SE = ci$SE[i], ci_lo = ci$lower.CL[i], ci_hi = ci$upper.CL[i],
       p_one = p1$p.value[i], covers_published = ci$lower.CL[i] <= published && ci$upper.CL[i] >= published)
}

# Per-domain penalties, Holm-adjusted; plus pooled.
test_domains <- function(fit) {
  bd <- penalties_by_domain(fit); bd <- bd[bd$contrast == "penalty", ]
  bd$p_holm <- p.adjust(bd$p.value, method = "holm")
  pooled <- penalty_pooled(fit); pooled <- pooled[pooled$contrast == "penalty", ]
  list(by_domain = bd, pooled = pooled)
}

# Joint Wald test that the human-minus-AI penalty is the same in every domain. Tests the penalty contrast only; the
# unlabeled level is confounded with session position and is left out.
test_equal <- function(fit) {
  if (single_domain(fit)) return(list(p = NA_real_, chisq = NA_real_, df = 0L, estimable = FALSE))
  pen <- contrast(emmeans(fit, ~ label | domain), method = CONTRASTS["penalty"])
  j <- as.data.frame(test(contrast(pen, "eff", by = NULL), joint = TRUE))
  list(p = j$p.value, chisq = j$F.ratio * j$df1, df = j$df1, estimable = TRUE)
}

# Planned contrasts of one domain group's penalty against the mean of the others: code, and the arts (painting and
# creative writing).
test_group_contrasts <- function(fit) {
  if (single_domain(fit)) return(NULL)
  pen <- contrast(emmeans(fit, ~ label | domain), method = CONTRASTS["penalty"])          # one penalty per domain
  doms <- as.character(as.data.frame(pen)$domain)
  # Weights over the domains actually present. A contrast whose group is absent, or is every domain, is skipped.
  grp <- function(members) {
    members <- intersect(members, doms)
    if (length(members) == 0 || length(members) == length(doms)) return(NULL)
    ifelse(doms %in% members, 1 / length(members), -1 / (length(doms) - length(members)))
  }
  meth <- Filter(Negate(is.null), list(code_vs_rest = grp("code"), arts_vs_rest = grp(c("painting", "creative_writing"))))
  if (length(meth) == 0) return(NULL)
  with_ci(contrast(pen, method = meth, by = NULL))
}

# Actual provenance: the primary model plus label * actual_provenance. Returns the pooled penalty among human-made and
# among AI-made artifacts and their difference.
fit_provenance <- function(d) {
  d <- prep(d); d$actual_provenance <- factor(d$actual_provenance, levels = c("human", "ai"))
  forms <- lapply(RE_FORMS, function(re) as.formula(paste("rating ~", label_terms(d), "+ label * actual_provenance + drift_c +", re)))
  fit_fallback(forms, d)
}
test_provenance <- function(fit) {
  pen <- contrast(emmeans(fit, ~ label | actual_provenance), method = CONTRASTS["penalty"])
  rbind(with_ci(pen)[, c("actual_provenance", "estimate", "SE", "lower.CL", "upper.CL", "p.value")],
        data.frame(actual_provenance = "difference (human-made minus AI-made)",
                   with_ci(contrast(pen, method = list(difference = c(1, -1)), by = NULL))[, c("estimate", "SE", "lower.CL", "upper.CL", "p.value")]))
}
