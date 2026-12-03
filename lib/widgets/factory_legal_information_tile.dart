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
      'The recipe catalog, search, favorites and settings work locally without an account. Optional Google sign-in and user-triggered Drive app-data backups can transfer favorite recipe IDs, language, unit preferences and a timestamp to Google Drive. TasteAI Plus may use RevenueCat and the store for entitlement checks when configured; there is no mandatory cloud AI model.',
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
      'Catalogo ricette, ricerca, preferiti e impostazioni funzionano localmente senza account. Accesso Google e backup Drive facoltativi possono trasferire a Google Drive gli ID dei preferiti, lingua, unità e data del backup, solo su richiesta. TasteAI Plus può usare RevenueCat e lo Store per verificare gli acquisti quando configurato; non è obbligatorio usare un modello IA cloud.',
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
      'El catálogo, búsqueda, favoritos y ajustes funcionan localmente sin cuenta. El acceso a Google y las copias Drive son opcionales y pueden transferir IDs de favoritos, idioma, unidades y fecha a Drive por solicitud del usuario. TasteAI Plus puede usar RevenueCat y la tienda para comprobar compras cuando esté configurado; no exige IA en la nube.',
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
      'Catalogue, recherche, favoris et réglages fonctionnent localement sans compte. Connexion Google et sauvegarde Drive facultatives peuvent transférer sur demande des IDs de favoris, langue, unités et horodatage vers Drive. TasteAI Plus peut utiliser RevenueCat et le Store pour les achats lorsqu’il est configuré ; pas d’IA cloud obligatoire.',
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
      'Catálogo, pesquisa, favoritos e configurações funcionam localmente sem conta. Login Google e backup Drive opcionais podem enviar, a pedido, IDs de favoritos, idioma, unidades e data do backup ao Drive. TasteAI Plus pode usar RevenueCat e a loja para confirmar compras quando configurado; não exige IA na nuvem.',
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
