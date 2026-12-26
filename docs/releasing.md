# Releasing

Releases are automated with [release-please](https://github.com/googleapis/release-please-action); nobody tags or drafts a release by hand.

1. **Title pull requests as conventional commits**, such as `feat: per-model alerts` or `fix(menu): stale countdown`. They're squash-merged with that title, and a check enforces it. `feat` makes a minor release, `fix` and `perf` a patch, and a `!` (such as `feat!:`) a breaking one. While the version is below 1.0, breaking changes bump the minor version.
2. **Each merge to `main` updates a release pull request**, titled `chore: release x.y.z`, which bumps `VERSION` and adds the new section to `CHANGELOG.md`. Review and edit it like any other PR.
3. **Merging the release PR ships it.** The [Release workflow](../.github/workflows/release.yml) tags the commit, makes a draft release, tests that tag, builds a universal app with the same Xcode as CI, signs and notarizes it, attaches the zip and its SHA-256, and then publishes the release. A published release always has its app.

To attach a build to an existing tag again, for example after a failed run, run **Release** from the Actions tab and enter the tag.

## One-time setup

In the repository's settings:

- **Actions → General → Workflow permissions:** turn on *Allow GitHub Actions to create and approve pull requests*, so release-please can open its PR.
- **General → Pull Requests:** allow only squash merging, with the default commit message set to *Pull request title*.
- **Rules → Rulesets:** for `main`, require a pull request, require the *Build and test (macOS)*, *Core tests (Linux)*, *Lint scripts and workflows* and *Pull request title* checks, and block force pushes and deletion. For tags matching `v*`, restrict creation, updates and deletion to admins, so release tags never move. (Rulesets on private repositories may need GitHub Pro.)
- **General → Releases:** turn on *Immutable releases*, so a published release's tag and assets can't change.
- **Environments → `release`:** add the signing secrets below, and optionally yourself as a required reviewer, so only an approved release run can sign.
- **Secrets → Actions:** if `main` requires checks, add `RELEASE_PLEASE_TOKEN`, a fine-grained personal access token for this repository with *Contents* and *Pull requests* read and write. Pull requests opened with the default token don't start CI, so without it the release PR can't pass required checks.

## Signing and notarization

Signing needs an [Apple Developer Program](https://developer.apple.com/programs/) membership and these secrets in the `release` environment. Without them, releases are signed ad hoc, with a note saying so at the top of the release notes.

| Secret | What it is |
|---|---|
| `MACOS_CERTIFICATE` | A *Developer ID Application* certificate and its private key, exported from Keychain Access as a .p12, then `base64 -i cert.p12 \| pbcopy` |
| `MACOS_CERTIFICATE_PASSWORD` | The password you gave the .p12 |
| `NOTARY_KEY` | The contents of an App Store Connect API key (.p8), from **App Store Connect → Users and Access → Integrations**, with the Developer role |
| `NOTARY_KEY_ID` | That key's ID |
| `NOTARY_ISSUER_ID` | The issuer ID shown on the same page |
