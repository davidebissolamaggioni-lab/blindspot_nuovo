import 'contatto_tel.dart';

/// Versione per il Web: i contatti del telefono non sono disponibili.
class DeviceContacts {
  DeviceContacts._();
  static final DeviceContacts instance = DeviceContacts._();

  bool get supportato => false;
  Future<bool> haPermesso() async => false;
  Future<bool> richiediPermesso() async => false;
  Future<List<ContattoTel>> tutti({bool forza = false}) async => [];
  Future<List<ContattoTel>> cerca(String nome) async => [];
}
