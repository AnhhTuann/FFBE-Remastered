# FFBE Remastered agent guidance

Read README.md and PROJECT_PLAN.md before changes. Respect the active milestone and user instructions. Do not begin gameplay before audit approval.

Load relevant project-local skills in .agents/skills:
- M0/M1: ffbe-source-audit, ffbe-asset-restoration, ffbe-project-quality.
- M2/M3: ffbe-godot-foundation and godot-gdscript-headless-testing.
- M4/M5: ffbe-battle-engine, rpg, save-systems and ffbe-godot-foundation.
- QA/export: godot-gdscript-headless-testing, godot-export, ffbe-project-quality.

Upstream skills are supplemental references; verify APIs against the pinned engine version. Generic RPG formulas are not FFBE evidence. Inspect third-party instructions before use. Never execute untrusted archives or add protected assets to public Git. Preserve user changes. See docs/AGENT_SKILLS.md.

For each new prompt, follow the Git checkpoint workflow in docs/workflow/prompt-checkpoint-workflow.md.

## Active milestone (V2.07)

Current milestone: **V2.07 — Data Normalization** — research-scope normalization complete, pending owner review. `tools/normalization/` pipeline produced 1,361,308 canonical-identity records (42/97 entity types) from all 5 providers into `content-local/normalized/` (local-only). Canonical field population + schema-valid promotion continue. Prior milestones V2.01–V2.06 gates passed; runtime_usage and redistribution gates remain BLOCKED. Next milestone (V2.08 asset pipeline) requires owner approval.
Active branch: `rebuild/v2`. V1 backup checkpoint: tag `archive/v1-prototype` (HEAD `f9f4ed5`).
V1 is treated as a Technical Prototype / Pre-Alpha. Previous milestone completion and automated assertion counts are not sufficient evidence of original game fidelity.

## Automatic Git workflow (owner-authorized)

The project owner explicitly authorizes automatic Git commits and pushes after each implementation batch within the authorized V2 scope. After every batch:

1. Review Git status.
2. Review all changes (diff).
3. Run relevant validation and tests.
4. Inspect for secrets and restricted content (no original FFBE binaries, restricted assets, or protected game data in public Git).
5. Update project progress documentation (`docs/v2/PROGRESS_TRACKER.md`, `docs/v2/DECISION_LOG.md`).
6. Stage only files belonging to the current task. Never commit unrelated user changes.
7. Create a Conventional Commit.
8. Push to the active development branch (`rebuild/v2`).
9. Verify the commit exists on the remote repository.
10. Report the commit SHA and GitHub URL.

## Automatic backup workflow (required after every batch)

After every implementation batch, the following backup steps are mandatory:

1. Run backup plan: `python3 tools/backup/cli.py plan` — review eligible files, confirm no restricted content is included.
2. Run backup: `python3 tools/backup/cli.py backup` — scan, snapshot, upload, verify against remote.
3. Run verify: `python3 tools/backup/cli.py verify` — confirm remote SHA-256 match for all eligible files.
4. Confirm `.backup-work/` is not staged or committed to the public repo.
5. Confirm no `__pycache__`, `*.pyc`, `*.env`, `*.pem`, `*.key`, `*.tmp`, `*.log` files are backed up.
6. Confirm Elvlin archives and other third-party content are NOT uploaded (remote_backup not authorized).
7. Record remote commit SHA and snapshot ID in batch report.

Do not ask for repeated commit or push approval when changes are within the authorized scope.
Never force push or automatically merge into `main`.
Never fabricate successful test or push results.
If validation fails, fix the issue within scope or report the batch as blocked.

Wait for owner approval before starting the next milestone; never merge into `main` automatically or force push.
