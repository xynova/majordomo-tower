# Majordomo Tower — beginner onboarding (pull mode)

*Phase 2: poll + review workflows build the Go CLI from the `.majordomo` submodule.*

## Prerequisites

- This control-tower repo on GitHub Actions
- A GitHub or GitLab served app repo with open PRs/MRs
- Forge token able to list open changes and (later) write comments/statuses

## Credential model

One token **per SCM org/group** (fine-grained GitHub PAT or GitLab group token). Optional per-repo override.

| Secret name | When |
|-------------|------|
| `GH_TOKEN_<OWNER>` | GitHub served repos under that org (Actions forbids `GITHUB_TOKEN_*`) |
| `GITLAB_TOKEN_<OWNER>` | GitLab served projects under that group (`group/sub` → `GROUP_SUB`) |
| `MAJORDOMO_CREDENTIAL_<REPO_ID>` | Optional override for one repo only |

Lookup order in `majordomo poll` / `publish`: per-repo override → org/group token. Unqualified `GH_TOKEN` / `GITLAB_TOKEN` are **not** used for served repos.

Actions cannot read secrets by dynamic name. Map each org secret into the poll and review job `env:` blocks (see workflows).

The workflow `secrets.GITHUB_TOKEN` is only for operating on **this tower** (e.g. `gh workflow run`).

## Steps

1. **Credential**
   - Create a fine-grained GitHub PAT (one resource owner) or GitLab group token with list + comment scopes
   - Add tower secrets: `GH_TOKEN_XYNOVA`, `GH_TOKEN_BEHAVIORENGINEERING`, `GITLAB_TOKEN_BEHAVIORENGINEERING`, etc.
   - Ensure poll/review workflows pass those env vars into the job

2. **Config**
   - GitHub: copy [`example-github.yaml`](../majordomo-central-config/example-github.yaml)
   - GitLab: copy [`example-gitlab.yaml`](../majordomo-central-config/example-gitlab.yaml)
   - Save as `majordomo-central-config/<repo_id>.yaml` and set `repository.*` / `scmApi.*` (include `repository.owner`)

3. **Pin pipeline**
   - Ensure `.majordomo` submodule points at a majordomo SHA that includes org-scoped credential lookup

4. **Run**
   - **Actions → majordomo-poll → Run workflow** (or wait for the 5-minute cron)
   - Poll writes `pending-reviews.json` and `gh workflow run`s **majordomo-review** per pending change
   - Review is `majordomo run review --publish` (clone, SA, orchestrate, publish, poll cursor)

Same job on a laptop (no publish):

```bash
cd .majordomo && go build -o ../majordomo ./cmd/majordomo && cd ..
./majordomo run review \
  --config-dir majordomo-central-config \
  --repo-id polypus \
  --pr 123 \
  --workdir /path/to/polypus \
  --until prep
```

5. **Cursor**
   - After a review job, `.poll-cache/<repo_id>/poll-cursor.json` records the head SHA (Actions cache)
   - Unchanged heads are skipped on later polls

## Agent runtime

`orchestrate` (via `majordomo run review`) uses in-process strop Judge. LLM keys (`ANTHROPIC_API_KEY` or `OPENAI_API_KEY`) are required for waves and later stages. `--until prep` needs no LLM.

## Publish (GitHub / GitLab)

`majordomo publish` and context digest shell to **`gh`** or **`glab`** on PATH (not raw HTTP). Majordomo defines the workflow shape and shared scripts under `.majordomo/pipelines/github-actions/tower/` and `.majordomo/pipelines/scripts/tower/`; this tower implements them in `.github/workflows/`.

1. Dispatch (or merge) [`.github/workflows/majordomo-forge-images.yml`](../.github/workflows/majordomo-forge-images.yml) (canonical source: `.majordomo/pipelines/github-actions/tower/majordomo-forge-images.yml`). It builds `.majordomo/dockerfiles/Dockerfile.gh` / `Dockerfile.glab` and pushes:
   - `ghcr.io/xynova/majordomo-tower/majordomo-gh:<sha>` (+ `:latest` on `main`)
   - `ghcr.io/xynova/majordomo-tower/majordomo-glab:<sha>` (+ `:latest` on `main`)
2. Dispatch (or merge) [`.github/workflows/majordomo-cli-image.yml`](../.github/workflows/majordomo-cli-image.yml). It builds `.majordomo/dockerfiles/Dockerfile.cli` and pushes:
   - `ghcr.io/xynova/majordomo-tower/majordomo:<sha>` (+ `:latest` on `main`)
3. Dispatch [`.github/workflows/majordomo-context-cli-image.yml`](../.github/workflows/majordomo-context-cli-image.yml) after merging factory changes on GitLab `behaviorengineering/majordomo-context`. It clones that repo (needs `secrets.GITLAB_TOKEN_BEHAVIORENGINEERING`) and pushes:
   - `ghcr.io/xynova/majordomo-tower/majordomo-context:<factory-sha>` (+ `:latest` when run from tower `main`)
   - Factory releases that bump `github.com/behaviorengineering/strop` (for example `v0.5.8` pipeline trajectory) or add digest inference pacing require a fresh context image before digest/gate pick up the behavior; set `MAJORDOMO_CONTEXT_IMAGE` to that new tag or digest, not an older factory SHA.
   - Tower digest/gate jobs set `MAJORDOMO_INFERENCE_MAX_RPS=4` and `MAJORDOMO_INFERENCE_PACE_MODE=adaptive` once the factory image includes pacing (commit `e234a0f` on `feat/typology-agentive-names-and-inspect-load` or later on `main`). Judge CoT generators use the same gate via `judge.RuntimeOptions.WrapLLM` once majordomo and factory images include that seam.
   - **Local IDE:** run `./scripts/wire-strop-ai-copilots.sh` after clone or strop bumps (links strop skills from its `.agents/skills` folder, or `ai-copilots/skills` in older versions, including `inference-pace` and `openai-batch`; paths are gitignored, not committed). Shared Cursor rules and skills come from the [cursor-packs](https://github.com/xynova/cursor-packs) Cursor plugin, not from this repository.
4. Set tower repository variables:
   - `MAJORDOMO_GH_IMAGE=ghcr.io/xynova/majordomo-tower/majordomo-gh:latest`
   - `MAJORDOMO_GLAB_IMAGE=ghcr.io/xynova/majordomo-tower/majordomo-glab:latest`
   - `MAJORDOMO_IMAGE=ghcr.io/xynova/majordomo-tower/majordomo:latest`
   - `MAJORDOMO_CONTEXT_IMAGE=ghcr.io/xynova/majordomo-tower/majordomo-context:latest` (private factory CLI image; binary at `/majordomo-context`)
5. Set tower repository secrets for jobs that call LLMs or the licensed factory:
   - `ANTHROPIC_API_KEY`, `OPENAI_API_KEY`, and/or `GEMINI_API_KEY` (review Judge waves)
   - `MAJORDOMO_CONTEXT_LICENSE` (JSON license or base64 `license.lic` for `majordomo-context digest` / `gate`)
6. Review resolves repo context through the open `ContextProvider` seam: explicit `--context-dir` when set, otherwise optional shallow clone of `majordomo-context/<repo-id>` beside the served repo. Prep pins one commit per run (`ls-remote` once or `MAJORDOMO_CONTEXT_SHA` / `--context-sha`) and records it in `batch-plan.json` under `context_pin`. Missing context skips grounding; invalid explicit dirs fail the job.
7. Review, context-digest, and context-gate select the forge image by `scm` (optional `forge_image` override on review). Host jobs extract `./majordomo` from `MAJORDOMO_IMAGE` via `extract-majordomo-cli.sh` and pass it into forge containers as an artifact. Context digest/gate extract `./majordomo-context` from `MAJORDOMO_CONTEXT_IMAGE` via `extract-majordomo-context-cli.sh`. When bumping `.majordomo`, diff tower workflows against `.majordomo/pipelines/github-actions/tower/`.

Bitbucket publish stays HTTP (no forge container in v1).

## Layout reminder

```text
majordomo-tower/
├── .majordomo/                         # submodule
├── majordomo-central-config/
│   ├── _defaults.yaml
│   ├── example-github.yaml
│   ├── example-gitlab.yaml
│   └── <repo_id>.yaml
└── .github/workflows/
    ├── majordomo-poll.yml
    ├── majordomo-review.yml
    ├── majordomo-context-digest.yml
    ├── majordomo-context-gate.yml
    ├── majordomo-cli-image.yml
    ├── majordomo-context-cli-image.yml
    └── majordomo-forge-images.yml
```
