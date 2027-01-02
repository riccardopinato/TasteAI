import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Offline technical disclosure. Not the legally approved Privacy Policy.
class FactoryLegalInformationTile extends StatelessWidget {
  const FactoryLegalInformationTile({super.key});

  static const String supportUrl =
      'https://github.com/riccardopinato/TasteAI/issues/new';

  static const Map<String, List<String>> _copy = <String, List<String>>{
    'en': <String>[
      'Privacy, data and support',
      'Review local data, optional Google backup and purchases.',
      'About your data',
      'The recipe catalog, search, favorites and settings work locally without an account. Google sign-in is optional. A user-triggered Drive app-data backup sends favorite recipe IDs, language, unit preferences, schema version and a timestamp to Google Drive. The app checks whether the Google session is still valid before continuing backup or restore operations and does not use results identified as belonging to a previous session. A request already sent to Drive may still complete, and local restore writes already started are not necessarily undone. Signing out does not by itself delete saved backups or revoke all Google permissions. TasteAI Plus may use RevenueCat and the store for entitlement checks when configured; there is no mandatory cloud AI model.',
      'Technical overview only — not the final legally reviewed Privacy Policy or Google Play Data safety statement. Account deletion and backup removal requirements remain under review.',
      'Get support',
      'GitHub Issues are public and might require a GitHub account. Do not share private recipes, backup contents, account identifiers or payment details.',
      'Copy support link',
      'Support link copied',
      'Close',
    ],
    'it': <String>[
      'Privacy, dati e assistenza',
      'Informazioni su dati locali, backup Google facoltativo e acquisti.',
      'Come sono usati i dati',
      'Catalogo ricette, ricerca, preferiti e impostazioni funzionano localmente senza account. L’accesso Google è facoltativo. Il backup Drive richiesto dall’utente invia gli ID delle ricette preferite, lingua, unità di misura, versione dello schema e data del backup a Google Drive. L’app verifica che la sessione Google sia ancora valida prima di proseguire backup o ripristino e non usa risultati riconosciuti come appartenenti alla sessione precedente. Una richiesta già inviata a Drive può essere completata dal servizio; le modifiche locali di un ripristino già avviato non vengono necessariamente annullate. Uscire dall’accesso non elimina da solo i backup salvati né revoca tutte le autorizzazioni Google. TasteAI Plus può usare RevenueCat e lo Store per verificare gli acquisti quando configurato; non è obbligatorio usare un modello IA cloud.',
      'Solo riepilogo tecnico — non informativa legale definitiva né dichiarazione Data safety di Google Play. Restano da verificare cancellazione account e rimozione backup.',
      'Assistenza',
      'Le segnalazioni GitHub sono pubbliche e potrebbero richiedere un account. Non condividere ricette private, backup, dati di account o pagamenti.',
      'Copia link assistenza',
      'Link assistenza copiato',
      'Chiudi',
    ],
    'es': <String>[
      'Privacidad, datos y ayuda',
      'Datos locales, copia de seguridad Google opcional y compras.',
      'Uso de los datos',
      'El catálogo, la búsqueda, los favoritos y los ajustes funcionan localmente sin cuenta. El acceso a Google es opcional. Una copia de los datos de la app en Drive solicitada por el usuario envía los IDs de recetas favoritas, idioma, unidades, versión del esquema y fecha de la copia a Google Drive. La app comprueba que la sesión de Google siga siendo válida antes de continuar la copia o restauración y no utiliza resultados identificados como pertenecientes a una sesión anterior. Una solicitud ya enviada a Drive puede completarse y las escrituras locales de una restauración ya iniciada no se deshacen necesariamente. Cerrar sesión no elimina por sí solo las copias guardadas ni revoca todos los permisos de Google. TasteAI Plus puede usar RevenueCat y la tienda para comprobar compras cuando esté configurado; no exige IA en la nube.',
      'Solo resumen técnico, no política de privacidad definitiva ni declaración Data safety. Se revisan aún la eliminación de cuentas y copias.',
      'Asistencia',
      'Las incidencias GitHub son públicas y pueden requerir una cuenta. No compartas copias, datos de cuenta o pagos.',
      'Copiar enlace de ayuda',
      'Enlace copiado',
      'Cerrar',
    ],
    'fr': <String>[
      'Confidentialité, données et aide',
      'Données locales, sauvegarde Google facultative et achats.',
      'Utilisation des données',
      'Catalogue, recherche, favoris et réglages fonctionnent localement sans compte. La connexion Google est facultative. Une sauvegarde des données de l’app dans Drive demandée par l’utilisateur transmet les identifiants des recettes favorites, la langue, les unités, la version du schéma et la date de sauvegarde à Google Drive. L’app vérifie que la session Google est toujours valide avant de poursuivre la sauvegarde ou la restauration et n’utilise pas les résultats identifiés comme appartenant à une session précédente. Une requête déjà envoyée à Drive peut aboutir ; les modifications locales d’une restauration déjà commencée ne sont pas nécessairement annulées. La déconnexion ne supprime pas à elle seule les sauvegardes ni ne révoque toutes les autorisations Google. TasteAI Plus peut utiliser RevenueCat et le Store pour les achats lorsqu’il est configuré ; pas d’IA cloud obligatoire.',
      'Résumé technique uniquement, ni politique juridique définitive ni déclaration Data safety. Suppression du compte et sauvegardes restent à vérifier.',
      'Assistance',
      'Les demandes GitHub sont publiques et peuvent nécessiter un compte. Ne partagez pas de sauvegardes ou données de paiement.',
      'Copier le lien d’assistance',
      'Lien copié',
      'Fermer',
    ],
    'pt': <String>[
      'Privacidade, dados e suporte',
      'Dados locais, backup Google opcional e compras.',
      'Uso dos dados',
      'Catálogo, pesquisa, favoritos e configurações funcionam localmente sem conta. O acesso Google é opcional. Uma cópia dos dados da app no Drive pedida pelo utilizador envia os IDs das receitas favoritas, idioma, unidades, versão do esquema e data da cópia ao Google Drive. A app verifica se a sessão Google ainda é válida antes de continuar a cópia ou o restauro e não utiliza resultados identificados como pertencentes a uma sessão anterior. Um pedido já enviado ao Drive pode ser concluído; as alterações locais de um restauro já iniciado não são necessariamente anuladas. Sair da conta não elimina por si só as cópias guardadas nem revoga todas as permissões Google. TasteAI Plus pode usar RevenueCat e a loja para confirmar compras quando configurado; não exige IA na nuvem.',
      'Apenas resumo técnico, não a Política de Privacidade legal final nem declaração Data safety. Exclusão de contas e backups ainda exigem verificação.',
      'Suporte',
      'GitHub Issues são públicos e podem exigir conta. Não compartilhe backups, dados da conta ou pagamentos.',
      'Copiar link de suporte',
      'Link copiado',
      'Fechar',
    ],
  };

  @override
  Widget build(BuildContext context) {
    final String language = Localizations.localeOf(context).languageCode;
    final List<String> copy = _copy[language] ?? _copy['en']!;
    return ListTile(
      leading: const Icon(Icons.policy_outlined),
      title: Text(copy[0]),
      subtitle: Text(copy[1]),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: () => showDialog<void>(
        context: context,
        builder: (BuildContext dialogContext) => AlertDialog(
          title: Text(copy[2]),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(copy[3]),
                const SizedBox(height: 12),
                Text(copy[4], style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 18),
                Text(copy[5], style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 6),
                Text(copy[6]),
                const SizedBox(height: 8),
                const SelectableText(supportUrl),
                TextButton.icon(
                  onPressed: () async {
                    await Clipboard.setData(
                      const ClipboardData(text: supportUrl),
                    );
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(copy[8])),
                      );
                    }
                  },
                  icon: const Icon(Icons.copy_outlined),
                  label: Text(copy[7]),
                ),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(copy[9]),
            ),
          ],
        ),
      ),
    );
  }
}
