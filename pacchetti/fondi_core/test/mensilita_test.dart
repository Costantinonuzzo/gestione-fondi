import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

MovimentoStorico _entrata(String id, DateTime data, int cent, String descrizione) => MovimentoStorico(
      id: id,
      data: data,
      importoCent: cent,
      tipo: 'entrata',
      descrizione: descrizione,
      accountId: 'c',
      spaceId: 's',
    );

void main() {
  final oggi = DateTime(2026, 12, 9);
  final normali = [for (var m = 1; m <= 11; m++) (DateTime(2026, m, 27), 180000)];

  test('tredicesima nello stesso bonifico dello stipendio', () {
    final p = proponiMensilita(
      stipendioCent: 180000,
      inizioStipendio: DateTime(2025, 1, 27),
      pagamentiStipendio: [(DateTime(2025, 12, 18), 350000), ...normali],
      entrate: const [],
      oggi: oggi,
    );
    expect(p, hasLength(1));
    expect(p.single.tipo, MensilitaExtra.tredicesima);
    expect(p.single.trovata, isTrue);
    expect(p.single.insiemeAlloStipendio, isTrue);
    expect(p.single.importoCent, 170000);
    expect(p.single.data, DateTime(2025, 12, 18));
  });

  test('quattordicesima a parte, tredicesima stimata se non si trova', () {
    final p = proponiMensilita(
      stipendioCent: 180000,
      inizioStipendio: DateTime(2026, 1, 27),
      pagamentiStipendio: normali,
      entrate: [
        _entrata('q', DateTime(2026, 7, 10), 150000, 'Bonifico QUATTORDICESIMA 2026 AZIENDA ESEMPIO SPA'),
        _entrata('x', DateTime(2026, 7, 11), 5000, 'Rimborso'),
      ],
      oggi: oggi,
    );
    final perTipo = {for (final x in p) x.tipo: x};
    final q = perTipo[MensilitaExtra.quattordicesima]!;
    expect(q.trovata, isTrue);
    expect(q.insiemeAlloStipendio, isFalse);
    expect(q.movimenti, ['q']);
    expect(q.importoCent, 150000);
    final t = perTipo[MensilitaExtra.tredicesima]!;
    expect(t.trovata, isFalse);
    expect(t.importoCent, 180000);
    expect(t.data, DateTime(2026, 12, 27));
    // gia' presenti: nulla da proporre
    expect(
      proponiMensilita(
        stipendioCent: 180000,
        inizioStipendio: DateTime(2026, 1, 27),
        pagamentiStipendio: normali,
        entrate: const [],
        oggi: oggi,
        giaPresenti: {MensilitaExtra.tredicesima},
      ),
      isEmpty,
    );
  });

  test('mensilita\' riconosciuta dentro il bonifico dello stipendio', () {
    final pagamenti = [(DateTime(2025, 12, 18), 350000), (DateTime(2026, 1, 27), 180000)];
    expect(
      mensilitaNeiBonifici(
        attese: [DateTime(2025, 12, 20)],
        mensilitaCent: 170000,
        stipendioCent: 180000,
        pagamentiStipendio: pagamenti,
      ),
      [(DateTime(2025, 12, 18), 170000)],
    );
    // bonifico normale: non contiene la tredicesima
    expect(
      mensilitaNeiBonifici(
        attese: [DateTime(2026, 1, 20)],
        mensilitaCent: 170000,
        stipendioCent: 180000,
        pagamentiStipendio: pagamenti,
      ),
      isEmpty,
    );
    expect(eStipendio(chiaveCategoria: 'entrata.lavoro.stipendio.stipendio', nome: 'AZIENDA'), isTrue);
    expect(eStipendio(chiaveCategoria: null, nome: 'Pensione INPS'), isTrue);
    expect(eStipendio(chiaveCategoria: MensilitaExtra.tredicesima.categoria, nome: 'Tredicesima'), isFalse);
    expect(mensilitaDaCategoria('entrata.lavoro.mensilita_bonus.quattordicesima'),
        MensilitaExtra.quattordicesima);
  });
}
