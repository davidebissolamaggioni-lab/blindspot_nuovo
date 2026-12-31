import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../theme/visual_themes.dart';
import 'account_service.dart';
import 'app_data.dart';
import 'device_contacts.dart';
import 'voice_service.dart';

enum AppRoute { settings, flows, account }

/// Risultato di un comando: cosa dire all'utente e se è andato a buon fine.
class CommandResult {
  final bool success;
  final String reply;
  final AppRoute? route;
  const CommandResult(this.success, this.reply, {this.route});
}

/// Esito della ricerca di un contatto: nome e numero, oppure un errore da dire.
class _Risolto {
  final String? nome;
  final String? numero;
  final String? errore;
  const _Risolto({this.nome, this.numero, this.errore});
}

/// Interpreta il testo detto dall'utente e lancia l'azione corrispondente.
/// Il parser è basato su parole chiave; in futuro lo sostituiremo con un LLM.
class CommandService {
  final AppData data;
  final VoiceService voice;
  final AccountService? account;
  CommandService(this.data, this.voice, {this.account});

  /// La schermata principale lo usa per mostrare avvisi spontanei (timer).
  void Function(String messaggio)? onAvviso;
  Timer? _timer;
  DateTime? _timerFine;

  static const String _aiuto =
      "Puoi dire: che ore sono. Chiama Marco. Manda un messaggio a Marco. "
      "Salva contatto Marco seguito dal numero. Naviga verso un indirizzo. "
      "Leggi testo copiato. Crea flusso seguito da un nome. "
      "Esegui flusso seguito dal nome. Ingrandisci il testo. Voce più lenta. "
      "Cambia tema. Apri account. Sincronizza. Apri impostazioni. Ripeti. "
      "Annulla, per interrompere un messaggio o un flusso. "
      "Collega i contatti del telefono. Timer di cinque minuti. "
      "Lancia una moneta. Alza il volume.";

  Future<CommandResult> execute(String raw, {bool dentroFlusso = false}) async {
    final testo = _normalizza(raw);

    // --- Aiuto ---
    if (testo.contains('aiuto') ||
        testo.contains('cosa posso dire') ||
        testo.contains('cosa sai fare') ||
        testo == 'comandi') {
      return const CommandResult(true, _aiuto);
    }

    // --- Ora e data ---
    if (testo.contains('che ore') ||
        testo.contains('che ora') ||
        testo.contains('dimmi l ora') ||
        testo == 'ora' ||
        testo == 'l ora') {
      final n = DateTime.now();
      return CommandResult(true, 'Sono le ${n.hour} e ${_minuti(n.minute)}.');
    }
    if (testo.contains('che giorno') ||
        testo.contains('che data') ||
        testo.contains('data di oggi')) {
      return CommandResult(true, _dataOggi());
    }

    // --- Account e sincronizzazione ---
    if (testo.contains('account') ||
        testo.contains('sincronizza') ||
        testo.contains('disconnetti')) {
      final vuoleUscire = testo.contains('esci') || testo.contains('disconnetti');
      final vuoleSync = testo.contains('sincronizza');
      final vuoleStato =
          testo.contains('stato') || testo.contains('sono connesso');
      if (!vuoleUscire && !vuoleSync && !vuoleStato) {
        return const CommandResult(true, "Apro l'account.",
            route: AppRoute.account);
      }
      final acc = account;
      if (acc == null || !acc.disponibile) {
        return const CommandResult(false,
            "L'account non è attivo in questa versione. I dati restano su questo dispositivo.");
      }
      if (vuoleUscire) {
        if (!acc.connesso) {
          return const CommandResult(true, 'Non sei connesso a nessun account.');
        }
        final err = await acc.esci();
        return err == null
            ? const CommandResult(true,
                'Ti ho disconnesso. I tuoi dati restano su questo dispositivo.')
            : CommandResult(false, err);
      }
      if (vuoleSync) {
        if (!acc.connesso) {
          return const CommandResult(
              false, "Non sei connesso. Di' apri account per accedere.");
        }
        final err = await acc.sincronizzaOra();
        return err == null
            ? const CommandResult(true, 'Sincronizzazione completata.')
            : CommandResult(false, err);
      }
      return CommandResult(
          true,
          acc.connesso
              ? 'Sei connesso come ${acc.etichettaUtente}.'
              : 'Non sei connesso. I dati sono solo su questo dispositivo.');
    }

    // --- Saluti ---
    if (RegExp(r'^(ciao|salve|buongiorno|buonasera|buonanotte)\b')
        .hasMatch(testo)) {
      final h = DateTime.now().hour;
      final saluto = h < 5
          ? 'Buonanotte'
          : h < 13
              ? 'Buongiorno'
              : h < 18
                  ? 'Buon pomeriggio'
                  : 'Buonasera';
      return CommandResult(true,
          "$saluto! Come posso aiutarti? Di' aiuto per sentire cosa so fare.");
    }
    if (testo.startsWith('grazie')) {
      return const CommandResult(true, 'Prego! Sono qui quando vuoi.');
    }

    // --- Timer ---
    if (testo.contains('timer') || testo.contains('quanto manca')) {
      return _timerComando(testo);
    }

    // --- Giochi ---
    final lancia = testo.contains('lancia') || testo.contains('tira');
    if (testo.contains('testa o croce') ||
        (lancia && testo.contains('moneta'))) {
      return CommandResult(
          true, Random().nextBool() ? 'È uscita testa.' : 'È uscita croce.');
    }
    if (lancia && testo.contains('dado')) {
      return CommandResult(
          true, 'Ho tirato il dado: è uscito ${Random().nextInt(6) + 1}.');
    }

    // --- Volume della voce dell'app ---
    if (testo.contains('volume') &&
        (testo.contains('alza') ||
            testo.contains('aumenta') ||
            testo.contains('abbassa') ||
            testo.contains('diminuisci'))) {
      final su = testo.contains('alza') || testo.contains('aumenta');
      final v = (data.volume + (su ? 0.2 : -0.2)).clamp(0.3, 1.0).toDouble();
      await data.setVolume(v);
      return CommandResult(true, su ? 'Volume alzato.' : 'Volume abbassato.');
    }

    // --- Aspetto e voce a comando vocale ---
    if (testo.contains('testo') && testo.contains('ingrandisci')) {
      final v = (data.textScale + 0.25).clamp(1.0, 2.0).toDouble();
      await data.setTextScale(v);
      return CommandResult(true, 'Testo al ${(v * 100).round()} per cento.');
    }
    if (testo.contains('testo') &&
        (testo.contains('riduci') || testo.contains('rimpicciolisci'))) {
      final v = (data.textScale - 0.25).clamp(1.0, 2.0).toDouble();
      await data.setTextScale(v);
      return CommandResult(true, 'Testo al ${(v * 100).round()} per cento.');
    }
    if (testo.contains('più lent')) {
      final v = (data.speechRate - 0.1).clamp(0.3, 0.9).toDouble();
      await data.setSpeechRate(v);
      return const CommandResult(true, 'Parlo più lentamente.');
    }
    if (testo.contains('più veloc')) {
      final v = (data.speechRate + 0.1).clamp(0.3, 0.9).toDouble();
      await data.setSpeechRate(v);
      return const CommandResult(true, 'Parlo più velocemente.');
    }
    if (RegExp(r'\btema\b').hasMatch(testo) || testo.contains('contrasto')) {
      const mappa = {
        'daltonismo': 'daltonismo',
        'comfort': 'comfort',
        'bianco su nero': 'bianco_nero',
        'nero su bianco': 'nero_bianco',
        'nero su giallo': 'nero_giallo',
        'giallo su nero': 'giallo_nero',
      };
      for (final e in mappa.entries) {
        if (testo.contains(e.key)) {
          await data.setThemeId(e.value);
          return CommandResult(true, 'Tema ${temaPerId(e.value).nome}.');
        }
      }
      return const CommandResult(false,
          "Quale tema? Di': tema giallo su nero, bianco su nero, nero su bianco, "
          "nero su giallo, comfort, oppure daltonismo.");
    }

    // --- Navigazione dentro l'app ---
    if (testo.contains('impostazioni')) {
      return const CommandResult(true, 'Apro le impostazioni.',
          route: AppRoute.settings);
    }
    if ((testo.contains('apri') && testo.contains('flussi')) ||
        testo.contains('flussi rapidi')) {
      return const CommandResult(true, 'Apro i flussi rapidi.',
          route: AppRoute.flows);
    }

    // --- Contatti del telefono ---
    if (testo.contains('contatti') &&
        (testo.contains('collega') ||
            testo.contains('scollega') ||
            testo.contains('importa'))) {
      return _contattiTelefono(testo);
    }

    // --- Rubrica ---
    final salva = RegExp(
            r'(?:salva|aggiungi|crea)\s+(?:il\s+)?contatto\s+([^\d+]+?)\s*([+\d][\d\s]{5,})$')
        .firstMatch(testo);
    if (salva != null) {
      final nome = salva.group(1)!.trim();
      final numero = _pulito(salva.group(2)!);
      if (nome.isEmpty || numero.length < 6) {
        return const CommandResult(false,
            "Non ho capito. Di': salva contatto, il nome e il numero.");
      }
      await data.salvaContatto(nome, numero);
      return CommandResult(true, 'Ho salvato $nome in rubrica.');
    }
    if (RegExp(r'(?:salva|aggiungi)\s+(?:il\s+)?contatto').hasMatch(testo)) {
      return const CommandResult(false,
          "Non ho capito il numero. Di': salva contatto Marco 333 1234567.");
    }
    final elimC = RegExp(
            r'(?:elimina|cancella|rimuovi)\s+(?:il\s+)?contatto\s+(.+)')
        .firstMatch(testo);
    if (elimC != null) {
      final chiave = _chiave(data.contatti.keys, elimC.group(1)!);
      if (chiave == null) {
        return CommandResult(false, 'Non trovo ${elimC.group(1)} in rubrica.');
      }
      await data.eliminaContatto(chiave);
      return CommandResult(true, 'Ho eliminato $chiave dalla rubrica.');
    }
    if (testo.contains('rubrica') || testo.contains('elenco contatti')) {
      final nomi = data.contatti.keys.toList();
      return nomi.isEmpty
          ? const CommandResult(true, 'La rubrica è vuota.')
          : CommandResult(
              true, 'Hai ${nomi.length} contatti: ${nomi.join(', ')}.');
    }

    // --- Flussi rapidi ---
    if (dentroFlusso && testo.contains('flusso')) {
      return const CommandResult(
          false, 'Un flusso non può contenere altri flussi.');
    }
    final crea = RegExp(r'(?:crea|nuovo)\s+flusso\s*(.*)').firstMatch(testo);
    if (crea != null) return _creaFlusso(crea.group(1)!.trim());

    final esegui =
        RegExp(r'(?:esegui|avvia|lancia)\s+(?:il\s+)?flusso\s+(.+)')
            .firstMatch(testo);
    if (esegui != null) return runFlow(esegui.group(1)!);

    final elimF =
        RegExp(r'(?:elimina|cancella|rimuovi)\s+(?:il\s+)?flusso\s+(.+)')
            .firstMatch(testo);
    if (elimF != null) {
      final chiave = _chiave(data.flussi.keys, elimF.group(1)!);
      if (chiave == null) {
        return CommandResult(false, 'Non trovo il flusso ${elimF.group(1)}.');
      }
      await data.eliminaFlusso(chiave);
      return CommandResult(true, 'Ho eliminato il flusso $chiave.');
    }
    if (testo.contains('elenco flussi') || testo.contains('quali flussi')) {
      final nomi = data.flussi.keys.toList();
      return nomi.isEmpty
          ? const CommandResult(true, 'Non hai ancora nessun flusso.')
          : CommandResult(
              true, 'Hai ${nomi.length} flussi: ${nomi.join(', ')}.');
    }

    // --- Messaggi (WhatsApp o SMS) ---
    final msg = RegExp(
            r'(?:manda|invia|scrivi|spedisci)\s+(?:un\s+)?(?:messaggio\s+|whatsapp\s+|sms\s+)?(?:a|ad)\s+(.+)')
        .firstMatch(testo);
    if (msg != null) return _inviaMessaggio(testo, msg.group(1)!);

    // --- Chiamata ---
    if (testo.startsWith('chiama') || testo.startsWith('telefona')) {
      final resto = testo
          .replaceFirst(RegExp(r'^(?:chiama|telefona(?:\s+a)?)\s*'), '')
          .trim();
      if (resto.isEmpty) {
        return const CommandResult(false, 'Chi devo chiamare?');
      }
      var numero = _pulito(resto);
      var etichetta = resto;
      if (numero.length < 6) {
        final risolto = await _risolvi(resto);
        if (risolto.errore != null) {
          return CommandResult(false, risolto.errore!);
        }
        numero = risolto.numero!;
        etichetta = risolto.nome!;
      }
      final ok = await _apri(Uri.parse('tel:$numero'));
      return ok
          ? CommandResult(true, 'Chiamo $etichetta.')
          : const CommandResult(
              false, 'Questo dispositivo non può effettuare chiamate.');
    }

    // --- Navigazione / mappe ---
    final nav = RegExp(
            r'(?:naviga|portami|indicazioni)\s+(?:verso|a|al|alla|in|per)?\s*(.+)')
        .firstMatch(testo);
    if (nav != null) {
      final dest = nav.group(1)!.trim();
      final uri = Uri.parse(
          'https://www.google.com/maps/dir/?api=1&destination=${Uri.encodeComponent(dest)}');
      final ok = await _apri(uri);
      return ok
          ? CommandResult(true, 'Apro le mappe verso $dest.')
          : const CommandResult(false, 'Non riesco ad aprire le mappe.');
    }
    if (testo.contains('mappe')) {
      final ok = await _apri(Uri.parse('https://www.google.com/maps'));
      return ok
          ? const CommandResult(true, 'Apro le mappe.')
          : const CommandResult(false, 'Non riesco ad aprire le mappe.');
    }

    // --- Lettura del testo copiato ---
    if (testo.contains('leggi')) {
      final dati = await Clipboard.getData(Clipboard.kTextPlain);
      final contenuto = dati?.text?.trim() ?? '';
      if (contenuto.isEmpty) {
        return const CommandResult(false,
            "Non c'è nessun testo negli appunti. Copia un testo e riprova.");
      }
      return CommandResult(true, contenuto);
    }

    return const CommandResult(false,
        "Non ho capito il comando. Di' aiuto per sapere cosa posso fare.");
  }

  // ------------------------------------------------------------------
  // Flussi rapidi
  // ------------------------------------------------------------------

  Future<CommandResult> runFlow(String nome) async {
    final chiave = _chiave(data.flussi.keys, nome);
    if (chiave == null) {
      return CommandResult(false, 'Non trovo il flusso $nome.');
    }
    final risposte = <String>[];
    var ok = true;
    for (final passo in data.flussi[chiave]!) {
      final r = await execute(passo, dentroFlusso: true);
      risposte.add(r.reply);
      if (!r.success) {
        ok = false;
        break;
      }
    }
    return CommandResult(ok, risposte.join(' '));
  }

  Future<CommandResult> _creaFlusso(String nome) async {
    if (nome.isEmpty) {
      return const CommandResult(false,
          "Dimmi il nome del flusso. Per esempio: crea flusso buongiorno.");
    }
    await voice.speak(
        "Creo il flusso $nome. Dimmi i comandi uno alla volta. "
        "Quando hai finito, di' fine.",
        force: true);

    final passi = <String>[];
    var mancati = 0;
    while (mancati < 2) {
      final frase = await voice.listenOnce();
      if (frase == null) {
        mancati++;
        await voice.speak("Non ho sentito. Riprova, oppure di' fine.",
            force: true);
        continue;
      }
      mancati = 0;
      final t = frase.toLowerCase().trim();
      final togliUltimo = t.contains('ultimo') &&
          (t.contains('annulla') ||
              t.contains('cancella') ||
              t.contains('elimina') ||
              t.contains('togli'));
      if (togliUltimo) {
        if (passi.isNotEmpty) {
          final tolto = passi.removeLast();
          await voice.speak('Tolto: $tolto.', force: true);
        } else {
          await voice.speak('Non ci sono ancora comandi da togliere.',
              force: true);
        }
        continue;
      }
      if (t == 'annulla' || t == 'esci') {
        return const CommandResult(true, 'Creazione del flusso annullata.');
      }
      if (t == 'fine' || t == 'basta' || t.startsWith('fine ')) break;
      if (t.contains('flusso')) {
        await voice.speak(
            'Dentro un flusso non posso mettere altri flussi.',
            force: true);
        continue;
      }
      passi.add(t);
      await voice.speak('Aggiunto: $t.', force: true);
    }

    if (passi.isEmpty) {
      return const CommandResult(false, 'Flusso non creato: nessun comando.');
    }
    await data.salvaFlusso(nome, passi);
    return CommandResult(true,
        "Flusso $nome salvato con ${passi.length} comandi. "
        "Per usarlo di': esegui flusso $nome.");
  }

  // ------------------------------------------------------------------
  // Messaggi
  // ------------------------------------------------------------------

  Future<CommandResult> _inviaMessaggio(String testo, String resto) async {
    String? canale;
    if (testo.contains('whatsapp')) {
      canale = 'whatsapp';
    } else if (testo.contains('sms')) {
      canale = 'sms';
    }
    final nome = resto
        .replaceAll(
            RegExp(r'\s*(?:su|con|tramite|via|per)?\s*(?:whatsapp|sms)\b'), '')
        .trim();

    final risolto = await _risolvi(nome);
    if (risolto.errore != null) {
      return CommandResult(false, risolto.errore!);
    }
    final chiave = risolto.nome!;
    final numero = risolto.numero!;

    if (canale == null) {
      final r = await _chiedi('Su WhatsApp o con SMS?');
      if (r != null && r.toLowerCase().contains('annulla')) {
        return const CommandResult(true, 'Messaggio annullato.');
      }
      canale = (r != null && r.toLowerCase().contains('sms')) ? 'sms' : 'whatsapp';
    }

    final contenuto = await _chiedi('Cosa vuoi scrivere a $chiave?');
    final c0 = contenuto?.toLowerCase().trim() ?? '';
    if (c0 == 'annulla' || c0.startsWith('annulla ')) {
      return const CommandResult(true, 'Messaggio annullato.');
    }
    if (contenuto == null || contenuto.trim().isEmpty) {
      return const CommandResult(false, 'Non ho sentito il messaggio.');
    }

    final bool ok;
    if (canale == 'whatsapp') {
      ok = await _apri(Uri.parse(
          'https://wa.me/${_internazionale(numero)}?text=${Uri.encodeComponent(contenuto)}'));
    } else {
      final sep = defaultTargetPlatform == TargetPlatform.iOS ? '&' : '?';
      ok = await _apri(Uri.parse(
          'sms:$numero${sep}body=${Uri.encodeComponent(contenuto)}'));
    }

    if (!ok) {
      return const CommandResult(
          false, 'Non riesco ad aprire i messaggi su questo dispositivo.');
    }
    final nomeCanale = canale == 'whatsapp' ? 'WhatsApp' : "l'app SMS";
    return CommandResult(true,
        "Ho aperto $nomeCanale con il messaggio per $chiave: $contenuto. "
        "Tocca invia per spedirlo.");
  }

  Future<String?> _chiedi(String domanda) async {
    await voice.speak(domanda, force: true);
    return voice.listenOnce();
  }

  // ------------------------------------------------------------------
  // Utilità
  // ------------------------------------------------------------------

  // ------------------------------------------------------------------
  // Contatti: rubrica dell'app + contatti del telefono
  // ------------------------------------------------------------------

  /// Cerca prima nella rubrica dell'app, poi nei contatti del telefono
  /// (se l'utente li ha collegati).
  Future<_Risolto> _risolvi(String nome) async {
    final chiave = _chiave(data.contatti.keys, nome);
    if (chiave != null) {
      return _Risolto(nome: chiave, numero: data.contatti[chiave]!);
    }

    final dev = DeviceContacts.instance;
    if (dev.supportato && data.usaContattiTelefono) {
      if (!await dev.haPermesso()) {
        return _Risolto(
            errore: "Non trovo $nome nella rubrica dell'app. "
                "Per cercare nei contatti del telefono, di' collega contatti.");
      }
      final trovati = await dev.cerca(nome);
      if (trovati.length == 1) {
        return _Risolto(nome: trovati.first.nome, numero: trovati.first.numero);
      }
      if (trovati.length > 1) {
        final scelto = await _scegliContatto(trovati);
        if (scelto == null) return const _Risolto(errore: 'Va bene, ho annullato.');
        return _Risolto(nome: scelto.nome, numero: scelto.numero);
      }
      return _Risolto(
          errore: "Non trovo $nome né nella rubrica dell'app né nei contatti del telefono.");
    }
    return _Risolto(
        errore: "Non trovo $nome in rubrica. Di': salva contatto $nome, e il numero.");
  }

  /// Se ci sono più contatti simili, li elenca e chiede quale.
  Future<ContattoTel?> _scegliContatto(List<ContattoTel> lista) async {
    final prime = lista.take(5).toList();
    final elenco = [
      for (var i = 0; i < prime.length; i++) '${i + 1}: ${prime[i].nome}'
    ].join('. ');
    final extra = lista.length > 5
        ? ' Ce ne sono altri: puoi dire anche il cognome.'
        : '';
    final r = await _chiedi('Ho trovato più contatti. $elenco.$extra Quale vuoi?');
    if (r == null) return null;
    final t = _normalizza(r);
    if (t.contains('annulla')) return null;

    const ordinali = {
      'uno': 0, 'primo': 0, '1': 0,
      'due': 1, 'secondo': 1, '2': 1,
      'tre': 2, 'terzo': 2, '3': 2,
      'quattro': 3, 'quarto': 3, '4': 3,
      'cinque': 4, 'quinto': 4, '5': 4,
    };
    final parole = t.split(' ');
    for (final p in parole) {
      final i = ordinali[p];
      if (i != null && i < prime.length) return prime[i];
    }
    // oppure dice il nome o il cognome
    final corrispondenti = lista.where((c) {
      final n = _normalizza(c.nome);
      return parole.every(n.contains);
    }).toList();
    return corrispondenti.length == 1 ? corrispondenti.first : null;
  }

  /// "Collega i contatti", "scollega i contatti", "importa i miei contatti".
  Future<CommandResult> _contattiTelefono(String testo) async {
    final dev = DeviceContacts.instance;
    if (!dev.supportato) {
      return const CommandResult(
          false,
          "I contatti del telefono si collegano solo dall'app per Android e "
          "iPhone. Qui puoi usare la rubrica dell'app, che si sincronizza con "
          'il tuo account.');
    }
    if (testo.contains('scollega')) {
      await data.setUsaContattiTelefono(false);
      return const CommandResult(
          true, 'Ho smesso di cercare nei contatti del telefono.');
    }
    if (!await dev.haPermesso()) {
      final ok = await dev.richiediPermesso();
      if (!ok) {
        return const CommandResult(
            false,
            'Non ho il permesso di leggere i contatti. Puoi consentirlo dalle '
            'impostazioni del telefono.');
      }
    }
    await data.setUsaContattiTelefono(true);
    final tutti = await dev.tutti(forza: true);
    if (testo.contains('importa')) {
      final n = await data.importaContatti({for (final c in tutti) c.nome: c.numero});
      if (n == 0) {
        return const CommandResult(true, 'Non ho trovato contatti da importare.');
      }
      final limite = tutti.length > AppData.limiteContatti
          ? ' Ne ho copiati $n su ${tutti.length}: l\'app ne conserva al massimo ${AppData.limiteContatti}.'
          : '';
      return CommandResult(true, 'Ho copiato $n contatti nell\'app.$limite');
    }
    return CommandResult(
        true,
        'Fatto. Posso cercare tra ${tutti.length} contatti del telefono. '
        'Prova a dire: chiama, e il nome.');
  }

  // ------------------------------------------------------------------
  // Timer (funziona finché l'app resta aperta)
  // ------------------------------------------------------------------

  CommandResult _timerComando(String testo) {
    if (testo.contains('quanto manca')) {
      final f = _timerFine;
      if (_timer == null || f == null) {
        return const CommandResult(true, "Non c'è nessun timer attivo.");
      }
      return CommandResult(true, 'Mancano ${_durata(f.difference(DateTime.now()))}.');
    }
    if (testo.contains('annulla') ||
        testo.contains('ferma') ||
        testo.contains('cancella')) {
      _timer?.cancel();
      _timer = null;
      _timerFine = null;
      return const CommandResult(true, 'Timer annullato.');
    }
    final d = _leggiDurata(testo);
    if (d == null) {
      return const CommandResult(
          false, "Non ho capito la durata. Di': timer di 5 minuti.");
    }
    if (d.inSeconds < 1 || d > const Duration(hours: 24)) {
      return const CommandResult(
          false, 'La durata deve essere tra un secondo e ventiquattro ore.');
    }
    _timer?.cancel();
    _timerFine = DateTime.now().add(d);
    _timer = Timer(d, () async {
      _timer = null;
      _timerFine = null;
      onAvviso?.call('Il timer è scaduto!');
      for (var i = 0; i < 3; i++) {
        await HapticFeedback.heavyImpact();
        await Future.delayed(const Duration(milliseconds: 250));
      }
      await voice.speak('Il timer è scaduto!', force: true);
    });
    return CommandResult(
        true, "Timer di ${_durata(d)} avviato. Tieni l'app aperta.");
  }

  /// Capisce "5 minuti", "due ore", "1 minuto e 30 secondi", "mezz'ora".
  Duration? _leggiDurata(String testo) {
    const parole = {
      'un': 1, 'uno': 1, 'una': 1, 'due': 2, 'tre': 3, 'quattro': 4,
      'cinque': 5, 'sei': 6, 'sette': 7, 'otto': 8, 'nove': 9, 'dieci': 10,
      'undici': 11, 'dodici': 12, 'quindici': 15, 'venti': 20, 'trenta': 30,
      'quaranta': 40, 'quarantacinque': 45, 'cinquanta': 50, 'sessanta': 60,
    };
    var secondi = 0;
    var trovato = false;
    if (testo.contains('mezz ora') || testo.contains('mezzora')) {
      secondi += 30 * 60;
      trovato = true;
    }
    final re = RegExp(r'(\d+|[a-z]+)\s+(ore|ora|minuti|minuto|secondi|secondo)\b');
    for (final m in re.allMatches(testo)) {
      final n = int.tryParse(m.group(1)!) ?? parole[m.group(1)!];
      if (n == null) continue;
      final unita = m.group(2)!;
      if (unita.startsWith('or')) {
        secondi += n * 3600;
      } else if (unita.startsWith('min')) {
        secondi += n * 60;
      } else {
        secondi += n;
      }
      trovato = true;
    }
    return trovato ? Duration(seconds: secondi) : null;
  }

  String _durata(Duration d) {
    final tot = d.isNegative ? Duration.zero : d;
    final h = tot.inHours;
    final m = tot.inMinutes % 60;
    final s = tot.inSeconds % 60;
    final parti = <String>[
      if (h > 0) '$h ${h == 1 ? 'ora' : 'ore'}',
      if (m > 0) '$m ${m == 1 ? 'minuto' : 'minuti'}',
      if (s > 0) '$s ${s == 1 ? 'secondo' : 'secondi'}',
    ];
    if (parti.isEmpty) return 'meno di un secondo';
    if (parti.length == 1) return parti.first;
    return '${parti.sublist(0, parti.length - 1).join(', ')} e ${parti.last}';
  }

  /// Trova la chiave che corrisponde (anche in parte) al nome detto.
  String? _chiave(Iterable<String> chiavi, String nome) {
    final n = nome.toLowerCase().trim();
    if (n.isEmpty) return null;
    if (chiavi.contains(n)) return n;
    for (final k in chiavi) {
      if (k.contains(n) || n.contains(k)) return k;
    }
    return null;
  }

  /// Minuscolo, senza punteggiatura, apostrofi trattati come spazi.
  String _normalizza(String raw) => raw
      .toLowerCase()
      .replaceAll(RegExp(r"[’'`]"), ' ')
      .replaceAll(RegExp(r'[.,;:!?¿¡"«»]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  String _pulito(String raw) => raw.replaceAll(RegExp(r'[^0-9+]'), '');

  /// Numero nel formato richiesto da wa.me (senza + e senza 00).
  String _internazionale(String raw) {
    final s = _pulito(raw);
    if (s.startsWith('+')) return s.substring(1);
    if (s.startsWith('00')) return s.substring(2);
    return '${data.prefisso}$s';
  }

  String _minuti(int m) => m == 1 ? 'un minuto' : '$m minuti';

  String _dataOggi() {
    final n = DateTime.now();
    const giorni = [
      'lunedì', 'martedì', 'mercoledì', 'giovedì',
      'venerdì', 'sabato', 'domenica'
    ];
    const mesi = [
      'gennaio', 'febbraio', 'marzo', 'aprile', 'maggio', 'giugno',
      'luglio', 'agosto', 'settembre', 'ottobre', 'novembre', 'dicembre'
    ];
    return 'Oggi è ${giorni[n.weekday - 1]} ${n.day} ${mesi[n.month - 1]} ${n.year}.';
  }

  Future<bool> _apri(Uri uri) async {
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }
}
