# The Provenance Penalty

How much do people mark down the same work when they are told an AI made it, and does that depend on the kind of work?

Earlier studies established that the penalty exists, almost entirely in creative writing. This project measures it with
one fixed survey protocol across five domains: poems, code, paintings, answers to legal questions, and opinion
arguments. This repository holds all the data collected and all the analysis code. Funded by the Cosmos Institute.

## Results

1,427 participants and 7,135 ratings in the analysis. The penalty is the rating under a "made by a person" label minus
the rating under a "made by AI" label, for the same work, on a 1 to 10 quality scale (95% intervals):

| Domain | Raters | Penalty | With timing floors |
|---|---|---|---|
| Painting | lay | 1.15 (0.84 to 1.47) | 1.16 (0.85 to 1.47) |
| Creative writing | lay | 0.46 (0.21 to 0.71) | 0.51 (0.24 to 0.77) |
| Opinion | lay | 0.28 (0.13 to 0.44) | 0.24 (0.08 to 0.40) |
| Legal | lay | 0.20 (−0.02 to 0.43) | 0.27 (0.03 to 0.50) |
| Code | coders | 0.11 (−0.16 to 0.38) | 0.14 (−0.16 to 0.44) |

- **The creative-writing penalty matches prior work** (one-sided p 0.0002; Raj, Berg and Seamans 2026 report 0.53,
  0.45 to 0.60, on this scale).
- **The penalty depends on the domain.** The five penalties are not equal (chi-square 31.1 on 4 df, p < 0.0001). The arts
  (painting and creative writing) exceed the other domains by 0.61 (0.37 to 0.84). Code is below the others by 0.42
  (0.12 to 0.71) and is not distinguishable from zero; it is also the only domain rated by people with the matching
  skill, so these data cannot separate the domain from the raters.
- **The penalty attaches to the label, not to the work.** It is the same for human-made and AI-made artifacts
  (difference 0.01, −0.19 to 0.21), and unlabeled, participants guessed the maker barely better than chance (50% to 64%
  correct by domain).
- **The results hold across model specifications**, with and without the timing floors. A relation to how much AI is
  used in the matching occupation cannot be assessed with four scored domains.

The full results, with every robustness check, are in the
[report](https://applied-discovery.github.io/provenance-penalty/) ([results/report.html](results/report.html)).

## Design

For each domain we collected 20 human-made artifacts from sources dated before 2021, so they predate generative AI,
and made 20 AI counterparts, each similar in topic and form to one human artifact. Each participant, recruited on
Prolific, rated five artifacts from one domain:

1. Four artifacts, each shown with a statement that a person or an AI made it. Two of each, assigned at random and
   independently of who actually made the artifact.
2. One artifact with no statement, then a guess at whether a person or AI made it.

The debrief told participants that the statements were random. Comparing ratings of the same artifacts under the two
labels isolates the effect of the label; the unlabeled rating measures how detectable AI work is.

| Domain | Human artifacts | Raters |
|---|---|---|
| Creative writing | short poems from Project Gutenberg (public domain) | lay |
| Code | short functions from MIT-licensed GitHub repositories, 2016 to 2020 | passed a coding screen |
| Painting | paintings from the Cleveland Museum of Art Open Access collection (CC0) | lay |
| Legal | answers from Law Stack Exchange (CC BY-SA) | lay |
| Opinion | debate arguments from the args.me corpus (CC BY 4.0) | lay |

The artifacts, their credits and the survey code are in
[Applied-Discovery/provenance-penalty-survey](https://github.com/Applied-Discovery/provenance-penalty-survey).

## Analysis

A linear mixed model of the rating on label × domain and a linear drift in position, with random intercepts for rater
and artifact and a random penalty slope per artifact; penalties are contrasts of estimated marginal means. Sessions are
excluded if the participant failed the coding screen (code), withdrew at the debrief, left the survey incomplete or
failed the attention check; a participant who reloaded the survey counts only with their first attempt. The timing
floors additionally exclude sessions that moved faster than a reading-speed rule allows (`analysis/timing_floors.R`);
because time spent can respond to the label, the analysis without them is primary and both are reported.

## Repository

```
data/                  survey responses, one folder per domain, and artifact lengths (data/README.md)
analysis/
  R/model.R            the mixed model, penalty contrasts and cross-domain tests
  R/load_data.R        reads the response files and applies the session exclusions
  R/tables.R           the standard tables for one selection of sessions
  timing_floors.R      the timing floors of each domain, from artifact lengths
  analysis.R           the full analysis: every table in results/tables/
  build_report.py      results/report.html from the tables
results/
  report.html          the results
  tables/              every table, as CSV and Markdown: no_floors/ and floors/ (one per selection), and the
                       tables comparing them
  session_info.txt     R and package versions behind the tables
run_all.sh             rebuilds results/ from data/
```

## Reproducing

R 4.4 with `lme4`, `lmerTest`, `pbkrtest`, `emmeans`, `glmmTMB` and `ordinal`, and Python 3 (standard library only):

```sh
./run_all.sh           # about 15 minutes
```

Estimates from the linear models reproduce to within optimiser tolerance. Two results are sensitive to the
environment: the ordinal model (a robustness row) moves by up to a few percent with package versions, and the
split-half quality measure depends on the random split. `results/session_info.txt` lists the versions used.

## Licence

Code and data: MIT ([LICENSE](LICENSE)). The artifacts, in the survey repository, keep their own licences.
