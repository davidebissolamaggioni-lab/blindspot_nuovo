// Contatti del telefono. Su Web (dove il pacchetto non esiste) si usa una
// versione "vuota"; su Android, iPhone e computer quella vera.
export 'contatto_tel.dart';
export 'device_contacts_stub.dart'
    if (dart.library.io) 'device_contacts_io.dart';
