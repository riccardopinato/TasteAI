# TasteAI — Play reviewer access and account deletion preparation (NOT VERIFIED)

Baseline: `main@3f9cd5d7abfe477f828396ae1dd99c4450b31923`. Technical staging guide for the account owner, **not** an active demo account or guarantee of approval.

## Publicly reviewable core (guest)
1. Open TasteAI without signing in (as described in README; physical validation still required).
2. Open the offline recipe catalog, search for ingredients, inspect a recipe and save a favorite.
3. Switch units/language. If an Internet-dependent feature fails or is unconfigured, it must not block guest browsing.

## Conditional Google Sign-In and private Drive backup
- If this capability ships, provide Play reviewers with a **dedicated disposable test account or alternative authorized method** supplied by the owner through Play Console App access, never in Git/PR.
- Reconcile production Android SHA-1/SHA-256 and OAuth client, consent screen, requested scopes, Google API verification, appDataFolder handling and real rollback.
- Verify sign-in, opt-out, account switching, revoked consent and cloud deletion. Confirm whether backups are tied to the user's Drive account and how the developer can or cannot delete them.

## Conditional Play Billing / RevenueCat Plus
- Provide reviewers a sandbox route or explicit functionality/access explanation without exposing purchases or provider keys.
- Verify offerings/products in Console, nonconsumable/subscription state, pending, restore, refunds/revocations, signed purchase validation, support and Data Safety before claiming paid functionality.

## Account deletion and privacy
- If an account is actually created inside the app, Google Play's account deletion requirements apply. Prepare accessible in-app deletion and external public URL. Verify exactly what is deleted locally vs remotely and any mandatory retention.
- If the user only authorizes optional Google OAuth without developer account creation, perform a legal/product review of the exact account relationship before declaring account deletion N/A; the Release Kit currently flags accounts=true.
- No URL is invented. Do not mark `account_deletion` PASS from this checklist. Policy wording requires developer contact, third parties, retention, EU/EEA rights, and owner validation.

## Data Safety attention points
- Google Sign-In, `appDataFolder`, purchases_flutter/RevenueCat SDK and local recipe preferences exist in declared scope; current `release-kit/PRIVACY_DATA_SAFETY_GAPS.md` lists unresolved SDK/network checks.
- Do not infer cloud AI from the app's name or local deterministic natural-language search.
- Use only synthetic recipe/favorite/user examples in screenshots; no personal account tokens, screenshots or addresses.

Before Play, associate all QA with the exact source SHA, merged manifest, signed AAB hash, Google OAuth fingerprints, test device and version.
