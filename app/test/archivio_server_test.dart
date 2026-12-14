// Sincronizzazione e ponte della banca contro un "Supabase" locale (server
// HTTP su 127.0.0.1): le chiamate vere dei client, senza rete.
import 'aiuti/server_finto.dart';
import 'aiuti/tutto_archivio.dart';

void main() {
  preparaBanco();

  late ServerFinto server;
  late SupabaseClient client;
  late Sincronizzazione sinc;

  setUp(() async {
    server = await ServerFinto.avvia();
    client = SupabaseClient(
      server.indirizzo,
      'chiave-di-prova',
      authOptions: const AuthClientOptions(autoRefreshToken: false, authFlowType: AuthFlowType.implicit),
    );
    sinc = Sincronizzazione(db, client);
  });

  tearDown(() async {
    await client.dispose();
    await server.ferma();
  });

  /// Entra come [utente] passando dal server finto.
  Future<void> entra([String utente = utenteServer]) async {
    server.gestore = (r) =>
        r.percorso == '/auth/v1/token' ? Risposta(200, sessioneFinta(utente)) : const Risposta(404);
    await sinc.accedi(' mario@esempio.it ', 'segreta');
    server.richieste.clear();
  }

  test('accesso: email ripulita, utente e sessione dal server', () async {
    await entra();
    expect(sinc.utenteId, utenteServer);
    expect(sinc.email, 'mario@esempio.it');
    // registrazione con conferma via email: nessuna sessione, va detto all'utente
    server.gestore = (r) => const Risposta(200, {
      'id': '22222222-2222-2222-2222-222222222222',
      'aud': 'authenticated',
      'email': 'anna@esempio.it',
      'app_metadata': <String, Object?>{},
      'user_metadata': <String, Object?>{},
      'created_at': '2026-12-01T00:00:00Z',
    });
    expect(await sinc.registrati('anna@esempio.it ', 'segreta', ' Anna '), isTrue);
    final r = server.richieste.single;
    expect(r.percorso, '/auth/v1/signup');
    expect((r.json as Map)['email'], 'anna@esempio.it');
    expect(((r.json as Map)['data'] as Map)['nome'], 'Anna');
  });

  test('inviti: creati con email minuscola e accettati con il codice ripulito', () async {
    await entra();
    server.gestore = (r) => switch (r.percorso) {
      '/rest/v1/space_invites' => const Risposta(201, {'token': 'codice-123'}),
      '/rest/v1/rpc/accetta_invito' => const Risposta(200, 'spazio'),
      _ => const Risposta(404),
    };
    expect(await sinc.creaInvito('spazio-1', ' Anna@Esempio.IT '), 'codice-123');
    final invito = server.richieste.first.json as Map;
    expect(invito['email'], 'anna@esempio.it');
    expect(invito['invited_by'], utenteServer);
    expect(invito['ruolo'], 'owner');
    expect(server.richieste.first.intestazioni['authorization'], startsWith('Bearer '));

    await sinc.accettaInvito('  codice-123 \n');
    expect(server.richieste.last.percorso, '/rest/v1/rpc/accetta_invito');
    expect(server.richieste.last.json, {'p_token': 'codice-123'});
  });

  test('elimina account: se il server rifiuta non tocca niente, se riesce svuota il dispositivo', () async {
    await entra();
    final archivio = Archivio(db, utenteId: () => utenteServer);
    await archivio.creaSpazioCondiviso('Coppia');
    Future<int> spazi() async => (await db.getAll('SELECT id FROM spaces')).length;
    expect(await spazi(), 1);

    server.gestore = (r) => const Risposta(404, {'message': 'Function not found'});
    await expectLater(
      sinc.eliminaAccount(),
      throwsA(predicate((e) => '$e'.contains('non è ancora pubblicata'))),
    );
    server.gestore = (r) => const Risposta(500, {'errore': 'Database (500) su elimina_dati_account'});
    await expectLater(sinc.eliminaAccount(), throwsException);
    expect(await spazi(), 1, reason: 'dopo un rifiuto i dati locali restano');
    expect(sinc.uscitaVolontaria, isFalse);
    expect(sinc.utenteId, utenteServer);

    server.gestore = (r) => const Risposta(200, {'eliminato': true, 'spazi_eliminati': 1, 'spazi_passati': 0});
    await sinc.eliminaAccount();
    final chiamata = server.richieste.lastWhere((r) => r.percorso.startsWith('/functions/'));
    expect(chiamata.metodo, 'POST');
    expect(chiamata.percorso, '/functions/v1/elimina-account');
    expect(await spazi(), 0);
    expect(await sinc.modificheInAttesa(), 0);
    expect(sinc.uscitaVolontaria, isTrue);
    expect(sinc.utenteId, isNull);
  });

  test('coda di invio contro il server: JSON vero, rifiuti definitivi saltati, rete giu\' riprova', () async {
    await entra();
    final archivio = Archivio(db, utenteId: () => utenteServer);
    final spazio = await archivio.creaSpazioCondiviso('Coppia');
    await db.execute(
      "INSERT INTO rules (id, space_id, nome, condizioni, azioni) VALUES (uuid(), ?, 'Spesa', ?, ?)",
      [spazio, '[{"campo":"descrizione","contiene":"esselunga"}]', '{"categoria":"x"}'],
    );
    expect(await sinc.modificheInAttesa(), 2);

    // il server e' giu' (503): niente va perso, la coda resta per il prossimo giro
    server.gestore = (r) => const Risposta(503, {'message': 'Service Unavailable'});
    final scrittore = ScrittoreSupabase(client);
    await expectLater(inviaModifiche(db, scrittore), throwsA(isA<PostgrestException>()));
    expect(await sinc.modificheInAttesa(), 2);

    // lo spazio va, la regola viene rifiutata per un vincolo (23514): si salta e si prosegue
    final rifiuti = <String>[];
    server.gestore = (r) => r.percorso == '/rest/v1/rules'
        ? const Risposta(400, {'code': '23514', 'message': 'violates check constraint'})
        : const Risposta(201);
    await inviaModifiche(db, scrittore, rifiuti: (voce, e) => rifiuti.add(voce.table));
    expect(rifiuti, ['rules']);
    expect(await sinc.modificheInAttesa(), 0);
    final regola = server.richieste.lastWhere((r) => r.percorso == '/rest/v1/rules').json as Map;
    expect(regola['condizioni'], isA<List>(), reason: 'jsonb inviato come JSON, non come testo');
    expect(regola['azioni'], {'categoria': 'x'});

    // modifica ed eliminazione: PATCH e DELETE sulla riga giusta
    server.richieste.clear();
    server.gestore = (r) => const Risposta(204);
    await db.execute("UPDATE spaces SET nome = 'Casa' WHERE id = ?", [spazio]);
    await db.execute('DELETE FROM spaces WHERE id = ?', [spazio]);
    await inviaModifiche(db, scrittore);
    expect(server.richieste.map((r) => r.metodo), ['PATCH', 'DELETE']);
    expect(server.richieste.first.uri.queryParameters['id'], 'eq.$spazio');
    expect(server.richieste.first.json, {'nome': 'Casa'});
  });

  test('password: codice di recupero verificato e poi la password nuova', () async {
    server.gestore = (r) => switch (r.percorso) {
      '/auth/v1/recover' => const Risposta(200, <String, Object?>{}),
      '/auth/v1/verify' => Risposta(200, sessioneFinta(utenteServer)),
      '/auth/v1/user' => Risposta(200, (sessioneFinta(utenteServer)['user'])),
      _ => const Risposta(404),
    };
    await sinc.inviaCodiceRecupero(' mario@esempio.it ');
    expect((server.richieste.last.json as Map)['email'], 'mario@esempio.it');
    await sinc.recuperaConCodice('mario@esempio.it', ' 123456 ', 'nuova-password');
    final verifica = server.richieste.firstWhere((r) => r.percorso == '/auth/v1/verify').json as Map;
    expect(verifica['token'], '123456');
    expect(verifica['type'], 'recovery');
    final cambio = server.richieste.last;
    expect(cambio.metodo, 'PUT');
    expect((cambio.json as Map)['password'], 'nuova-password');
  });

  group('ponte della banca', () {
    test('banche, stato, collega e movimenti: percorsi, parametri e risposte', () async {
      await entra();
      server.gestore = (r) => switch (r.percorso) {
        '/functions/v1/banca/banche' => const Risposta(200, {
          'banche': [
            {'nome': 'Revolut', 'paese': 'LT', 'logo': 'https://logo/revolut.png'},
          ],
        }),
        '/functions/v1/banca/stato' => const Risposta(200, {
          'modalita': 'ristretta',
          'configurato': true,
          'chiave_propria': {'app_id': 'app-1', 'dal': '2026-12-12T10:00:00Z'},
          'ritorno': 'https://esempio/ritorno',
        }),
        '/functions/v1/banca/collega' => const Risposta(200, {'collegamento_id': 'c1', 'url': 'https://banca/consenso'}),
        '/functions/v1/banca/movimenti' => const Risposta(200, {
          'conto_banca': 'uid-1',
          'transazioni': [
            {'importo': '-12.50'},
          ],
          'saldi': [
            {'tipo': 'ITAV', 'importo': '100.00'},
          ],
        }),
        _ => const Risposta(404),
      };
      final ponte = PonteBancaSupabase(client);
      final banche = await ponte.banche('LT');
      expect(banche.single.nome, 'Revolut');
      expect(banche.single.logo, 'https://logo/revolut.png');
      expect(server.richieste.last.uri.queryParameters['paese'], 'LT');
      expect(server.richieste.last.intestazioni.containsKey('x-gf-sfondo'), isFalse);

      final stato = await ponte.stato();
      expect(stato.configurato, isTrue);
      expect(stato.chiavePropria!.appId, 'app-1');
      expect(stato.ritorno, 'https://esempio/ritorno');

      final c = await ponte.collega(accountId: 'conto-1', banca: 'Revolut', paese: 'LT');
      expect((c.id, c.url), ('c1', 'https://banca/consenso'));
      expect(server.richieste.last.json, {'account_id': 'conto-1', 'banca': 'Revolut', 'paese': 'LT'});

      final lettura = await PonteBancaSupabase(client, inSfondo: true).movimenti(
        collegamentoId: 'c1',
        dal: DateTime(2026, 3, 5),
      );
      expect(lettura.contoBanca, 'uid-1');
      expect(lettura.transazioni, hasLength(1));
      expect(lettura.saldi.single['tipo'], 'ITAV');
      // giorno con gli zeri, nessun conto_banca se non c'e', lettura ad app chiusa segnalata
      expect(server.richieste.last.json, {'collegamento_id': 'c1', 'dal': '2026-03-05'});
      expect(server.richieste.last.intestazioni['x-gf-sfondo'], '1');
    });

    test('errori: funzione non pubblicata, errore del server, server irraggiungibile', () async {
      await entra();
      final ponte = PonteBancaSupabase(client);
      server.gestore = (r) => const Risposta(404, {'message': 'not found'});
      // lo stato di una funzione vecchia o assente vale "ristretta"
      expect((await ponte.stato()).configurato, isFalse);
      await expectLater(
        ponte.collegamenti(),
        throwsA(isA<ErroreBanca>().having((e) => e.stato, 'stato', 503).having((e) => e.nonConfigurato, 'nc', isTrue)),
      );

      server.gestore = (r) => const Risposta(500, {'errore': 'Enable Banking non risponde'});
      await expectLater(ponte.scollega('c1'), throwsA(isA<ErroreBanca>().having((e) => e.stato, 'stato', 500)));
      await expectLater(ponte.stato(), throwsA(isA<ErroreBanca>()), reason: 'un errore vero non si nasconde');

      await server.ferma();
      await expectLater(
        ponte.banche('IT'),
        throwsA(isA<ErroreBanca>().having((e) => e.stato, 'stato', 0)),
      );
    });
  });
}

const utenteServer = '11111111-1111-1111-1111-111111111111';
