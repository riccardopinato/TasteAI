# Release Kit Phase 2 — Privacy/data and support access

The existing Profile screen now includes the lightweight Flutter `FactoryLegalInformationTile` in its normal card layout. A localized offline dialog covers local recipes, optional Google Drive app-data backup and RevenueCat purchase verification, with no claims that login, billing or backups are production-ready.

- Language coverage: en/it/es/fr/pt.
- Public GitHub Issues support route is shown as copyable selectable text, with visible warning about public disclosure and sign-in; no third-party package added.
- No hosted privacy URL is fabricated; this is a **technical overview, not an approved Privacy Policy**.
- Optional account deletion and Drive backup removal remain unresolved; no app account or Play gate is declared PASS.
- Existing profile sign-in, sync, theme, subscriptions and navigation remain unchanged.
- Core staging portal: `App-Factory-Core@fe758b99afff39cf3c26c52a372c06d539fb254d`.
