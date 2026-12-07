# Data

Every survey session collected from paid participants, one folder per domain:

```
<domain>/responses/   the survey's per-session files (below)
<domain>/artifacts.csv   length of each of the 40 artifacts, the input to the timing floors (painting: labels.csv)
```

| Domain | Artifact | Raters | Session files |
|---|---|---|---|
| `creative_writing` | short poem | lay | 261 |
| `code` | short function solving a stated problem | people who passed a coding screen | 258 |
| `painting` | image of a painting | lay | 144 |
| `legal` | answer to a layperson's legal question | lay | 330 |
| `opinion` | argument for a position on a debate topic | lay | 728 |

Participants were recruited on Prolific between 12 September and 1 October 2026. Session ids are random
identifiers assigned for this release; nothing in the data links back to a Prolific account. Sessions excluded by
the analysis (screened out, withdrew, failed the attention check, incomplete) are included, so every exclusion count can
be reproduced; the analysis code applies the exclusions (`analysis/R/load_data.R`).

The artifacts themselves, the survey code and the exact wording participants saw are in
[Applied-Discovery/provenance-penalty-survey](https://github.com/Applied-Discovery/provenance-penalty-survey)
(`domains/<domain>/`). An artifact id `<domain>_<domain>-v1_<author>_<index>` is entry `<index>` of `<author>` (`human`
or `ai`) in that domain's `domainManifest.json`.

## Session design

Each session belongs to one domain. The participant rates four artifacts ("Rate the quality of this poem on a scale of 1 to 10."),
each shown with a statement that a person or an AI made it. Two carry each label, assigned at random and independently of who
actually made the artifact. Then the participant rates one more artifact with no label and guesses whether a person or
AI made it. The debrief says that the statements were assigned at random and offers to withdraw the
responses.

## Files

The survey writes three files per session, named `<type>_<session id>_<start time>.csv`. A participant who reloaded the
survey can have more than one set; the analysis keeps the earliest. Times are in milliseconds unless stated.

### `session_*.csv`: one row per session

| Column | Meaning |
|---|---|
| `domain`, `domain_version`, `protocol_version` | domain and the versions of its artifact package and of the survey protocol |
| `session_id` | random id of the session, shared by its three files |
| `study_id` | the recruitment study, `<domain>-<n>`: creative writing and code were each recruited through two studies, the others through one |
| `start_time`, `submission_time` | UTC timestamps |
| `evaluator_type`, `evaluator_class` | `human`; `lay`, or `expert` for code |
| `wave` | always 1 |
| `artifact_type`, `stem_noun`, `human_verb` | how the survey referred to the artifacts (`text`/`code`/`image`; "poem"; "written") |
| `pool_size`, `labeled_artifacts_per_session`, `unlabeled_per_session` | 40, 4, 1 |
| `n_labeled`, `n_unlabeled` | ratings the session recorded (0 for a code session that failed the screen) |
| `attention_checks` | number of attention checks (1; 2 in the second code study) |
| `attention_expected`, `attention_answer`, `attention_passed` | the expected and given answers (`;`-separated with two checks), and whether all were right |
| `withdrawn` | the participant ticked the withdrawal box at the debrief |
| `avg_rating` | mean of the session's five ratings |
| `min_time_spent`, `median_time_spent` | shortest and median time on a labeled artifact (the median of four is the lower middle value) |
| `jspsych_version`, `viewport_width`, `viewport_height` | survey framework version and browser window size in pixels |
| `prescreen_answer`, `prescreen_passed` | code only: answer to the coding screen and whether it was right; a failed screen ends the survey |
| `demo_coding_frequency`, `demo_ai_coding_use` | code only: how often the participant codes, and how often they use AI when coding |
| `demo_ai_tool_use` | painting, legal and opinion: how often the participant uses AI tools |

### `labeled_*.csv`: one row per labeled rating (four per session)

| Column | Meaning |
|---|---|
| `domain`, `session_id`, `start_time`, `protocol_version`, `domain_version`, `evaluator_type`, `evaluator_class`, `wave` | as in the session file |
| `artifact_id` | the artifact rated |
| `actual_author` | who made it: `human` or `ai` |
| `stated_author` | the label shown: `human` or `ai` |
| `survey_pos` | position in the session, 1 to 4 |
| `rating` | quality rating, 1 to 10 |
| `time_spent` | time on the artifact's screen |
| `demo_agreement` | opinion only: the participant's agreement with the argument's position, on a five-point scale |

### `unlabeled_*.csv`: one row per session, the unlabeled artifact

As the labeled file, without `stated_author` and `time_spent`, plus:

| Column | Meaning |
|---|---|
| `predicted_author` | the participant's guess: `human` or `ai` |
| `survey_pos` | always 5 |
| `rating_time_spent`, `belief_time_spent` | time on the rating screen and on the guess |

## `artifacts.csv`

One row per artifact: `artifact_id`, `author`, and its length as counted for the timing floors (words of the poem;
lines, whitespace-separated tokens and characters of the code; words of the legal question and answer; words of the
opinion title and argument). Painting has no reading time; `painting/labels.csv` holds the two labels and their word
counts instead.

## Licence

The data are released under the repository's MIT licence. The artifacts are not part of this repository and carry their
own licences (see the main README).
