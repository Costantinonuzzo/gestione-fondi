import 'dart:convert';
import 'dart:io' show ZLibDecoder, ZLibEncoder;
import 'dart:typed_data';

import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

void main() {
  const io = 'u-io', lei = 'u-lei';
  final backup = Backup(
    creatoIl: DateTime.utc(2026, 12, 8, 10),
    utenteId: io,
    tabelle: {
      'spaces': [
        {'id': 'sp-pers', 'nome': 'Personale', 'tipo': 'personale', 'owner_id': io},
        {'id': 'sp-coppia', 'nome': 'Coppia', 'tipo': 'condiviso', 'owner_id': io},
      ],
      'accounts': [
        {
          'id': 'a-salv',
          'space_id': 'sp-pers',
          'nome': 'Salvadanaio',
          'conto_padre_id': 'a-pers',
          'created_by': io
        },
        {'id': 'a-pers', 'space_id': 'sp-pers', 'nome': 'Personale', 'created_by': io},
        {'id': 'a-com', 'space_id': 'sp-coppia', 'nome': 'Cointestato', 'created_by': lei},
      ],
      'categories': [
        {'id': 'sistema', 'space_id': null, 'livello': 1, 'nome': 'Casa'},
        {'id': 'mia-sotto', 'space_id': 'sp-coppia', 'parent_id': 'mia', 'livello': 2, 'nome': 'Gatto'},
        {'id': 'mia', 'space_id': 'sp-coppia', 'parent_id': 'sistema', 'livello': 1, 'nome': 'Animali'},
      ],
      'transactions': [
        {
          'id': 't-reso',
          'space_id': 'sp-coppia',
          'account_id': 'a-com',
          'rimborso_di': 't1',
          'pagato_da': lei
        },
        {'id': 't1', 'space_id': 'sp-coppia', 'account_id': 'a-com', 'pagato_da': io, 'deleted_at': null},
        {'id': 't2', 'space_id': 'sp-pers', 'account_id': 'a-pers', 'deleted_at': '2026-12-01T00:00:00Z'},
        {'id': 't-altro', 'space_id': 'sp-sconosciuto', 'account_id': 'x'},
      ],
      'attachments': [
        {'id': 'f1', 'space_id': 'sp-coppia', 'transaction_id': 't1', 'percorso': 'sp-coppia/t1/f1.jpg'},
      ],
      'split_entries': [
        {'id': 'v1', 'space_id': 'sp-coppia', 'tipo': 'spesa_condivisa', 'user_id': io},
        {'id': 'v2', 'space_id': 'sp-coppia', 'tipo': 'pareggio', 'user_id': io, 'verso_user_id': lei},
        {'id': 'v3', 'space_id': 'sp-coppia', 'tipo': 'spesa_condivisa', 'user_id': lei},
      ],
    },
  );

  test('il backup si rilegge uguale', () {
    final letto = Backup.daByte(backup.comeByte());
    expect(letto.utenteId, io);
    expect(letto.creatoIl.isAtSameMomentAs(DateTime.utc(2026, 12, 8, 10)), isTrue);
    expect(letto.righe('transactions'), hasLength(4));
    expect(letto.movimenti, 3);
    expect(letto.righe('accounts').first['conto_padre_id'], 'a-pers');
    expect(() => Backup.daByte(utf8.encode('{"a": 1}')), throwsFormatException);
    expect(() => Backup.daByte(utf8.encode('non json')), throwsFormatException);
    expect(
      () => Backup.daByte(utf8.encode('{"formato": "gestione-fondi-backup", "versione": 99, "tabelle": {}}')),
      throwsFormatException,
    );
  });

  test('ripristino nello stesso account: solo le righe mancanti', () {
    final piano = pianificaRipristino(
      backup: backup,
      utenteId: io,
      spazi: const [
        SpazioPresente(id: 'sp-pers', tipo: 'personale', nome: 'Personale', ownerId: io),
        SpazioPresente(id: 'sp-coppia', tipo: 'condiviso', nome: 'Coppia', ownerId: io),
      ],
      idPresenti: {
        'accounts': {'a-pers', 'a-salv', 'a-com'},
        'transactions': {'t1'},
      },
      persone: {io, lei},
      nuovoId: () => throw StateError('nessuno spazio da creare'),
    );
    expect(piano.spaziDaCreare, isEmpty);
    expect(piano.spazi, {'sp-pers': 'sp-pers', 'sp-coppia': 'sp-coppia'});
    expect([
      for (final r in piano.righe) r.$2['id']
    ], [
      'mia', 'mia-sotto', // la categoria padre prima della sottocategoria
      't2', 't-reso', 'f1', 'v1', 'v2', 'v3',
    ]);
    expect(piano.giaPresenti, 4);
    expect(piano.scartate, 1); // movimento di uno spazio che non c'e'
    // le persone dello stesso progetto restano
    expect(piano.righe.firstWhere((r) => r.$2['id'] == 't-reso').$2['pagato_da'], lei);
    expect(piano.percorsi, {'sp-coppia/t1/f1.jpg': 'sp-coppia/t1/f1.jpg'});
  });

  test('ripristino in un progetto nuovo: spazi e persone rimappati', () {
    var n = 0;
    final piano = pianificaRipristino(
      backup: backup,
      utenteId: 'u-nuovo',
      spazi: const [SpazioPresente(id: 'p-nuovo', tipo: 'personale', nome: 'Personale', ownerId: 'u-nuovo')],
      idPresenti: const {},
      persone: {'u-nuovo'},
      nuovoId: () => 'creato-${++n}',
    );
    expect(piano.spaziDaCreare, {'creato-1': 'Coppia'});
    expect(piano.spazi, {'sp-pers': 'p-nuovo', 'sp-coppia': 'creato-1'});
    Map<String, Object?> riga(String id) => piano.righe.firstWhere((r) => r.$2['id'] == id).$2;
    // il conto principale prima del salvadanaio che lo indica
    final conti = [
      for (final r in piano.righe)
        if (r.$1 == 'accounts') r.$2['id']
    ];
    expect(conti.indexOf('a-pers'), lessThan(conti.indexOf('a-salv')));
    expect(riga('a-pers')['space_id'], 'p-nuovo');
    expect(riga('a-pers')['created_by'], 'u-nuovo');
    expect(riga('a-com')['created_by'], isNull); // l'altra persona qui non c'e' ancora
    expect(riga('t1')['pagato_da'], 'u-nuovo');
    expect(riga('t1')['space_id'], 'creato-1');
    // il movimento rimborsato prima del suo rimborso
    final movimenti = [
      for (final r in piano.righe)
        if (r.$1 == 'transactions') r.$2['id']
    ];
    expect(movimenti.indexOf('t1'), lessThan(movimenti.indexOf('t-reso')));
    // lo scontrino cambia cartella
    expect(riga('f1')['percorso'], 'creato-1/t1/f1.jpg');
    expect(piano.percorsi, {'sp-coppia/t1/f1.jpg': 'creato-1/t1/f1.jpg'});
    // voci della coppia: senza l'altra persona restano solo le proprie
    expect(piano.contaDi('split_entries'), 1);
    expect(riga('v1')['user_id'], 'u-nuovo');
    expect(piano.scartate, 3); // t-altro, v2 (pareggio verso lei), v3 (di lei)
  });

  test('ripristino con una coppia gia\' creata: va li\'', () {
    final piano = pianificaRipristino(
      backup: backup,
      utenteId: 'u-nuovo',
      spazi: const [
        SpazioPresente(id: 'p-nuovo', tipo: 'personale', nome: 'Personale', ownerId: 'u-nuovo'),
        SpazioPresente(id: 'c-nuovo', tipo: 'condiviso', nome: 'Noi due', ownerId: 'u-nuovo'),
      ],
      idPresenti: const {},
      persone: {'u-nuovo'},
      nuovoId: () => throw StateError('nessuno spazio da creare'),
    );
    expect(piano.spazi['sp-coppia'], 'c-nuovo');
    expect(piano.spaziDaCreare, isEmpty);
  });

  test('zip: scritto e riletto, con e senza compressione', () {
    final file = {
      'dati.json': utf8.encode('{"a": "${'x' * 500}"}'),
      'scontrini/s/t/f.jpg': List<int>.generate(300, (i) => i % 256),
    };
    final compresso = creaZip(file, comprimi: ZLibEncoder(raw: true).convert);
    final letto = leggiZip(compresso, decomprimi: ZLibDecoder(raw: true).convert);
    expect(letto.keys, file.keys);
    for (final e in file.entries) {
      expect(letto[e.key], e.value);
    }
    expect(leggiZip(creaZip(file))['dati.json'], file['dati.json']);
    expect(() => leggiZip(Uint8List.fromList([1, 2, 3])), throwsFormatException);
  });
}
