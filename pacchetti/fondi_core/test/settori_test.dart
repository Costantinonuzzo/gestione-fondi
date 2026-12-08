import 'dart:io';

import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

void main() {
  final seed = File('../../supabase/seed/categorie.sql').readAsStringSync();
  const tipi = {
    'abbonamento',
    'bolletta',
    'affitto',
    'mutuo',
    'rata',
    'assicurazione',
    'tassa',
    'stipendio',
    'altro',
  };

  test('ogni voce usa una categoria del seed, un tipo valido e un settore esistente', () {
    final chiavi = <String>{};
    final categorie = <String>{};
    for (final v in vociSettori) {
      expect(chiavi.add(v.chiave), isTrue, reason: 'voce duplicata ${v.chiave}');
      expect(settori.map((s) => s.chiave), contains(v.settore), reason: v.chiave);
      expect(tipi, contains(v.tipo), reason: v.chiave);
      if (v.categoria != null) {
        expect(seed, contains("'${v.categoria}', 3, "), reason: v.chiave);
        expect(categorie.add(v.categoria!), isTrue, reason: 'categoria usata due volte: ${v.categoria}');
        // la voce finisce nel settore in cui e' elencata
        expect(
          settorePer(chiaveCategoria: v.categoria, tipo: v.tipo, entrata: v.entrata).chiave,
          v.settore,
          reason: v.chiave,
        );
      }
    }
    expect(vociSettori.length, greaterThan(100));
    for (final s in settori) {
      expect(vociDelSettore(s.chiave), isNotEmpty, reason: s.chiave);
    }
  });

  test('settore dalla categoria, anche per i rami e le categorie personali', () {
    expect(settorePer(chiaveCategoria: 'spesa.casa.utenze').nome, 'Luce, gas, acqua e rifiuti');
    expect(settorePer(chiaveCategoria: 'spesa.casa.abitazione.garage_posto_auto').chiave, 'veicoli');
    expect(settorePer(chiaveCategoria: 'spesa.casa.abitazione.affitto').chiave, 'casa');
    expect(settorePer(chiaveCategoria: 'spesa.salute.assicurazione_sanitaria').chiave, 'assicurazioni');
    expect(settorePer(chiaveCategoria: 'spesa.alimentari.spesa.supermercato').chiave, 'altro');
    expect(settorePer(tipo: 'bolletta').chiave, 'utenze');
    expect(settorePer(tipo: 'altro').chiave, 'altro');
    expect(settorePer(chiaveCategoria: 'spesa.casa.utenze.gas', entrata: true).chiave, 'entrate');
    expect(voceDaCategoria('spesa.casa.utenze.gas')?.chiave, 'utenze.gas');
    expect(voceDaCategoria('spesa.casa.utenze'), isNull);
  });

  test('riconosce i fornitori dalle descrizioni dei movimenti', () {
    String? voce(String testo, [int? cent]) => riconosciFornitore(testo, importoCent: cent)?.voce.chiave;
    expect(voce('NETFLIX.COM', -1399), 'streaming.video');
    expect(voce('Spotify P2F4A1', -1199), 'streaming.musica');
    expect(voce('Enel Energia S.p.A.', -8540), 'utenze.luce');
    expect(voce('Enel X Way', -2500), 'veicoli.ricarica');
    expect(voce('Microsoft*Xbox Game Pass', -1299), 'streaming.gaming');
    expect(voce('Microsoft*365 Personal', -999), 'digitale.software');
    expect(voce('Apple.com/bill', -299), 'digitale.app');
    expect(voce('YouTube Music', -1099), 'streaming.musica');
    expect(voce('Amazon Prime*AB12', -499), 'altri_abbonamenti.prime');
    expect(voce('UnipolMove', -300), 'veicoli.telepass');
    expect(voce('UnipolSai Assicurazioni', -42000), 'veicoli.rc_auto');
    // stesso operatore: internet di casa o SIM a seconda dell'importo
    expect(voce('TIM S.p.A.', -2990), 'telefonia.internet');
    expect(voce('TIM S.p.A.', -799), 'telefonia.mobile');
    expect(voce('Iliad Italia', -999), 'telefonia.mobile');
    expect(voce('ho. mobile', -699), 'telefonia.mobile');
    // le parole valgono intere: "agosto" non e' Agos, "timvision" non e' TIM
    expect(voce('Bonifico agosto', -5000), isNull);
    expect(voce('TIMVISION', -999), 'streaming.pay_tv');
    // il verso conta: INPS in arrivo e' la pensione, in uscita i contributi
    expect(voce('INPS', 120000), 'entrate.pensione');
    expect(voce('INPS', -110000), 'lavoro.inps');
    expect(voce('Affitto dicembre', 65000), 'entrate.affitto');
    expect(voce('Affitto dicembre', -65000), 'casa.affitto');
    expect(voce('Stipendio novembre', 180000), 'entrate.stipendio');
    expect(voce('Supermercato Esempio', -4500), isNull);
    // senza importo: le entrate solo se richieste
    expect(riconosciFornitore('affitto')?.voce.chiave, 'casa.affitto');
    expect(riconosciFornitore('affitto', entrata: true)?.voce.chiave, 'entrate.affitto');
    expect(riconosciFornitore('netflix')?.nome, 'Netflix');
  });

  test('ricerca per nome, esempi, settore e fornitore', () {
    List<String> trova(String q) => [for (final v in cercaVoci(q)) v.chiave];
    expect(trova('netflix'), ['streaming.video']);
    expect(trova('bollo'), containsAll(['veicoli.bollo', 'veicoli.bollo_moto', 'tasse.bollo_conto']));
    expect(trova('luce'), contains('utenze.luce'));
    expect(trova('assic casa'), contains('assicurazioni.casa'));
    expect(trova(''), hasLength(vociSettori.length));
    expect(trova('xyzxyz'), isEmpty);
  });
}
