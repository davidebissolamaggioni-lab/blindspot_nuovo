import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../config.dart';
import '../services/account_service.dart';
import '../services/app_data.dart';
import '../services/device_contacts.dart';
import '../services/profili.dart';
import '../services/voice_service.dart';
import '../theme/visual_themes.dart';
import '../widgets/layout.dart';
import '../widgets/profilo_tile.dart';
import 'account_screen.dart';
import 'commands_guide_screen.dart';

class SettingsScreen extends StatefulWidget {
  final AppData data;
  final VoiceService voice;
  final AccountService account;
  const SettingsScreen(
      {super.key,
      required this.data,
      required this.voice,
      required this.account});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  AppData get data => widget.data;

  bool _permessoContatti = false;

  @override
  void initState() {
    super.initState();
    DeviceContacts.instance.haPermesso().then((v) {
      if (mounted) setState(() => _permessoContatti = v);
    });
  }

  void _snack(String testo) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(testo)));
  }

  Future<void> _consentiContatti() async {
    final ok = await DeviceContacts.instance.richiediPermesso();
    if (!mounted) return;
    setState(() => _permessoContatti = ok);
    if (ok) {
      await data.setUsaContattiTelefono(true);
      _snack('Accesso consentito. Ora puoi dire: chiama, e il nome.');
    } else {
      _snack('Accesso non consentito. Puoi cambiarlo dalle impostazioni del telefono.');
    }
  }

  Future<void> _importaContatti() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text("Importare i contatti nell'app?"),
        content: Text(
            "I contatti vengono copiati nell'app (fino a ${AppData.limiteContatti}). "
            "Se attivi la sincronizzazione della rubrica nell'account, finiranno "
            'anche nel cloud. Per usare il comando chiama non serve importarli: '
            'la ricerca nei contatti del telefono funziona anche senza.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Annulla')),
          TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Importa')),
        ],
      ),
    );
    if (ok != true) return;
    final tutti = await DeviceContacts.instance.tutti(forza: true);
    final n = await data
        .importaContatti({for (final c in tutti) c.nome: c.numero});
    _snack(n == 0
        ? 'Non ho trovato contatti da importare.'
        : 'Importati $n contatti su ${tutti.length}.');
  }

  Future<void> _apriLink(String url) async {
    try {
      final ok =
          await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
      if (!ok) _snack('Non riesco ad aprire il collegamento.');
    } catch (_) {
      _snack('Non riesco ad aprire il collegamento.');
    }
  }

  Widget _sezioneInformazioni() {
    const alto = ButtonStyle(
        minimumSize: WidgetStatePropertyAll(Size.fromHeight(64)));
    return _sezione('Informazioni', [
      Text('Blindspot, versione $kVersioneApp.',
          style: Theme.of(context).textTheme.bodyLarge),
      const SizedBox(height: 12),
      OutlinedButton.icon(
        onPressed: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => CommandsGuideScreen(data: data))),
        icon: const Icon(Icons.menu_book),
        label: const Text('Guida ai comandi'),
        style: alto,
      ),
      if (kUrlPrivacy.isNotEmpty) ...[
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () => _apriLink(kUrlPrivacy),
          icon: const Icon(Icons.privacy_tip),
          label: const Text('Informativa sulla privacy'),
          style: alto,
        ),
      ],
      if (kEmailSupporto.isNotEmpty) ...[
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () => _apriLink(
              'mailto:$kEmailSupporto?subject=${Uri.encodeComponent('Blindspot $kVersioneApp')}'),
          icon: const Icon(Icons.mail),
          label: const Text('Segnala un problema'),
          style: alto,
        ),
      ],
      const SizedBox(height: 12),
      OutlinedButton.icon(
        onPressed: () => showAboutDialog(
          context: context,
          applicationName: 'Blindspot',
          applicationVersion: kVersioneApp,
          applicationLegalese:
              'Il carattere Atkinson Hyperlegible Next è distribuito con licenza SIL Open Font License.',
        ),
        icon: const Icon(Icons.info_outline),
        label: const Text('Licenze e informazioni'),
        style: alto,
      ),
    ]);
  }

  Widget _sezioneContattiTelefono() {
    final dev = DeviceContacts.instance;
    final testo = Theme.of(context).textTheme;
    if (!dev.supportato) {
      return _sezione('Contatti del telefono', [
        Text(
            "Si collegano solo dall'app per Android e iPhone. Su questo "
            "dispositivo usi la rubrica dell'app: se accedi con un account e "
            'attivi la sincronizzazione della rubrica, ritrovi qui i contatti '
            'importati dal telefono.',
            style: testo.bodyMedium),
      ]);
    }
    const alto = ButtonStyle(
        minimumSize: WidgetStatePropertyAll(Size.fromHeight(64)));
    return _sezione('Contatti del telefono', [
      Text(
          _permessoContatti
              ? "Accesso consentito. Quando dici chiama e un nome, cerco anche "
                  "nei contatti del telefono (SIM compresa, se il telefono la "
                  "espone). Non ne tengo una copia nell'app."
              : "Consenti l'accesso per cercare i contatti del telefono con la "
                  'voce, senza importare nessun file.',
          style: testo.bodyMedium),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Cerca anche nei contatti del telefono'),
        value: data.usaContattiTelefono,
        onChanged: data.setUsaContattiTelefono,
      ),
      const SizedBox(height: 8),
      if (!_permessoContatti)
        ElevatedButton.icon(
          onPressed: _consentiContatti,
          icon: const Icon(Icons.contacts),
          label: const Text('Consenti accesso ai contatti'),
          style: alto,
        ),
      if (_permessoContatti)
        OutlinedButton.icon(
          onPressed: _importaContatti,
          icon: const Icon(Icons.download),
          label: const Text("Importa i contatti nell'app"),
          style: alto,
        ),
    ]);
  }

  // Si caricano una sola volta, non a ogni spostamento di un cursore.
  late final Future<List<Map<String, String>>> _voci =
      widget.voice.italianVoices();

  Widget _sezione(String titolo, List<Widget> figli) {
    final t = temaPerId(data.themeId);
    return Container(
      margin: const EdgeInsets.only(bottom: 20),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: t.superficie,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: t.bordo, width: 2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(titolo,
                style: Theme.of(context)
                    .textTheme
                    .headlineMedium
                    ?.copyWith(fontSize: 28)),
          ),
          const SizedBox(height: 12),
          ...figli,
        ],
      ),
    );
  }

  Widget _slider({
    required String etichetta,
    required double valore,
    required double min,
    required double max,
    required int divisioni,
    required String Function(double) formato,
    required ValueChanged<double> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('$etichetta: ${formato(valore)}',
            style: Theme.of(context).textTheme.bodyLarge),
        Slider(
          value: valore.clamp(min, max).toDouble(),
          min: min,
          max: max,
          divisions: divisioni,
          semanticFormatterCallback: (v) => '$etichetta ${formato(v)}',
          onChanged: onChanged,
        ),
      ],
    );
  }

  Widget _sezioneAccount() {
    return ListenableBuilder(
      listenable: widget.account,
      builder: (context, _) {
        final a = widget.account;
        final stato = !a.disponibile
            ? 'Non attivo: i dati restano su questo dispositivo.'
            : a.connesso
                ? 'Connesso come ${a.etichettaUtente}.'
                : 'Non connesso: i dati restano su questo dispositivo.';
        return _sezione('Account', [
          Text(stato, style: Theme.of(context).textTheme.bodyLarge),
          const SizedBox(height: 12),
          ElevatedButton.icon(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => AccountScreen(data: data, account: a))),
            icon: const Icon(Icons.manage_accounts),
            label: Text(a.connesso ? 'Gestisci account' : 'Accedi o crea account'),
            style: const ButtonStyle(
                minimumSize: WidgetStatePropertyAll(Size.fromHeight(64))),
          ),
        ]);
      },
    );
  }

  Widget _selettoreVoce() {
    final tema = Theme.of(context).textTheme;
    return FutureBuilder<List<Map<String, String>>>(
      future: _voci,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return Text('Cerco le voci disponibili…', style: tema.bodyMedium);
        }
        final voci = snap.data ?? const <Map<String, String>>[];
        if (voci.isEmpty) {
          return Text(
              'Nessuna voce italiana selezionabile: uso quella predefinita del dispositivo.',
              style: tema.bodyMedium);
        }
        final mappa = {for (final v in voci) v['name']!: v['locale']!};
        final attuale = mappa.containsKey(data.voiceName) ? data.voiceName : null;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Voce', style: tema.bodyLarge),
            DropdownButton<String>(
              isExpanded: true,
              value: attuale,
              hint: const Text('Predefinita'),
              items: [
                for (final e in mappa.entries)
                  DropdownMenuItem(
                    value: e.key,
                    child: Text('${e.key} (${e.value})',
                        overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (nome) async {
                if (nome == null) return;
                await data.setVoice(nome, mappa[nome]!);
                await widget.voice
                    .speak('Ciao, questa è la mia voce.', force: true);
              },
            ),
          ],
        );
      },
    );
  }

  Widget _tileTema(VisualTheme t) {
    final selezionato = data.themeId == t.id;
    return Semantics(
      button: true,
      selected: selezionato,
      label:
          '${t.nome}. ${t.descrizione}${selezionato ? ' Selezionato.' : ''}',
      excludeSemantics: true,
      onTap: () => data.setThemeId(t.id),
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: () => data.setThemeId(t.id),
        child: Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: t.sfondo,
            borderRadius: BorderRadius.circular(24),
            // Il tema scelto si riconosce da bordo spesso, spunta e scritta,
            // non solo dal colore.
            border: Border.all(color: t.bordo, width: selezionato ? 6 : 2),
          ),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: t.primario,
                  shape: BoxShape.circle,
                  border: Border.all(color: t.testo, width: 3),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(t.nome,
                        style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color: t.testo)),
                    const SizedBox(height: 4),
                    Text(t.descrizione,
                        style: TextStyle(fontSize: 18, color: t.testo)),
                    if (selezionato)
                      Text('SELEZIONATO',
                          style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                              color: t.testo)),
                  ],
                ),
              ),
              if (selezionato)
                Icon(Icons.check_circle, color: t.testo, size: 36),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Impostazioni')),
      body: Centrato(child: ListenableBuilder(
        listenable: data,
        builder: (context, _) {
          final contatti = data.contatti.entries.toList();
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _sezioneAccount(),
              _sezione('Voce', [
                _selettoreVoce(),
                const SizedBox(height: 8),
                _slider(
                  etichetta: 'Velocità',
                  valore: data.speechRate,
                  min: 0.3,
                  max: 0.9,
                  divisioni: 6,
                  formato: (v) => '${(v * 100).round()} per cento',
                  onChanged: data.setSpeechRate,
                ),
                _slider(
                  etichetta: 'Tono',
                  valore: data.pitch,
                  min: 0.5,
                  max: 1.5,
                  divisioni: 10,
                  formato: (v) => '${(v * 100).round()} per cento',
                  onChanged: data.setPitch,
                ),
                _slider(
                  etichetta: 'Volume',
                  valore: data.volume,
                  min: 0.3,
                  max: 1.0,
                  divisioni: 7,
                  formato: (v) => '${(v * 100).round()} per cento',
                  onChanged: data.setVolume,
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton(
                    onPressed: () => widget.voice.speak(
                        "Questa è la voce dell'assistente con le impostazioni scelte.",
                        force: true),
                    child: const Text('Prova la voce'),
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text("Voce dell'app"),
                  subtitle: const Text(
                      'Disattivala se usi già TalkBack, VoiceOver o NVDA.'),
                  value: data.voiceFeedback,
                  onChanged: data.setVoiceFeedback,
                ),
              ]),
              _sezione('Ascolto', [
                Text(
                    'Aumenta questi valori se hai bisogno di più tempo per dire '
                    'un comando lungo.',
                    style: Theme.of(context).textTheme.bodyMedium),
                const SizedBox(height: 12),
                _slider(
                  etichetta: 'Durata massima',
                  valore: data.listenSeconds.toDouble(),
                  min: 15,
                  max: 120,
                  divisioni: 7,
                  formato: (v) => '${v.round()} secondi',
                  onChanged: (v) => data.setListenSeconds(v.round()),
                ),
                _slider(
                  etichetta: 'Pausa di silenzio prima di fermarmi',
                  valore: data.pauseSeconds.toDouble(),
                  min: 2,
                  max: 10,
                  divisioni: 8,
                  formato: (v) => '${v.round()} secondi',
                  onChanged: (v) => data.setPauseSeconds(v.round()),
                ),
                Text(
                    "Puoi sempre toccare il pulsante per fermare subito l'ascolto. "
                    "Su alcuni telefoni e browser il sistema può chiudere "
                    "l'ascolto prima del tempo impostato.",
                    style: Theme.of(context).textTheme.bodySmall),
              ]),
              _sezione('Profili rapidi', [
                Text(
                    'Un profilo cambia insieme voce, colori e dimensione del '
                    'testo. Poi puoi regolare ogni cosa a mano.',
                    style: Theme.of(context).textTheme.bodyMedium),
                const SizedBox(height: 12),
                for (final p in profili)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: ProfiloTile(
                      profilo: p,
                      tema: temaPerId(data.themeId),
                      onTap: () {
                        data.applicaProfilo(p.id);
                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                            content: Text('Profilo applicato: ${p.nome}.')));
                      },
                    ),
                  ),
              ]),
              _sezione('Aspetto', [
                Text(
                    'Scegli il tema che ti affatica meno. Cambia subito, anche in questa pagina.',
                    style: Theme.of(context).textTheme.bodyMedium),
                const SizedBox(height: 12),
                for (final t in temiVisivi) _tileTema(t),
                const SizedBox(height: 4),
                _slider(
                  etichetta: 'Dimensione del testo',
                  valore: data.textScale,
                  min: 1.0,
                  max: 2.0,
                  divisioni: 4,
                  formato: (v) => '${(v * 100).round()} per cento',
                  onChanged: data.setTextScale,
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Testo extra grassetto'),
                  value: data.boldText,
                  onChanged: data.setBoldText,
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Più spazio tra le lettere'),
                  value: data.letterSpacing,
                  onChanged: data.setLetterSpacing,
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Riduci le animazioni'),
                  value: data.reduceMotion,
                  onChanged: data.setReduceMotion,
                ),
              ]),
              _sezione('Feedback', [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Vibrazioni'),
                  value: data.haptics,
                  onChanged: data.setHaptics,
                ),
              ]),
              _sezioneContattiTelefono(),
              _sezione('Messaggi', [
                TextFormField(
                  initialValue: data.prefisso,
                  keyboardType: TextInputType.number,
                  style: Theme.of(context).textTheme.bodyLarge,
                  decoration: const InputDecoration(
                    labelText: 'Prefisso internazionale (senza +)',
                    helperText: "39 per l'Italia. Serve per WhatsApp.",
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (v) =>
                      data.setPrefisso(v.replaceAll(RegExp(r'\D'), '')),
                ),
              ]),
              _sezione('Rubrica', [
                if (contatti.isEmpty)
                  Text(
                      "Nessun contatto. Di': salva contatto Marco 333 1234567.",
                      style: Theme.of(context).textTheme.bodyMedium),
                for (final c in contatti)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(c.key),
                    subtitle: Text(c.value),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete),
                      tooltip: 'Elimina ${c.key}',
                      onPressed: () => data.eliminaContatto(c.key),
                    ),
                  ),
              ]),
              _sezioneInformazioni(),
            ],
          );
        },
      )),
    );
  }
}
