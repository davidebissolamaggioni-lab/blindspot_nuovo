import 'package:flutter/foundation.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'contatto_tel.dart';

/// Legge i contatti del telefono (Android e iPhone).
/// - Si cerca "dal vivo": l'app NON ne tiene una copia permanente.
///   L'elenco resta solo in memoria per qualche minuto, per essere veloce.
/// - Su Android legge anche i contatti della SIM, quando il telefono li espone.
class DeviceContacts {
  DeviceContacts._();
  static final DeviceContacts instance = DeviceContacts._();

  List<ContattoTel>? _cache;
  DateTime? _cacheDa;

  bool get supportato =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  Future<bool> haPermesso() async {
    if (!supportato) return false;
    try {
      return await FlutterContacts.permissions.has(PermissionType.read);
    } catch (_) {
      return false;
    }
  }

  Future<bool> richiediPermesso() async {
    if (!supportato) return false;
    try {
      final s = await FlutterContacts.permissions.request(PermissionType.read);
      _cache = null;
      return s == PermissionStatus.granted || s == PermissionStatus.limited;
    } catch (_) {
      return false;
    }
  }

  /// Tutti i contatti con un numero (uno per contatto, preferendo il cellulare).
  Future<List<ContattoTel>> tutti({bool forza = false}) async {
    if (!await haPermesso()) return [];
    final ora = DateTime.now();
    if (!forza &&
        _cache != null &&
        _cacheDa != null &&
        ora.difference(_cacheDa!) < const Duration(minutes: 5)) {
      return _cache!;
    }

    final grezzi = <ContattoTel>[];
    try {
      final lista = await FlutterContacts.getAll(
        properties: {ContactProperty.name, ContactProperty.phone},
      );
      for (final c in lista) {
        _aggiungi(grezzi, c);
      }
    } catch (_) {}

    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        for (final c in await FlutterContacts.sim.get()) {
          _aggiungi(grezzi, c);
        }
      } catch (_) {}
    }

    // Toglie i doppioni (stesso nome e stesso numero).
    final visti = <String>{};
    final out = <ContattoTel>[];
    for (final c in grezzi) {
      if (visti.add('${_norm(c.nome)}|${c.numero}')) out.add(c);
    }
    out.sort((a, b) => _norm(a.nome).compareTo(_norm(b.nome)));
    _cache = out;
    _cacheDa = ora;
    return out;
  }

  void _aggiungi(List<ContattoTel> out, Contact c) {
    final nome = (c.displayName ?? '').trim();
    if (nome.isEmpty || c.phones.isEmpty) return;
    var scelto = c.phones.first;
    for (final p in c.phones) {
      if (p.label.label == PhoneLabel.mobile) {
        scelto = p;
        break;
      }
    }
    final numero = scelto.number.replaceAll(RegExp(r'[^0-9+]'), '');
    if (numero.length < 3) return;
    out.add(ContattoTel(nome, numero));
  }

  /// Cerca per nome. Ordine: nome esatto, poi nomi che iniziano uguale,
  /// poi tutti gli altri che contengono le parole dette.
  Future<List<ContattoTel>> cerca(String nome) async {
    final q = _norm(nome);
    if (q.isEmpty) return [];
    final parole = q.split(' ');
    final esatti = <ContattoTel>[];
    final inizio = <ContattoTel>[];
    final altri = <ContattoTel>[];
    for (final c in await tutti()) {
      final n = _norm(c.nome);
      if (n == q) {
        esatti.add(c);
      } else if (parole.every(n.contains)) {
        (n.startsWith(q) ? inizio : altri).add(c);
      }
    }
    if (esatti.isNotEmpty) return esatti;
    return [...inizio, ...altri];
  }

  static String _norm(String s) {
    const con = 'àáâäãåèéêëìíîïòóôöõùúûüñç';
    const senza = 'aaaaaaeeeeiiiiooooouuuunc';
    final b = StringBuffer();
    for (final r in s.toLowerCase().runes) {
      final ch = String.fromCharCode(r);
      final i = con.indexOf(ch);
      b.write(i >= 0 ? senza[i] : ch);
    }
    return b
        .toString()
        .replaceAll(RegExp(r'[^a-z0-9 ]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }
}
