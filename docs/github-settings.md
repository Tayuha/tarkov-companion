# Repository settings checklist

The code-side pieces are in place. These repository settings still need an
administrator in the GitHub UI; they cannot be changed from a workflow.

## Done in the repository

- Issue forms: `.github/ISSUE_TEMPLATE/`
- Pull-request template: `.github/pull_request_template.md`
- CI gates: `.github/workflows/ci.yml`
- Release workflow with least-privilege job permissions:
  `.github/workflows/release-linux.yml`
- Security policy and private reporting instructions: `SECURITY.md`
- Data-sync workflow: `.github/workflows/data-sync.yml`

## Manual administrator steps

- [ ] Protect `main`: require pull requests, require the `CI` checks
  (`Pipeline`, `App (Linux)`, `App (Windows)`, `Package (Linux)`), disallow force
  pushes and deletions.
- [ ] Set **Actions → General → Workflow permissions** to read-only by default;
  keep the release job's `contents: write` override.
- [ ] Enable Dependabot alerts and security updates.
- [ ] Enable secret scanning and push protection.
- [ ] Enable private vulnerability reporting (matches `SECURITY.md`).
- [ ] Create labels used by the roadmap and issue forms.
- [ ] Confirm tag protection for `v*` and who may publish releases.

Until these are set, the repository is usable but not hardened for outside
contributors.
