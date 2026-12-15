# Fyleon Forge (local workflows) - reference

Forge is Fyleon's own engine. It is NOT GitHub Actions and does not read `.github/workflows/`. GitHub workflows run on GitHub (repository menu > GitHub Actions). Forge runs on this device, inside one project folder.

## Files
`<project>/.fyleon/forge/workflows/*.forge.yml` (or `.forge.yaml`) - workflows. Created only when you save a template.
`.fyleon/forge/logs/` - one log per run (newest 20 kept). `.fyleon/forge/artifacts/` - outputs (backups, checksum lists). Other folders (`actions/`, `scripts/`, `config/`, `state/`, `cache/`) are reserved and are created only when a feature needs them.

## Schema `fyleon.forge/v1` (unknown keys are errors)
```yaml
schema: fyleon.forge/v1          # required
name: Project backup             # required
description: text
on: { manual: true }             # only manual runs exist; other triggers give a warning and are ignored
inputs:
  version: { type: string, default: 0.1.0, description: text, required: false }   # string | boolean | choice (options: [...]) | number
permissions: { workspace: read-write, network: deny, github: none }               # workspace: none | read | read-write (default read)
resources: { timeout_minutes: 10 }                                                  # 1 to 120
env: { MODE: check }
jobs:
  build:
    name: Build
    needs: [other]               # optional, no circles
    if: success()                # optional
    steps:
      - id: zip                  # optional; lets later steps use ${{ steps.zip.outputs.path }}
        name: Make the ZIP
        uses: fyleon/zip-create@v1   # exactly one of uses / run
        with: { output: "build/app-${{ inputs.version }}.zip" }
        if: always()             # optional
        continue-on-error: false
        timeout-minutes: 5
```
Expressions: `${{ inputs.x }}`, `${{ env.X }}`, `${{ steps.id.outputs.key }}`, `${{ workspace }}`. Conditions: `==`, `!=`, `!`, `&&`, `||`, `success()`, `failure()`, `always()`, `cancelled()`. Secrets (`${{ secrets.X }}`) are refused in this version.

## Ready-made steps (Fyleon Actions, local)
| Action | Writes | What it does |
|---|---|---|
| `fyleon/zip-create@v1` | yes | source, output (.zip), overwrite. Skips secrets, generated folders and Forge outputs; checks the ZIP by reading it again; atomic write |
| `fyleon/zip-validate@v1` | no | path. Reads the whole ZIP, refuses unsafe names |
| `fyleon/backup-local@v1` | yes | dated ZIP in `.fyleon/forge/artifacts/backups` (or `target`) |
| `fyleon/checksum@v1` | only with `output` | SHA-256 list of files, overall digest |
| `fyleon/validate-json@v1` | no | finds broken JSON files |
| `fyleon/file-copy@v1` | yes | copies one file inside the project, never a secret file, never overwrites unless `overwrite: "true"` |
Rules for every action: works only inside the project folder (`..`, absolute paths refused), never packs `.env`, `*.jks`, `*.pem`, `*.p12`, `*.key`, `key.properties`, `node_modules`, `build`, `.git`; writing needs `workspace: read-write` (checked when the file is opened AND before each step).

## Fyleon Actions that use GitHub (steps are labelled GITHUB)
They need `permissions: { github: read | write }` (write also allows read), a connected GitHub account, and for the ones that change GitHub the confirmation from the Run dialog (it lists every GitHub step and repository first). If GitHub is not connected only these steps fail (add `continue-on-error: true` to carry on); local steps keep working.
| Action | Level | What it does |
|---|---|---|
| `fyleon/github-backup@v1` | write | repo, branch (default `fyleon-backup/<project>`), source, message: ONE commit with new / changed files; secrets and generated folders skipped; nothing deleted on GitHub; stops if the branch changed meanwhile |
| `fyleon/github-trigger-workflow@v1` | write | repo, workflow (file name or name), ref, `input_<name>`: starts a GitHub Actions workflow with a manual trigger. Outputs `run_id`, `url` |
| `fyleon/github-run-result@v1` | read | repo, run_id, wait (default true), timeout_minutes (default 20), poll_seconds, fail_on_failure (default true). Outputs `status`, `conclusion`, `url` |
| `fyleon/github-download-artifact@v1` | read + writes a local file | repo, run_id, name, output, overwrite (needs `workspace: read-write`) |
| `fyleon/github-repo-status@v1` | read | repo: default branch, head, latest run |
| `fyleon/github-create-release@v1` | write | repo, tag, target, name, notes, draft (default true), asset (a file in the project) |
| `fyleon/github-create-issue@v1` | write | repo, title, body |
Not built: create pull request, release asset download, sync / restore from GitHub, user-made actions. The step time limit also limits waiting: for a build set `resources: { timeout_minutes: 45 }` (the template does). Two templates use these steps: "Backup to GitHub" and "Build the Android app on GitHub".

## Shell steps (`run:`)
Only on Windows / macOS / Linux. On Android and iOS the step fails with a plain message. A confirmation dialog lists every command before a run.

## Limits and honesty
- No general network access and no secrets inside Forge steps yet (`network: allow` gives a warning). GitHub is available only through the GitHub actions above.
- A step that is already running cannot be killed inside the app; cancel works between steps (shell commands are killed).
- One workflow at a time per screen; nothing runs in the background and nothing runs by itself.
- User-made actions, scheduled runs, retries and GitHub-connected actions are later work.
