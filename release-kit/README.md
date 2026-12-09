# Factory Release Kit v1 — TasteAI

Stato: ADOTTATO COME INVENTARIO / NON STORE READY. Contratto centrale: https://github.com/riccardopinato/App-Factory-Core/tree/b2ccbf651e27dcd27055e1bde00853df1e972a10/release-kit/v1

Nessuna dichiarazione giuridica, runtime o Store è certificata dal solo manifest. Non vengono aggiunte dipendenze SDK, permessi, firme, cloud, modifiche del comportamento o accessi ai dati.

## Riferimenti specifici esistenti

- privacy_in_app: NON DISPONIBILE / da collegare (null)
- data_inventory: `release-kit/PRIVACY_DATA_SAFETY_GAPS.md`
- release_checklist: `docs/RELEASE_CHECKLIST.md`
- store_listing: NON DISPONIBILE / da collegare (null)
- Policy pubblica HTTPS: NON VERIFICATA (null)
- Canale supporto esterno verificato: NON VERIFICATO (null)

## Rischi e attività specifiche

- Google Sign-In opzionale e Drive appDataFolder: verificare se l'app consente creazione account ai sensi Play; per prudenza account_deletion resta applicabile e NOT_VERIFIED.
- Nessun URL pubblico valido della Privacy Policy, nessun accesso in-app certificato, nessun contatto privacy/supporto definitivo.
- Nessuna scheda Google Play completa, quindi il percorso store_listing è null.
- RevenueCat Plus e OAuth release richiedono configurazione reale, cancellazione/ripristino abbonamenti o acquisti e QA su Play.
- L'inventario nel file release-kit/PRIVACY_DATA_SAFETY_GAPS.md è una base di ricognizione, non una dichiarazione Data safety finale.

## CI e stato

`.github/workflows/flutter-ci.yml` esegue il validatore centrale SHA-pinned `b2ccbf651e27dcd27055e1bde00853df1e972a10`. Il controllo registra solo validità strutturale.
`--require-ready` deve fallire finché resta un gate applicabile NOT_VERIFIED/BLOCKED/FAIL.
AppLab, test Android/Flutter, QA su dispositivi fisici, Play Store e policy legali rimangono prove separate.

App main prima dell'adozione: `2e6cb127a081365efe565d5f0b8ad1435c2fe4ba`; non usare questo SHA come firma, artifact o validazione runtime.

## Google Play preparation — 09/12/2026

- [Conservative Play listing IT/EN](../docs/PLAY_LISTING_DRAFT.md)
- [Play reviewer + account deletion planning](../docs/PLAY_REVIEWER_AND_ACCOUNT_DELETION.md)

Nessun URL esterno fittizio, account demo, prodotto Plus o PASS dichiarato: restano da verificare OAuth, Google Drive, RevenueCat, Privacy HTTPS, cancellazione utenti e device QA.
