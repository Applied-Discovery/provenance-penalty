| model | random_effects | singular | convergence_messages | accepted | reml_deviance | sd_artifact_penalty_slope | sd_evaluator_penalty_slope | sd_residual | mean_penalty_SE |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| full | (1 + label | artifact) + (1 + label | evaluator) | TRUE | 1 | FALSE | 2.36e+04 |  |  | 1.68 | 0.133 |
| no_eval_slope | (1 + label | artifact) + (1 | evaluator) | TRUE | 1 | FALSE | 2.36e+04 |  |  |  1.7 | 0.13 |
| artifact_penalty_slope | (1 | artifact) + (0 + pen_c | artifact) + (1 | evaluator) | FALSE | 0 | TRUE | 2.36e+04 | 0.177 |  |  1.7 | 0.13 |
| intercepts_only | (1 | artifact) + (1 | evaluator) | FALSE | 0 | TRUE | 2.36e+04 |  |  |  1.7 | 0.127 |
| artifact_and_evaluator_penalty_slopes | (1 | artifact) + (0 + pen_c | artifact) + (1 | evaluator) + (0 + pen_c | evaluator) | FALSE | 0 | TRUE | 2.36e+04 | 0.169 | 0.414 | 1.68 | 0.132 |
