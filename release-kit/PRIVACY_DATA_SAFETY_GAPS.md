# TasteAI — inventario privacy/Data safety (bozza di audit, non dichiarazione Play)

Fonte descrittiva esistente: `docs/PRIVACY_ARCHITECTURE.md`; scope di release: `docs/RELEASE_CHECKLIST.md`.
La reale raccolta e condivisione va ricontrollata su SDK, rete e AAB finali; nessun PASS da questo documento.

| Area | Dato/SDK descritto nel repository | Verifica mancante |
|---|---|---|
| Ricette, preferenze, preferiti, indice locale | Local-first e offline | Analisi runtime retention, cancellazione e eventuale backup OS |
| Google OAuth opzionale | Accesso Google solo su scelta utente | Identità reale, scope dichiarato e trattamento account |
| Google Drive appDataFolder | Backup esplicito di ID preferiti, unità, lingua e timestamp | Provider OAuth, sicurezza, eliminazione dati remoti e restore reale |
| RevenueCat Plus | Entitlement Premium, SDK mobile | Dati raccolti/condivisi da SDK e acquisti reali |
| Cloud AI | Non previsto dal core v1.0; modello Needle opzionale non incorporato | Assicurare che la build prod non aggiunga provider/telemetria |
| Pubblicità | Non rilevata nei documenti attuali | Verificare SDK transitivi dell'AAB |
| Informativa/contatti/Store listing | Non pubblicati/certificati | Creare elementi effettivi e link verificabili |

**GATE:** NOT_VERIFIED finché non viene attestata la corrispondenza tra build finale, SDK, privacy policy e dichiarazioni Google Play. Non interpretare "offline-first" come prova di assenza di dati personali.
