# CE3/policies/jenkinsfile_policy.rego
#
# These rules are evaluated by Conftest against the pipeline.json map.
# Any deny rule that fires will halt the pipeline in the Policy Check stage.

package main

# ── Rule 1: agent any is forbidden ──────────────────────────────────────────
# Using 'agent any' grants the pipeline access to any available Jenkins node
# without restriction, violating the least-privilege principle.
deny[msg] {
    input.pipeline.agent == "any"
    msg := "POLICY VIOLATION: 'agent any' is not allowed. Specify a restricted agent."
}

# ── Rule 2: no hardcoded secrets flag ───────────────────────────────────────
deny[msg] {
    input.pipeline.hardcodedSecrets == true
    msg := "POLICY VIOLATION: Hardcoded secrets detected. Use Jenkins credentials store."
}

# ── Rule 3: Gitleaks stage must be present ──────────────────────────────────
deny[msg] {
    stages := [s | s := input.pipeline.stages[_].name]
    not any_contains(stages, "Gitleaks")
    msg := "POLICY VIOLATION: A 'Gitleaks' stage is required in the pipeline."
}

# ── Rule 4: SAST stage must be present ──────────────────────────────────────
deny[msg] {
    stages := [s | s := input.pipeline.stages[_].name]
    not any_contains(stages, "SAST")
    msg := "POLICY VIOLATION: A 'SAST' stage is required in the pipeline."
}

# ── Rule 5: SCA stage must be present ───────────────────────────────────────
deny[msg] {
    stages := [s | s := input.pipeline.stages[_].name]
    not any_contains(stages, "SCA")
    msg := "POLICY VIOLATION: An 'SCA' stage is required in the pipeline."
}

# ── Rule 6: Quality Gate stage must be present ──────────────────────────────
deny[msg] {
    stages := [s | s := input.pipeline.stages[_].name]
    not any_contains(stages, "Quality Gate")
    msg := "POLICY VIOLATION: A 'Quality Gate' stage is required in the pipeline."
}

# ── Helper ──────────────────────────────────────────────────────────────────
any_contains(arr, substr) {
    contains(arr[_], substr)
}