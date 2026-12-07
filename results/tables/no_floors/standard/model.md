| item | value |
| --- | --- |
| fixed effects | rating ~ label * domain + drift_c |
| random effects (spec) | artifact_penalty_slope: (1 | artifact) + (0 + pen_c | artifact) + (1 | evaluator) |
| n ratings | 7135 |
| n evaluators | 1427 |
| n artifacts | 200 |
| sd evaluator (Intercept) | 0.865 |
| sd artifact pen_c | 0.234 |
| sd artifact.1 (Intercept) | 0.812 |
| sd Residual | 1.739 |
