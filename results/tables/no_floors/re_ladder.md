| model | random_effects | singular | convergence_messages | accepted | reml_deviance | sd_artifact_penalty_slope | sd_evaluator_penalty_slope | sd_residual | mean_penalty_SE |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| full | (1 + label | artifact) + (1 + label | evaluator) | TRUE | 1 | FALSE | 2.97e+04 |  |  | 1.73 | 0.125 |
| no_eval_slope | (1 + label | artifact) + (1 | evaluator) | TRUE | 1 | FALSE | 2.97e+04 |  |  | 1.74 | 0.125 |
| artifact_penalty_slope | (1 | artifact) + (0 + pen_c | artifact) + (1 | evaluator) | FALSE | 0 | TRUE | 2.97e+04 | 0.234 |  | 1.74 | 0.124 |
| intercepts_only | (1 | artifact) + (1 | evaluator) | FALSE | 0 | TRUE | 2.97e+04 |  |  | 1.74 | 0.118 |
| artifact_and_evaluator_penalty_slopes | (1 | artifact) + (0 + pen_c | artifact) + (1 | evaluator) + (0 + pen_c | evaluator) | FALSE | 0 | TRUE | 2.97e+04 | 0.232 | 0.32 | 1.73 | 0.125 |
