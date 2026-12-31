import 'package:flutter/material.dart';
import '../services/app_data.dart';
import '../theme/visual_themes.dart';
import '../widgets/layout.dart';

/// Elenco dei comandi vocali, con esempi da dire a voce.
class CommandsGuideScreen extends StatelessWidget {
  final AppData data;
  const CommandsGuideScreen({super.key, required this.data});

  static const List<(String, List<String>)> _gruppi = [
    ('Informazioni', ['Che ore sono', 'Che giorno è', 'Ripeti', 'Aiuto']),
    ('Chiamate e messaggi', [
      'Chiama Marco',
      'Chiama 333 1234567',
      'Manda un messaggio a Marco',
      'Scrivi a Marco su WhatsApp',
    ]),
    ('Rubrica', [
      'Salva contatto Marco 333 1234567',
      'Elenco contatti',
      'Elimina contatto Marco',
      'Collega i contatti del telefono',
      'Importa i miei contatti',
    ]),
    ('Mappe e testi', [
      'Naviga verso Piazza Duomo Milano',
      'Leggi testo copiato',
    ]),
    ('Routine', [
      'Crea flusso buongiorno',
      'Esegui flusso buongiorno',
      'Elenco flussi',
    ]),
    ('Timer e giochi', [
      'Timer di 5 minuti',
      'Quanto manca',
      'Annulla timer',
      'Lancia una moneta',
      'Tira un dado',
    ]),
    ('Aspetto e voce', [
      'Ingrandisci il testo',
      'Voce più lenta',
      'Alza il volume',
      'Tema daltonismo',
      'Apri impostazioni',
    ]),
    ('Account', ['Apri account', 'Sincronizza', 'Stato account']),
  ];

  @override
  Widget build(BuildContext context) {
    final t = temaPerId(data.themeId);
    final testo = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Guida ai comandi')),
      body: Centrato(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
                'Tocca il pulsante Parla e di\' una di queste frasi. '
                'Non serve dirle identiche: bastano le parole principali.',
                style: testo.bodyMedium),
            const SizedBox(height: 16),
            for (final g in _gruppi)
              Sezione(
                tema: t,
                titolo: g.$1,
                figli: [
                  for (final frase in g.$2)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Text(frase, style: testo.bodyLarge),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
