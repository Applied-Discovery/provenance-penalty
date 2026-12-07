| item | value |
| --- | --- |
| fixed effects | rating ~ label * domain + drift_c |
| random effects (spec) | artifact_penalty_slope: (1 | artifact) + (0 + pen_c | artifact) + (1 | evaluator) |
| n ratings | 5720 |
| n evaluators | 1144 |
| n artifacts | 200 |
| sd evaluator (Intercept) | 0.825 |
| sd artifact pen_c | 0.177 |
| sd artifact.1 (Intercept) | 0.843 |
| sd Residual | 1.696 |
