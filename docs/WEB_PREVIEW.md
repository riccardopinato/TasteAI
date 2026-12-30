# TasteAI Web Preview

Ordinary GitHub Actions pushes build the Flutter Web preview without publishing it. The existing public `gh-pages` branch changes only through a separately owner-authorized manual deployment of a reviewed `main` commit.

Stable target URL:

`https://riccardopinato.github.io/TasteAI/`

The workflow does not upload a generic Actions artifact. Its existing dedicated `gh-pages` force-update is reserved for manual deployment only; automatic build runs never execute it. No branch setting, existing public release or historical artifact is changed by the build-only path.

## Manual deployment (separate authorization)

Dispatch `TasteAI Web Preview` on `main` only after explicit owner authorization and the relevant source, CI and release gates. Enter the complete reviewed commit SHA as `expected_source_sha`; the workflow rejects a ref or checkout mismatch before build/publish. Do not dispatch merely to validate source.

## One-time GitHub Pages setting

If Pages is not already enabled:

1. Open repository **Settings -> Pages**.
2. Choose **Deploy from a branch**.
3. Select branch **gh-pages** and folder **/(root)**.
4. Save.

The Web Preview validates UI, navigation, catalog, search, Anti-Waste, favorites and settings. Store purchases and some account flows remain platform-specific.
