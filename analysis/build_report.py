#!/usr/bin/env python3
"""Build results/report.html from the tables analysis.R wrote to results/tables/.

Usage: python3 analysis/build_report.py

The page is self-contained (inline CSS and SVG, no network). Every number comes from a table in tables/; the prose
around a number is conditional on it where its wording depends on the result.

Styling follows the Applied Discovery brand (v1.1). analysis/brand/ holds the brand tokens (tokens.css), the mark (on
paper and reversed, on ink) and the Latin subsets of Archivo and Source Serif 4 (SIL OFL 1.1, licences beside them);
all are inlined, the fonts as data URIs, so the page needs no network.
"""
import base64
import csv
import html
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
T = ROOT / "results" / "tables"
BRAND = ROOT / "analysis" / "brand"
SELS = ["no_floors", "floors"]
SEL_NAME = {"no_floors": "All attentive sessions", "floors": "Timing floors applied"}
SEL_SHORT = {"no_floors": "no floors", "floors": "floors"}
NAMES = {"painting": "Painting", "creative_writing": "Creative writing", "opinion": "Opinion", "legal": "Legal", "code": "Code"}
ORDER = ["painting", "creative_writing", "opinion", "legal", "code"]
PRIMARY = "primary: artifact penalty slope"


def read(name, sel=None):
    p = (T / sel if sel else T) / f"{name}.csv"
    with open(p, newline="") as f:
        rows = list(csv.DictReader(f))
    for r in rows:
        for k, v in r.items():
            if v in ("", "NA"):
                r[k] = None
            else:
                try:
                    r[k] = float(v)
                except ValueError:
                    if v in ("TRUE", "FALSE"):
                        r[k] = v == "TRUE"
    return rows


def one(rows, **kv):
    m = [r for r in rows if all(r.get(k) == v for k, v in kv.items())]
    assert len(m) == 1, (kv, len(m))
    return m[0]


def f2(x):
    return "" if x is None else f"{x:.2f}".replace("-", "−")


def ci(r, lo="ci_lo", hi="ci_hi"):
    return f"{f2(r[lo])} to {f2(r[hi])}"


def ec(r, key="estimate", lo="ci_lo", hi="ci_hi"):
    return f"{f2(r[key])} ({ci(r, lo, hi)})"


def pv(p):
    if p is None:
        return ""
    if p < 0.0001:
        return "&lt;0.0001"
    if p < 0.001:
        return f"{p:.4f}"
    return f"{p:.3f}" if p < 0.1 else f"{p:.2f}"


def pct(x):
    return f"{100 * x:.0f}%"


def table(headers, rows, num=(), cls=""):
    th = "".join(f'<th class="{"n" if i in num else ""}">{h}</th>' for i, h in enumerate(headers))
    body = "".join("<tr>" + "".join(f'<td class="{"n" if i in num else ""}">{c}</td>' for i, c in enumerate(r)) + "</tr>" for r in rows)
    return f'<div class="wrap"><table class="{cls}"><thead><tr>{th}</tr></thead><tbody>{body}</tbody></table></div>'


# --- tables ------------------------------------------------------------------------------------------------------------
spec = {s: read("specifications", s) for s in SELS}
hier = read("inferential_hierarchy")
slope = {s: read("artifact_slope", s) for s in SELS}
ladder = {s: read("re_ladder", s) for s in SELS}
fin = {s: read("finite_sample_pooled", s) for s in SELS}
kr = {s: read("finite_sample_per_domain", s) for s in SELS}
resid = {s: read("residual_sd_by_domain", s) for s in SELS}
per_dom = {s: read("per_domain_fits", s) for s in SELS}
quality = {s: read("quality_moderation", s) for s in SELS}
pen_pts = {s: read("penetration_points", s) for s in SELS}
pen_loo = {s: read("penetration_leave_one_out", s) for s in SELS}
pen_unc = {s: read("penetration_rho_uncertainty", s) for s in SELS}
op_batch = {s: read("opinion_by_collection", s) for s in SELS}
op_agree = {s: read("opinion_agreement", s) for s in SELS}
ai_use = {s: read("ai_use_trend", s) for s in SELS}
pairwise = {s: read("pairwise_domains", s) for s in SELS}
decomp = {s: read("label_decomposition", s) for s in SELS}
reg_pen = {s: read("standard/penalties", s) for s in SELS}
reg_unl = {s: read("standard/unlabeled", s) for s in SELS}
reg_prov = {s: read("standard/provenance", s) for s in SELS}
reg_excl = {s: read("standard/exclusions", s) for s in SELS}
reg_model = {s: read("standard/model", s) for s in SELS}
t_first = read("timing_exclusion_by_first_label")
t_label = read("timing_by_label")
t_status = read("penalty_by_timing_status")


def q(sel, quantity, sp=PRIMARY):
    return one(spec[sel], spec=sp, quantity=quantity)


def pen(sel, dom, sp=PRIMARY):
    return q(sel, f"penalty, {dom}", sp)


T_CW, T_EQUAL, T_CODE, T_ARTS = ("creative writing penalty > 0 (one-sided)", "penalties equal across domains", "code minus mean of other domains",
                    "painting and creative writing minus mean of other domains")
SPECS = []
for r in spec["no_floors"]:
    if r["spec"] not in SPECS:
        SPECS.append(r["spec"])
LINEAR_SPECS = [s for s in SPECS if "ordinal" not in s]

# --- charts (inline SVG) -------------------------------------------------------------------------------------------------
# The headline selection is ink (paper in dark mode) with circles; the floors selection is carmine with diamonds, so the two
# differ in colour and marker shape.
C = {"no_floors": "var(--series-1)", "floors": "var(--series-2)"}


def mark(s, x, y, r, ring=True, inner=""):
    """Point marker for selection s: circle (no floors) or diamond (floors), optionally ringed in the page colour."""
    st = f' stroke="var(--surface)" stroke-width="{2 if r >= 4 else 1}"' if ring else ""
    if s == "floors":
        r *= 1.25
        return f'<polygon points="{x:.1f},{y - r:.1f} {x + r:.1f},{y:.1f} {x:.1f},{y + r:.1f} {x - r:.1f},{y:.1f}" fill="{C[s]}"{st}>{inner}</polygon>'
    return f'<circle cx="{x:.1f}" cy="{y:.1f}" r="{r}" fill="{C[s]}"{st}>{inner}</circle>'


def ci_line(s, x1, x2, y1, y2, w):
    cap = "round"
    return f'<line x1="{x1:.1f}" x2="{x2:.1f}" y1="{y1:.1f}" y2="{y2:.1f}" stroke="{C[s]}" stroke-width="{w}" stroke-linecap="{cap}"/>'


def tip(text):
    return f"<title>{html.escape(text)}</title>"


def axis(x0, x1, y, lo, hi, step, label):
    sx = lambda v: x0 + (v - lo) / (hi - lo) * (x1 - x0)
    out = [f'<line x1="{x0}" x2="{x1}" y1="{y}" y2="{y}" class="ax"/>']
    v = lo
    while v <= hi + 1e-9:
        out.append(f'<line x1="{sx(v):.1f}" x2="{sx(v):.1f}" y1="{y}" y2="{y + 4}" class="ax"/><text x="{sx(v):.1f}" y="{y + 17}" class="tick" text-anchor="middle">{v:g}</text>')
        v += step
    out.append(f'<text x="{(x0 + x1) / 2}" y="{y + 36}" class="axl" text-anchor="middle">{label}</text>')
    return "".join(out), sx


def legend(x, y):
    out = ""
    for i, s in enumerate(SELS):
        x0 = x + i * 250
        out += ci_line(s, x0 - 8, x0 + 16, y, y, 2) + mark(s, x0 + 4, y, 4.5) + f'<text x="{x0 + 24}" y="{y + 4}" class="lab">{SEL_NAME[s]}</text>'
    return out


def fig_penalty():
    W, rowh, top, left = 760, 46, 44, 150
    H = top + rowh * len(ORDER) + 52
    lo, hi = -0.4, 1.6
    ax, sx = axis(left, W - 30, top + rowh * len(ORDER), lo, hi, 0.2, "Penalty: rating under the human label minus rating under the AI label (points on the 1 to 10 scale)")
    g = [f'<line x1="{sx(0):.1f}" x2="{sx(0):.1f}" y1="{top - 6}" y2="{top + rowh * len(ORDER)}" class="zero"/>', legend(left, 16)]
    for i, d in enumerate(ORDER):
        yc = top + rowh * i + rowh / 2
        g.append(f'<text x="{left - 12}" y="{yc + 4}" class="lab" text-anchor="end">{NAMES[d]}</text>')
        for j, s in enumerate(SELS):
            r = pen(s, d)
            y = yc + (j - 0.5) * 14
            g.append(f'<g>{ci_line(s, sx(r["ci_lo"]), sx(r["ci_hi"]), y, y, 2)}{mark(s, sx(r["estimate"]), y, 5)}'
                     f'<rect x="{sx(r["ci_lo"]) - 6:.1f}" y="{y - 7}" width="{sx(r["ci_hi"]) - sx(r["ci_lo"]) + 12:.1f}" height="14" fill="transparent">{tip(f"{NAMES[d]}, {SEL_NAME[s]}: {r['estimate']:.2f} (95% CI {r['ci_lo']:.2f} to {r['ci_hi']:.2f})")}</rect></g>')
            if j == 0:
                g.append(f'<text x="{sx(r["ci_hi"]) + 8:.1f}" y="{y + 4}" class="val">{f2(r["estimate"])}</text>')
    return f'<svg viewBox="0 0 {W} {H}" role="img" aria-label="Penalty by domain with 95% intervals, two data selections">{"".join(g)}{ax}</svg>'


def fig_specs():
    """Small multiples: one panel per domain, one row per specification, both selections."""
    specs = LINEAR_SPECS
    W, left, rowh, top, pw, gap = 1020, 290, 20, 50, 132, 14
    H = top + rowh * len(specs) + 50
    g = [legend(left, 14)]
    for k, sname in enumerate(specs):
        y = top + rowh * k + rowh / 2
        g.append(f'<text x="{left - 10}" y="{y + 4}" class="lab{" strong" if sname == PRIMARY else ""}" text-anchor="end">{html.escape(sname)}</text>')
    for i, d in enumerate(ORDER):
        x0 = left + i * (pw + gap)
        vals = [pen(s, d, sp) for s in SELS for sp in specs]
        lo = min(v["ci_lo"] for v in vals)
        hi = max(v["ci_hi"] for v in vals)
        lo, hi = min(lo, 0) - 0.05, hi + 0.05
        sx = lambda v: x0 + (v - lo) / (hi - lo) * pw
        g.append(f'<text x="{x0 + pw / 2}" y="{top - 10}" class="lab strong" text-anchor="middle">{NAMES[d]}</text>')
        g.append(f'<rect x="{x0}" y="{top}" width="{pw}" height="{rowh * len(specs)}" class="panel"/>')
        g.append(f'<line x1="{sx(0):.1f}" x2="{sx(0):.1f}" y1="{top}" y2="{top + rowh * len(specs)}" class="zero"/>')
        for t in (0, round(hi - 0.05, 1)):
            g.append(f'<text x="{sx(t):.1f}" y="{top + rowh * len(specs) + 15}" class="tick" text-anchor="middle">{t:g}</text>')
        for k, sname in enumerate(specs):
            for j, s in enumerate(SELS):
                r = pen(s, d, sname)
                y = top + rowh * k + rowh / 2 + (j - 0.5) * 7
                g.append(f'<g>{ci_line(s, sx(r["ci_lo"]), sx(r["ci_hi"]), y, y, 1.5)}{mark(s, sx(r["estimate"]), y, 3, ring=False)}'
                         f'<rect x="{x0}" y="{y - 3.5}" width="{pw}" height="7" fill="transparent">{tip(f"{NAMES[d]}, {sname}, {SEL_SHORT[s]}: {r['estimate']:.2f} ({r['ci_lo']:.2f} to {r['ci_hi']:.2f})")}</rect></g>')
    g.append(f'<text x="{left + (5 * pw + 4 * gap) / 2}" y="{H - 6}" class="axl" text-anchor="middle">Penalty (points), each panel on its own scale; vertical line at zero</text>')
    return f'<svg viewBox="0 0 {W} {H}" role="img" aria-label="Penalty per domain under each model specification">{"".join(g)}</svg>'


def fig_penetration():
    W, H, left, top, bottom = 620, 360, 70, 20, 300
    pts = [p for p in pen_pts["no_floors"] if p["penetration"] is not None]
    ax, sx = axis(left, W - 40, bottom, 0, 0.8, 0.2, "AI penetration (Economic Index observed exposure of the matching occupation)")
    lo, hi = -0.4, 1.6
    sy = lambda v: bottom - (v - lo) / (hi - lo) * (bottom - top)
    g = [ax, f'<line x1="{left}" x2="{W - 40}" y1="{sy(0):.1f}" y2="{sy(0):.1f}" class="zero"/>']
    v = lo
    while v <= hi + 1e-9:
        g.append(f'<text x="{left - 8}" y="{sy(v) + 4:.1f}" class="tick" text-anchor="end">{v:.1f}</text>')
        v += 0.4
    g.append(f'<text transform="translate(16 {(top + bottom) / 2}) rotate(-90)" class="axl" text-anchor="middle">Penalty (points)</text>')
    for p in pts:
        x = sx(p["penetration"])
        g.append(f'<g>{ci_line("no_floors", x, x, sy(p["ci_lo"]), sy(p["ci_hi"]), 2)}'
                 f'{mark("no_floors", x, sy(p["penalty"]), 6, inner=tip(f"{NAMES[p['domain']]}: penalty {p['penalty']:.2f} ({p['ci_lo']:.2f} to {p['ci_hi']:.2f}), penetration {p['penetration']:.3f}"))}'
                 f'<text x="{x + 10:.1f}" y="{sy(p["penalty"]) + 4:.1f}" class="lab">{NAMES[p["domain"]]}</text></g>')
    return f'<svg viewBox="0 0 {W} {H}" role="img" aria-label="Penalty against AI penetration, four domains">{"".join(g)}</svg>'


def figure(svg, title, caption):
    return f'<figure><figcaption class="ft">{title}</figcaption>{svg}<p class="cap">{caption}</p></figure>'


# --- derived facts for the prose --------------------------------------------------------------------------------------------
N = {s: {r["domain"]: r for r in reg_pen[s]} for s in SELS}
n_sess = {s: int(N[s]["pooled"]["n_evaluators"]) for s in SELS}
n_rat = {s: int(N[s]["pooled"]["n_ratings"]) for s in SELS}


def p_range(test):
    ps = [one(spec[s], spec=sp, quantity=test)["p"] for s in SELS for sp in SPECS]
    return min(ps), max(ps)


def est_range(test):
    es = [one(spec[s], spec=sp, quantity=test)["estimate"] for s in SELS for sp in LINEAR_SPECS]
    return min(es), max(es)


def sig_word(test):
    lo, hi = p_range(test)
    n_fail = sum(one(spec[s], spec=sp, quantity=test)["p"] >= 0.05 for s in SELS for sp in SPECS)
    total = len(SELS) * len(SPECS)
    return (f"significant at 0.05 in all {total} specification-by-selection combinations; largest p {pv(hi)}" if n_fail == 0
            else f"significant at 0.05 in {total - n_fail} of {total} specification-by-selection combinations; p from {pv(lo)} to {pv(hi)}")


def dom_sentence(d):
    a, b = pen("no_floors", d), pen("floors", d)
    return f"{NAMES[d]} {ec(a)}; with floors {ec(b)}"


legal_ps = [pen(s, "legal", sp)["p"] for s in SELS for sp in SPECS]
opinion_ps = [pen(s, "opinion", sp)["p"] for s in SELS for sp in SPECS]
hf = {(r["selection"], r["test"]): r for r in hier}
legal_holm = {s: hf[(s, "penalty, legal")]["p_family"] for s in SELS}

slope_pooled = {s: slope[s][0] for s in SELS}
se_infl = {s: slope_pooled[s]["mean_SE_with_slope"] / slope_pooled[s]["mean_SE_intercepts_only"] - 1 for s in SELS}
sig_slopes = {s: [r["scope"] for r in slope[s][1:] if r["p_boundary"] is not None and r["p_boundary"] < 0.05] for s in SELS}

rho_all = {s: pen_loo[s][0]["spearman_rho"] for s in SELS}
loo_rhos = {s: [r["spearman_rho"] for r in pen_loo[s][1:]] for s in SELS}
share_neg = {s: sum(r["share_of_draws"] for r in pen_unc[s] if r["rho"] < 0) for s in SELS}

# --- sections ---------------------------------------------------------------------------------------------------------------
sec = []


def h2(id_, t):
    sec.append(f'<h2 id="{id_}">{t}</h2>')


def p(t):
    sec.append(f"<p>{t}</p>")


# 1 summary
cw = {s: q(s, T_CW) for s in SELS}
h2("summary", "1. Headline results")
sec.append("<ul class='key'>"
           f"<li><b>The penalty exists in creative writing and matches the literature.</b> The same poem is rated {f2(cw['no_floors']['estimate'])} points higher (95% CI {ci(cw['no_floors'])}; one-sided p {pv(cw['no_floors']['p'])}) on the 10-point scale when labeled human-written rather than AI-generated. With the timing floors: {ec(cw['floors'])}. The estimate of Raj, Berg and Seamans (2026), rescaled to this scale, is 0.53 (0.45 to 0.60).</li>"
           f"<li><b>The penalty depends on the domain.</b> The test that the five penalties are equal rejects (chi-square {q('no_floors', T_EQUAL)['statistic']:.1f} on 4 df, p {pv(q('no_floors', T_EQUAL)['p'])}; with floors {q('floors', T_EQUAL)['statistic']:.1f}, p {pv(q('floors', T_EQUAL)['p'])}), and is {sig_word(T_EQUAL)}.</li>"
           f"<li><b>Painting carries by far the largest penalty</b>, {ec(pen('no_floors', 'painting'))}, more than twice any other domain. The arts (painting and creative writing) exceed the other three domains by {ec(q('no_floors', T_ARTS))} ({sig_word(T_ARTS)}).</li>"
           f"<li><b>Code shows the smallest penalty and it is not distinguishable from zero</b>: {ec(pen('no_floors', 'code'))}. It is below the mean of the other domains by {f2(-q('no_floors', T_CODE)['estimate'])} ({ci(q('no_floors', T_CODE))}; {sig_word(T_CODE)}). Code is the only expert-rated domain, so this contrast cannot separate the domain from the raters.</li>"
           f"<li><b>Legal and opinion show small penalties</b>: {dom_sentence('legal')}. {dom_sentence('opinion')}. Across specifications the opinion p-value runs from {pv(min(opinion_ps))} to {pv(max(opinion_ps))}; legal is borderline, with p between {pv(min(legal_ps))} and {pv(max(legal_ps))} across specifications and a Holm-adjusted p of {pv(legal_holm['no_floors'])} ({pv(legal_holm['floors'])} with floors).</li>"
           "<li><b>The conclusions do not depend on the modelling choices.</b> Section 4 refits the penalties under nine alternative specifications on both data selections; estimates move by a few hundredths of a point.</li>"
           f"<li><b>The link to AI penetration is not supported either way.</b> It rests on four domains (rho {f2(rho_all['no_floors'])}); dropping one domain at a time gives rho from {f2(min(loo_rhos['no_floors']))} to {f2(max(loo_rhos['no_floors']))}. It is reported as a description of four points, not as a test.</li>"
           "</ul>")
sec.append(figure(fig_penalty(), "Figure 1. The provenance penalty by domain",
                  f"Primary model, 95% intervals. Ink circles: every session passing the exclusions other than the timing floors ({n_sess['no_floors']:,} sessions, {n_rat['no_floors']:,} ratings). Carmine diamonds: the same, also removing sessions under the timing floors ({n_sess['floors']:,} sessions, {n_rat['floors']:,} ratings). Value labels are the circle estimates."))

# 2 data
h2("data", "2. Design and data")
p("Five domains, 40 artifacts each (20 human-made from dated pre-2021 sources, 20 AI counterparts made to match). Each participant, recruited on Prolific, rated four artifacts of one domain, two under a human label and two under an AI label, assigned independently of who made the artifact, then one unlabeled artifact, and guessed its maker. The penalty is the rating under the human label minus the rating under the AI label for the same work. Code was rated by participants who passed a coding screen; the other domains by lay raters.")
rows = []
for d in ORDER:
    e = {s: {r["reason"]: int(r["sessions"]) for r in reg_excl[s] if r["domain"] == d} for s in SELS}
    rows.append([NAMES[d], sum(e["floors"].values()), e["floors"]["screened_out"], e["floors"]["withdrawn"], e["floors"]["duplicate"] + e["floors"]["incomplete"], e["floors"]["attention"], e["no_floors"]["kept"], e["floors"]["timing"], e["floors"]["kept"]])
rows.append(["<b>Total</b>"] + [f"<b>{sum(r[i] for r in rows):,}</b>" for i in range(1, 9)])
sec.append(table(["Domain", "Sessions", "Screened out", "Withdrew at debrief", "Duplicate or incomplete", "Failed attention check", "<b>Kept, no floors</b>", "Under a timing floor", "<b>Kept, floors</b>"], rows, num=range(1, 9)))
ob = {r["batch"]: r for r in op_batch["floors"]}
p(f"Opinion was collected twice under the same protocol, on 26 September and 1 October 2026: {int(ob['first']['n_sessions'])} and {int(ob['second']['n_sessions'])} sessions under the floors. Both are analysed together; section 7 compares them. Code was also collected in two runs (18 and 26 September), analysed together.")

# 3 hierarchy
h2("tests", "3. Main tests and the inferential hierarchy")
p("The study asks two questions: does the method reproduce the known penalty in creative writing (calibration), and does the penalty depend on the domain. Calibration is a single test. Domain dependence is a gate (are the five penalties equal?) followed by two planned contrasts, code against the other domains and the arts against the other domains, which are read only if the gate rejects and are Holm-adjusted within the pair. The per-domain tests against zero are a descriptive family with Holm over the five domains. Everything in sections 6 and 7 is exploratory: intervals are reported and no claim rests on a p-value. The last column applies Holm over all four main tests at once, the most conservative reading; no conclusion changes under it.")
rows = []
for r in hier:
    if r["selection"] != "no_floors":
        continue
    o = hf[("floors", r["test"])]
    name = r["test"].replace("penalty, ", "")
    name = NAMES.get(name, name)
    est = "" if r["estimate"] is None else ec(r)
    est_o = "" if o["estimate"] is None else ec(o)
    rows.append([r["family"], name, est, pv(r["p_unadjusted"]), pv(r["p_family"]), pv(r["p_holm_all_main_tests"]), est_o, pv(o["p_unadjusted"]), pv(o["p_family"])])
sec.append(table(["Family", "Test", "Estimate (95% CI)", "p", "p within family", "p, Holm over all four", "With floors: estimate", "p", "p within family"], rows, num=(3, 4, 5, 7, 8)))
p(f"Test of equal penalties: chi-square {q('no_floors', T_EQUAL)['statistic']:.1f} (no floors) and {q('floors', T_EQUAL)['statistic']:.1f} (floors) on 4 df. The creative-writing test is one-sided; all others two-sided.")

# 4 robustness
h2("robust", "4. Robustness to the model")
p("Each row of Figure 2 is one specification fitted on both selections: the primary model first, then alternatives that each change one thing.")
sec.append(figure(fig_specs(), "Figure 2. Penalty per domain under each specification", "95% intervals. Hover a mark for its values. The ordinal model is not drawn because its penalties are in latent standard deviations; its tests are in the table below."))
SPEC_NOTE = {
    PRIMARY: "Random intercepts for rater and artifact, plus a penalty slope per artifact (uncorrelated)",
    "intercepts only": "Random intercepts for rater and artifact only",
    "artifact and evaluator penalty slopes": "Adds a penalty slope per rater (two ratings per label each)",
    "residual variance by domain": "One residual variance per domain instead of one for all",
    "one fit per domain": "Every variance, the drift slope and the random-effects rung are the domain's own",
    "labeled ratings only": "Drops the unlabeled rating (always last) from the fit",
    "labeled only, position as a factor by domain": "Position 1 to 4 as categories, separately per domain, instead of a shared linear drift",
    "drift slope by domain": "Linear drift, one slope per domain",
    "within-session differences, no model": "Mean of each rater's human-labeled minus AI-labeled ratings; randomisation only",
    "ordinal probit (latent SD units)": "Cumulative probit mixed model; rating treated as ordered categories",
}
rows = []
for sp in SPECS:
    a = {t: {s: one(spec[s], spec=sp, quantity=t) for s in SELS} for t in (T_CW, T_EQUAL, T_CODE, T_ARTS)}
    lin = "ordinal" not in sp
    cell = lambda t: (f"{f2(a[t]['no_floors']['estimate'])} / {f2(a[t]['floors']['estimate'])}<br>" if lin else "") + f"<span class='sub'>p {pv(a[t]['no_floors']['p'])} / {pv(a[t]['floors']['p'])}</span>"
    rows.append([f"<b>{html.escape(sp)}</b><br><span class='sub'>{SPEC_NOTE.get(sp, '')}</span>", cell(T_CW),
                 f"{a[T_EQUAL]['no_floors']['statistic']:.1f} / {a[T_EQUAL]['floors']['statistic']:.1f}<br><span class='sub'>p {pv(a[T_EQUAL]['no_floors']['p'])} / {pv(a[T_EQUAL]['floors']['p'])}</span>", cell(T_CODE), cell(T_ARTS)])
sec.append(table(["Specification", "Creative writing &gt; 0", "Penalties equal: chi-square (4 df)", "Code minus others", "Arts minus others"], rows, num=(1, 2, 3, 4)))
p("Each cell gives no floors / floors. All tests here are z-based so the rows are comparable; section 5 gives the finite-sample versions.")
lo21, hi21 = est_range(T_CODE)
p(f"Reading: the creative-writing test, the test of equal penalties and the arts contrast are stable in size and significance. The code contrast ranges from {f2(lo21)} to {f2(hi21)} and is {sig_word(T_CODE)}; it is the least secure of the four main results and carries the expertise confound noted above.")

# 5 checks on the model
h2("checks", "5. Checks on the model")
sec.append("<h3>5.1 Does the penalty vary across artifacts? (random-effects structure)</h3>")
p(f"The primary random-effects structure is the first in a ladder, richest first, that converges without a singular fit. In the pooled fit on both selections this is one variance for the human-minus-AI slope per artifact, uncorrelated with the artifact intercept."
  + (" The two richer rungs above it are singular on both selections." if all(not one(ladder[s], model=m)["accepted"] for s in SELS for m in ("full", "no_eval_slope")) else " Of the two richer rungs above it, at least one is not singular on one selection; see the ladder table in <code>tables/</code>.")
  + f" The estimated spread of the penalty across artifacts is small, SD {f2(slope_pooled['no_floors']['sd_penalty_slope'])} points (profile 95% interval {f2(slope_pooled['no_floors']['profile_lo'])} to {f2(slope_pooled['no_floors']['profile_hi'])}), and the likelihood-ratio test against zero does not reject (p {pv(slope_pooled['no_floors']['p_boundary'])}; with floors SD {f2(slope_pooled['floors']['sd_penalty_slope'])}, p {pv(slope_pooled['floors']['p_boundary'])}). So the slope variance is estimable and small, and zero is not excluded. Keeping it is conservative: it widens the penalty standard errors by {pct(se_infl['no_floors'])} ({pct(se_infl['floors'])} with floors) and leaves the estimates unchanged.")
rows = []
for a, b in zip(slope["no_floors"], slope["floors"]):
    nm = NAMES.get(a["scope"], a["scope"].capitalize())
    rows.append([nm, f2(a["sd_penalty_slope"]), f"{f2(a['profile_lo'])} to {f2(a['profile_hi'])}", pv(a["p_boundary"]), f"{a['mean_SE_intercepts_only']:.3f} &rarr; {a['mean_SE_with_slope']:.3f}",
                 f2(b["sd_penalty_slope"]), pv(b["p_boundary"])])
sec.append(table(["Fit", "SD of penalty across artifacts", "Profile 95% interval", "p (variance = 0)", "Penalty SE: intercepts only &rarr; with slope", "With floors: SD", "p"], rows, num=(1, 2, 3, 4, 5, 6)))
sig_txt = ("Per domain, the slope variance is distinguishable from zero only in " + " and ".join(NAMES.get(x, x).lower() for x in sig_slopes["no_floors"]) + ", where some answers attract a clearly larger penalty than others." if sig_slopes["no_floors"]
           else "Per domain, no slope variance is distinguishable from zero.")
p(sig_txt + " A rater-level penalty slope is estimable only weakly, from two ratings per label; adding it changes nothing (Figure 2, third row).")

sec.append("<h3>5.2 Finite-sample inference</h3>")
rows = []
for sname in SELS:
    f = fin[sname]
    for r in [x for x in f if x["method"] == "satterthwaite"]:
        a = one(f, method="asymptotic", quantity=r["quantity"])
        nm = r["quantity"].replace("penalty, ", "")
        rows.append([SEL_SHORT[sname], NAMES.get(nm, nm), "" if r["estimate"] is None else f2(r["estimate"]), "" if a["estimate"] is None else ci(a), pv(a["p"]), f"{r['df']:.0f}", "" if r["estimate"] is None else ci(r), pv(r["p"])])
sec.append(table(["Selection", "Quantity", "Estimate", "z-based 95% CI", "p", "Satterthwaite df", "t-based 95% CI", "p"], rows, num=(2, 3, 4, 5, 6, 7)))
rows = []
for sname in SELS:
    for d in ORDER:
        z, kk = one(kr[sname], domain=d, method="asymptotic"), one(kr[sname], domain=d, method="kenward-roger")
        rows.append([SEL_SHORT[sname], NAMES[d], str(kk["spec"]).replace("_", " "), f2(kk["estimate"]), ci(z), pv(z["p"]), f"{kk['df']:.0f}", ci(kk), pv(kk["p"])])
sec.append(table(["Selection", "Domain (own fit)", "Random effects", "Estimate", "z-based 95% CI", "p", "Kenward-Roger df", "KR 95% CI", "p"], rows, num=(3, 4, 5, 6, 7, 8)))
krd = [(s, r) for s in SELS for r in kr[s] if r["method"] == "kenward-roger"]
kr_min = min(r["df"] for _, r in krd)
sat_min = min(r["df"] for s in SELS for r in fin[s] if r["method"] == "satterthwaite")
width = lambda r: r["ci_hi"] - r["ci_lo"]
worst = max(width(r) / width(one(kr[s], domain=r["domain"], method="asymptotic")) - 1 for s, r in krd)
worst_pooled = max(width(r) / width(one(fin[s], method="asymptotic", quantity=r["quantity"])) - 1 for s in SELS for r in fin[s] if r["method"] == "satterthwaite" and r["estimate"] is not None)
flips = [f"{NAMES[r['domain']]} ({SEL_SHORT[s]})" for s, r in krd if (r["p"] < 0.05) != (one(kr[s], domain=r["domain"], method="asymptotic")["p"] < 0.05)]
flips_pooled = [r["quantity"] for s in SELS for r in fin[s] if r["method"] == "satterthwaite" and (r["p"] < 0.05) != (one(fin[s], method="asymptotic", quantity=r["quantity"])["p"] < 0.05)]
p(f"First table: Satterthwaite on the pooled primary fit. Denominator degrees of freedom run from {sat_min:.0f} upward and the widest change in an interval is {100 * worst_pooled:.1f}%. Second table: Kenward-Roger on each domain's own fit (the pooled fit is too large for it). Where a domain's fit keeps the artifact penalty slope, the degrees of freedom fall to about the number of artifacts (smallest {kr_min:.0f}), since artifacts are the unit of generalisation; intervals widen by at most {100 * worst:.1f}%. "
  + ("No test changes side of 0.05 under either method." if not flips and not flips_pooled else "Tests that change side of 0.05: " + ", ".join(flips + flips_pooled) + ".")
  + " The z-based intervals are therefore slightly optimistic but adequate; the main tests are far from the threshold, and the borderline ones (legal, the code contrast) are borderline under every method.")

sec.append("<h3>5.3 Timing floors: are the exclusions differential by label?</h3>")
tl = one(t_label, domain="all")
tf = one(t_first, domain="all")
p("Time on an artifact is a behaviour that follows the randomised label, so the analysis without the floors is primary and the floored selection is a sensitivity analysis. Both are shown throughout. The floors come from a reading-speed rule on each domain's artifact lengths (<code>analysis/timing_floors.R</code>).")
p(f"Every session has two ratings under each label, so a session-level exclusion cannot depend on how many of each label a rater saw. What can differ by label is how long a rating took and which label came first. Neither does. Ratings under the AI label took {tl['time_ratio_ai_over_human']:.3f} times as long as under the human label (95% CI {tl['ratio_ci_lo']:.3f} to {tl['ratio_ci_hi']:.3f}, paired within rater). {pct(tl['share_under_rating_floor_ai_label'])} of AI-labeled and {pct(tl['share_under_rating_floor_human_label'])} of human-labeled ratings fell under the per-rating floor (sign test p {pv(tl['p_sign_test'])}). Sessions whose first artifact carried the AI label were excluded at {pct(tf['share_excluded_first_label_ai'])} against {pct(tf['share_excluded_first_label_human'])} (odds ratio {f2(tf['odds_ratio_ai_first'])}, {ci(tf)}, p {pv(tf['p'])}).")
rows = []
for d in ORDER:
    a, b = one(t_label, domain=d), one(t_first, domain=d)
    k, u = one(t_status, domain=d, sessions="above both floors (kept)"), one(t_status, domain=d, sessions="under a floor (removed by the timing rule)")
    rows.append([NAMES[d], f"{a['time_ratio_ai_over_human']:.2f} ({a['ratio_ci_lo']:.2f} to {a['ratio_ci_hi']:.2f})", f"{pct(a['share_under_rating_floor_ai_label'])} / {pct(a['share_under_rating_floor_human_label'])}", pv(a["p_sign_test"]),
                 f"{pct(b['share_excluded_first_label_ai'])} / {pct(b['share_excluded_first_label_human'])}", pv(b["p"]), f"{ec(k, 'penalty')}, n {int(k['n'])}", f"{ec(u, 'penalty')}, n {int(u['n'])}"])
sec.append(table(["Domain", "Time ratio, AI label over human label", "Ratings under per-rating floor, AI / human label", "p", "Sessions excluded, AI-first / human-first", "p", "Raw penalty, sessions kept", "Raw penalty, sessions removed"], rows, num=(1, 2, 3, 4, 5, 6, 7)))
pt = one(t_label, domain="painting")
p("Per domain these are fifteen unadjusted comparisons; " + (f"the only one below 0.05 is time on screen in painting (ratio {pt['time_ratio_ai_over_human']:.2f}, p {pv(pt['p_time'])}), where almost no session is under a floor. " if pt["p_time"] < 0.05 else "")
  + "The last two columns are within-rater mean differences with no model. The removed sessions give noisy penalties that are lower than the kept ones in some domains and higher in others, with no consistent pattern; the two selections differ by less than their intervals everywhere. The exclusions are not differential by label, so either selection gives a valid comparison; they differ in the population of raters they describe.")

sec.append("<h3>5.4 Residual variance by domain</h3>")
rs = resid["no_floors"]
p(f"Residual SDs differ by domain (likelihood-ratio test against a common variance: chi-square {rs[0]['lrt_vs_common_variance']:.0f} on 4 df, p {pv(rs[0]['p'])}): " + ", ".join(f"{NAMES[r['domain']].lower()} {r['residual_sd']:.2f}" for r in sorted(rs, key=lambda r: r["residual_sd"])) + ". Allowing for this (Figure 2, fourth row) or fitting each domain entirely on its own (fifth row) redistributes precision, narrowing the intervals of the low-variance domains and widening the others, without changing any estimate by more than a few hundredths or any decision on the main tests.")

sec.append("<h3>5.5 The unlabeled rating and the position term</h3>")
p("The unlabeled rating is always last, so it informs the variance components and the drift slope while being confounded with position. Dropping it and fitting the four randomised ratings alone (Figure 2, sixth row) gives the same penalties and intervals. So does replacing the shared linear drift with position as a factor that differs by domain (seventh row), or with one linear slope per domain (eighth row). The label is balanced over positions one to four by design, so the drift specification does not affect the penalty.")

# 6 exploratory
h2("explore", "6. Exploratory results")
sec.append("<h3>6.1 AI penetration</h3>")
sec.append(figure(fig_penetration(), "Figure 3. Penalty against AI penetration: the four domains with a score", "Penalties from the primary model without floors, 95% intervals. Opinion has no matching occupation and no score."))
rows = [[r["domains"].replace("without ", "Without ").replace("_", " ").replace("all with a score", "All four"), int(r["n"]), f2(r["spearman_rho"]), f2(r["pearson_r"]), f2(b["spearman_rho"])] for r, b in zip(pen_loo["no_floors"], pen_loo["floors"])]
sec.append(table(["Domains", "n", "Spearman rho", "Pearson r", "Spearman rho, floors"], rows, num=(1, 2, 3, 4)))
p(f"With four points a rank correlation can take only a handful of values and cannot reach conventional significance unless the order is perfect. Here it is {f2(rho_all['no_floors'])}, and leaving one domain out moves it anywhere between {f2(min(loo_rhos['no_floors']))} and {f2(max(loo_rhos['no_floors']))}. The penalties are themselves estimates: redrawing them from their sampling distributions gives a negative rho in {pct(share_neg['no_floors'])} of draws. Code has the highest penetration and the lowest penalty, which fits an inverse relation, but painting has the second-highest penetration score and the highest penalty, which does not. The data neither support nor contradict an inverse relation; four domains cannot.")

sec.append("<h3>6.2 Artifact quality as a moderator</h3>")
qn, qf = quality["no_floors"], quality["floors"]
rows = [[a["quality"], f"{a['n_ratings']:.0f}", ec(a), pv(a["p"]), ec(b), pv(b["p"]), a["note"] or ""] for a, b in zip(qn, qf)]
sec.append(table(["Quality measure", "Ratings", "Change in penalty per point of quality (95% CI)", "p", "With floors", "p", "Note"], rows, num=(1, 2, 3, 4, 5)))
signs = {(a["estimate"] > 0) for a in qn}
any_sig = [a for a in qn[1:] if a["p"] < 0.05]
p("The simplest measure of an artifact's quality is the mean of all its other ratings. Those ratings were given under the randomised labels, in unequal numbers per label, so the measure contains some of the effect it is then asked to moderate. The alternatives use ratings that carry no label (the unlabeled block), weight the two labels equally, or come from a different half of the raters than the ratings being modelled. "
  + ("The direction is the same under every definition" if len(signs) == 1 else "The direction is not consistent across definitions")
  + (", and " + ("none of the independent measures gives an interval that excludes zero" if not any_sig else f"{len(any_sig)} of the three independent measures has an interval that excludes zero") + ".")
  + (" On the floored selection: " + "; ".join(f"{b['quality'].split(' (')[0]} {ec(b)}" for b in qf[1:]) + ".")
  + " All of these measures are noisy averages of a few ratings, which biases a moderation slope towards zero, so a null here is weak evidence of no moderation. Whether better work is penalised more or less is not established by these data.")

sec.append("<h3>6.3 Detectability and actual provenance</h3>")
rows = [[NAMES[r["domain"]], int(r["n_ratings"]), pct(r["detectability"]), pct(r["share_judged_ai"])] for d in ORDER for r in reg_unl["no_floors"] if r["domain"] == d]
sec.append(table(["Domain", "Unlabeled ratings", "Guessed the maker correctly", "Judged AI-made"], rows, num=(1, 2, 3)))
pr = {r["artifacts"]: r for r in reg_prov["no_floors"]}
dk = [k for k in pr if k.startswith("difference")][0]
p(f"Actual provenance: the pooled penalty is {ec(pr['human-made'])} among human-made artifacts and {ec(pr['AI-made'])} among AI-made ones, a difference of {ec(pr[dk])} (p {pv(pr[dk]['p'])}). The penalty attaches to the label, not to what the artifact actually is.")

# 7 further
h2("further", "7. Further analysis")
sec.append("<h3>7.1 Opinion: first and second collection</h3>")
rows = []
for s in SELS:
    b = {r["batch"]: r for r in op_batch[s]}
    rows.append([SEL_NAME[s], f"{ec(b['first'], lo='lower.CL', hi='upper.CL')}, n {int(b['first']['n_sessions'])}", f"{ec(b['second'], lo='lower.CL', hi='upper.CL')}, n {int(b['second']['n_sessions'])}",
                 ec(b["second minus first"], lo="lower.CL", hi="upper.CL"), pv(b["second minus first"]["p.value"])])
sec.append(table(["Selection", "First collection (26 September)", "Second collection (1 October)", "Second minus first", "p"], rows, num=(4,)))
bf = {r["batch"]: r for r in op_batch["floors"]}
p(f"The second collection estimates a smaller penalty than the first; the two are statistically compatible (p {pv(bf['second minus first']['p.value'])} with floors), and the combined estimate is {ec(pen('floors', 'opinion'))} with floors and {ec(pen('no_floors', 'opinion'))} without.")
oa = {r["term"]: r for r in op_agree["no_floors"]}
p(f"Agreement with the argument's position matters far more than the label: an argument the rater strongly agrees with is rated {ec(oa['agreement, strongly agree minus strongly disagree'])} points above one they strongly disagree with, against {ec(oa['human label minus AI label'])} for the label. The penalty does not vary with agreement (change per step {ec(oa['change in penalty per agreement step'])}).")
sec.append("<h3>7.2 Pairwise differences between domains</h3>")
rows = [[" &minus; ".join(NAMES[x.replace("penalty", "").strip()] for x in r["contrast"].split(" - ")), ec(r), pv(r["p.value"]), pv(r["p_holm"])] for r in sorted(pairwise["no_floors"], key=lambda r: r["p.value"])]
sec.append(table(["Difference in penalty", "Estimate (95% CI)", "p", "p, Holm over ten pairs"], rows, num=(1, 2, 3)))
p("Exploratory. Painting stands apart from every other domain. The other four are not reliably distinguishable from one another pair by pair, which is the sense in which the domain effect is mostly a painting effect plus a gradient.")
sec.append("<h3>7.3 Self-reported AI use</h3>")
au = ai_use["no_floors"][0]
p(f"Across the four domains that asked ({int(au['n_raters'])} raters), the penalty changes by {ec(au)} points per step of the five-point frequency-of-use scale (p {pv(au['p'])}). AI use is a rater property and not randomised.")
sec.append("<h3>7.4 Human premium or AI discount?</h3>")
rows = []
for d in ORDER:
    x = {r["contrast"]: r for r in decomp["no_floors"] if r["domain"] == d}
    rows.append([NAMES[d], ec(x["human_premium"], lo="lower.CL", hi="upper.CL"), ec(x["ai_discount"], lo="lower.CL", hi="upper.CL"), ec(x["penalty"], lo="lower.CL", hi="upper.CL")])
sec.append(table(["Domain", "Human label minus unlabeled", "Unlabeled minus AI label", "Penalty"], rows, num=(1, 2, 3)))
p("The split uses the unlabeled rating as a baseline. That rating is always last, so the split depends on extrapolating the drift term one position beyond where it was fitted, and on the unlabeled screen asking a second question. The penalty itself does not depend on either. Treat the split as indicative only.")

# 8 methods
h2("methods", "8. Model and code")
m = {r["item"]: r["value"] for r in reg_model["no_floors"]}
p(f"Primary model, no floors: <code>{html.escape(str(m['fixed effects']))}</code> with random effects <code>{html.escape(str(m['random effects (spec)']))}</code>, fitted by REML in lme4; penalties are contrasts of estimated marginal means. "
  "Code: <code>analysis/timing_floors.R</code> (the floors), <code>analysis/analysis.R</code> (every table under <code>results/tables/</code>) and <code>analysis/build_report.py</code> (this page).")

def brand_asset(name):
    return (BRAND / name).read_text()


def font_face(family, file, weight, style="normal"):
    uri = "data:font/woff2;base64," + base64.b64encode((BRAND / file).read_bytes()).decode()
    return (f'@font-face{{font-family:"{family}";font-style:{style};font-weight:{weight};font-display:swap;src:url({uri}) format("woff2");'
            "unicode-range:U+0000-00FF,U+0131,U+0152-0153,U+02BB-02BC,U+02C6,U+02DA,U+02DC,U+0304,U+0308,U+0329,U+2000-206F,U+20AC,U+2122,U+2191,U+2193,U+2212,U+2215,U+FEFF,U+FFFD}")


def brand_mark(name, cls):
    """The mark, unchanged apart from dropping comments and title and hiding it from assistive tech (the lockup is labelled)."""
    svg = re.sub(r"<!--.*?-->|<title>.*?</title>", "", brand_asset(name), flags=re.S)
    return svg.replace('role="img" aria-label="Applied Discovery"', f'class="{cls}" aria-hidden="true" focusable="false"').strip()


# Brand tokens inlined as written, minus the web-font @import: the fonts are embedded below instead.
TOKENS = re.sub(r"@import\s+url\([^)]*\)\s*;", "", brand_asset("tokens.css"))
assert "@import" not in TOKENS
FONTS = "/* Archivo and Source Serif 4, Latin subsets, SIL Open Font License 1.1 (analysis/brand/OFL-*.txt) */\n" + "\n".join([
    font_face("Archivo", "archivo.woff2", "400 500"),
    font_face("Source Serif 4", "source-serif-4.woff2", 400),
    font_face("Source Serif 4", "source-serif-4-italic.woff2", 400, "italic")])
# Report roles mapped onto the brand tokens. Light: ink on paper. Dark: the brand's ink ground with paper text (the reversed
# mark's pairing); secondary text and hairlines in dark are paper mixed into ink, so no colour outside the palette is added.
CSS = """
:root{color-scheme:light;--surface:var(--ad-paper);--text:var(--ad-ink);--text2:var(--ad-muted);--line:var(--ad-rule);--series-1:var(--ad-ink);--series-2:var(--ad-carmine);
--zero:var(--ad-muted);--panel:color-mix(in srgb,var(--ad-rule) 30%,var(--ad-paper));--link:var(--ad-carmine);--link-hover:var(--ad-carmine-deep)}
@media (prefers-color-scheme: dark){:root{color-scheme:dark;--surface:var(--ad-ink);--text:var(--ad-paper);--text2:color-mix(in srgb,var(--ad-paper) 68%,var(--ad-ink));
--line:color-mix(in srgb,var(--ad-paper) 17%,var(--ad-ink));--series-1:var(--ad-paper);--series-2:color-mix(in srgb,var(--ad-carmine) 55%,var(--ad-paper));
--zero:color-mix(in srgb,var(--ad-paper) 50%,var(--ad-ink));--panel:color-mix(in srgb,var(--ad-paper) 5%,var(--ad-ink));--link:var(--ad-paper);--link-hover:var(--ad-paper)}}
body{background:var(--surface);color:var(--text);font:16px/1.55 var(--ad-font-sans);font-kerning:normal}
main{max-width:1020px;margin:0 auto;padding:28px 20px 40px}
p,ul.key,ol{font-family:var(--ad-font-serif);font-size:17px;line-height:1.65}p b,li b{font-family:var(--ad-font-sans);font-weight:var(--ad-weight-medium);font-size:.94em}
h1,h2,h3{font-family:var(--ad-font-sans);font-weight:var(--ad-weight-medium);letter-spacing:-0.01em;text-wrap:balance}
h1{font-size:34px;line-height:1.15;margin:0 0 8px}h2{font-size:23px;line-height:1.25;margin:48px 0 10px;padding-top:16px;border-top:1px solid var(--line)}
h3{font-size:17px;margin:30px 0 6px}p{margin:10px 0;max-width:72ch}.meta{font-family:var(--ad-font-sans);font-size:15px;color:var(--text2);margin:0 0 18px}
ul.key{padding-left:20px;max-width:76ch}ul.key li{margin:10px 0}ul.key li::marker{color:var(--ad-carmine)}ol li{margin:8px 0;max-width:72ch}
a{color:var(--link);text-decoration-color:var(--ad-carmine);text-underline-offset:2px}a:hover{color:var(--link-hover)}
.wrap{overflow-x:auto;margin:14px 0}table{border-collapse:collapse;font-size:14px;width:100%;font-variant-numeric:tabular-nums}
th,td{padding:7px 10px;border-bottom:1px solid var(--line);text-align:left;vertical-align:top}thead th{border-bottom:1px solid var(--text)}
th{font-weight:var(--ad-weight-medium);color:var(--text2);font-size:13px}b{font-weight:var(--ad-weight-medium)}td.n,th.n{text-align:right;white-space:nowrap}.sub{color:var(--text2);font-size:12.5px}
figure{margin:26px 0}.ft{font-weight:var(--ad-weight-medium);margin-bottom:8px}.cap{font-family:var(--ad-font-sans);color:var(--text2);font-size:13.5px;line-height:1.5;margin-top:6px}
figure svg{width:100%;height:auto;display:block}
svg text{fill:var(--text);font:12px var(--ad-font-sans);font-variant-numeric:tabular-nums}svg .tick,svg .axl{fill:var(--text2)}svg .axl{font-size:12px}svg .val{fill:var(--text2)}
svg .strong{font-weight:var(--ad-weight-medium)}svg .ax{stroke:var(--line)}svg .zero{stroke:var(--zero);stroke-width:1}svg .panel{fill:var(--panel);stroke:var(--line)}
code{font:13px ui-monospace,Menlo,Consolas,monospace;background:var(--panel);padding:1px 4px;border-radius:3px}
nav{font-size:13px;font-weight:var(--ad-weight-medium);letter-spacing:0.06em;text-transform:uppercase;margin:14px 0 0;padding:10px 0 0;border-top:1px solid var(--line);
display:flex;flex-wrap:wrap;gap:6px 20px}nav a{color:var(--text);text-decoration:none}nav a:hover{color:var(--link-hover);text-decoration:underline;text-decoration-color:var(--ad-carmine)}
.brand{padding-bottom:28px;margin-bottom:28px}.lockup{display:inline-flex;align-items:center;gap:0.607em;font-size:20px;color:var(--text);text-decoration:none}
.lockup svg{width:1.964em;height:auto;flex-shrink:0;display:block}.lockup .wm{display:flex;flex-direction:column;gap:0.238em;font-weight:var(--ad-weight-medium);line-height:1;letter-spacing:-0.01em}
.lockup .rule{height:max(1px,0.036em);background:currentColor}.mark-ink{display:none!important}
@media (prefers-color-scheme: dark){.mark-paper{display:none!important}.mark-ink{display:block!important}}
footer{max-width:1020px;margin:0 auto;padding:22px 20px 56px;border-top:1px solid var(--line);font-size:15px}
footer .wordmark{font-weight:var(--ad-weight-medium);letter-spacing:-0.01em;color:var(--text);text-decoration:none}footer .wordmark span{color:var(--ad-carmine)}
"""
NAV = [("summary", "Headlines"), ("data", "Data"), ("tests", "Tests"), ("robust", "Robustness"), ("checks", "Model checks"), ("explore", "Exploratory"), ("further", "Further analysis"), ("methods", "Model and code")]
page = f"""<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>The Provenance Penalty: results</title><style>{TOKENS}
{FONTS}
{CSS}</style></head><body><main>
<header class="brand"><a class="lockup" href="https://applied-discovery.com" aria-label="Applied Discovery">{brand_mark("mark.svg", "mark-paper")}{brand_mark("mark-reversed.svg", "mark-ink")}<span class="wm" aria-hidden="true"><span>Applied</span><span class="rule"></span><span>Discovery</span></span></a></header>
<h1>The Provenance Penalty: results</h1>
<p class="meta">Five domains, {n_sess['no_floors']:,} sessions, {n_rat['no_floors']:,} ratings. Ratings on a 1 to 10 quality scale.</p>
<nav>{"".join(f'<a href="#{i}">{t}</a>' for i, t in NAV)}</nav>
{"".join(sec)}
</main>
<footer><a class="wordmark" href="https://applied-discovery.com">Applied Discovery<span>.</span></a></footer>
</body></html>"""
(ROOT / "results" / "report.html").write_text(page)
print("wrote", ROOT / "results" / "report.html", f"({len(page) / 1024:.0f} KB)")
