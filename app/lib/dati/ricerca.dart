import 'package:fondi_core/fondi_core.dart';

import 'archivio.dart';

/// Quali movimenti mostrare in base al tipo.
enum TipoCercato {
  uscite('Uscite'),
  entrate('Entrate'),
  giroconti('Giroconti');

  const TipoCercato(this.etichetta);
  final String etichetta;
}

const _nessuno = Object();

/// Filtri della ricerca avanzata nei movimenti. Tutti facoltativi: un movimento
/// compare se rispetta ogni filtro impostato.
class FiltroMovimenti {
  const FiltroMovimenti({
    this.testo = '',
    this.dal,
    this.al,
    this.minimoCent,
    this.massimoCent,
    this.tipo,
    this.accountId,
    this.categoryId,
    this.etichetta,
    this.soloConScontrino = false,
    this.soloDaCategorizzare = false,
  });

  /// Cerca in descrizione, descrizione della banca, categorie, conto, etichette e importo.
  final String testo;

  /// Giorni compresi.
  final DateTime? dal;
  final DateTime? al;

  /// Importo in valore assoluto, estremi compresi.
  final int? minimoCent;
  final int? massimoCent;
  final TipoCercato? tipo;
  final String? accountId;

  /// Categoria, sottocategorie comprese.
  final String? categoryId;

  /// Nome dell'etichetta (vale per tutti gli spazi, maiuscole a parte).
  final String? etichetta;
  final bool soloConScontrino;
  final bool soloDaCategorizzare;

  /// Quanti filtri della ricerca avanzata sono impostati (testo e "da categorizzare" esclusi).
  int get avanzati => [
    dal != null || al != null,
    minimoCent != null || massimoCent != null,
    tipo != null,
    accountId != null,
    categoryId != null,
    etichetta != null,
    soloConScontrino,
  ].where((x) => x).length;

  bool get vuoto => testo.isEmpty && !soloDaCategorizzare && avanzati == 0;

  FiltroMovimenti copia({
    String? testo,
    Object? dal = _nessuno,
    Object? al = _nessuno,
    Object? minimoCent = _nessuno,
    Object? massimoCent = _nessuno,
    Object? tipo = _nessuno,
    Object? accountId = _nessuno,
    Object? categoryId = _nessuno,
    Object? etichetta = _nessuno,
    bool? soloConScontrino,
    bool? soloDaCategorizzare,
  }) => FiltroMovimenti(
    testo: testo ?? this.testo,
    dal: identical(dal, _nessuno) ? this.dal : dal as DateTime?,
    al: identical(al, _nessuno) ? this.al : al as DateTime?,
    minimoCent: identical(minimoCent, _nessuno) ? this.minimoCent : minimoCent as int?,
    massimoCent: identical(massimoCent, _nessuno) ? this.massimoCent : massimoCent as int?,
    tipo: identical(tipo, _nessuno) ? this.tipo : tipo as TipoCercato?,
    accountId: identical(accountId, _nessuno) ? this.accountId : accountId as String?,
    categoryId: identical(categoryId, _nessuno) ? this.categoryId : categoryId as String?,
    etichetta: identical(etichetta, _nessuno) ? this.etichetta : etichetta as String?,
    soloConScontrino: soloConScontrino ?? this.soloConScontrino,
    soloDaCategorizzare: soloDaCategorizzare ?? this.soloDaCategorizzare,
  );

  /// Solo testo e "da categorizzare": toglie la ricerca avanzata.
  FiltroMovimenti senzaAvanzati() => FiltroMovimenti(testo: testo, soloDaCategorizzare: soloDaCategorizzare);

  bool corrisponde(VoceMovimento m, {AlberoCategorie? albero}) {
    if (soloDaCategorizzare && !m.daCategorizzare) return false;
    if (soloConScontrino && m.numeroScontrini == 0) return false;
    final giorno = DateTime(m.data.year, m.data.month, m.data.day);
    if (dal != null && giorno.isBefore(DateTime(dal!.year, dal!.month, dal!.day))) return false;
    if (al != null && giorno.isAfter(DateTime(al!.year, al!.month, al!.day))) return false;
    final importo = m.importoCent.abs();
    if (minimoCent != null && importo < minimoCent!) return false;
    if (massimoCent != null && importo > massimoCent!) return false;
    final tipoGiusto = switch (tipo) {
      null => true,
      TipoCercato.giroconti => m.giroconto,
      TipoCercato.uscite => !m.giroconto && m.importoCent < 0,
      TipoCercato.entrate => !m.giroconto && m.importoCent > 0,
    };
    if (!tipoGiusto) return false;
    if (accountId != null && m.accountId != accountId) return false;
    if (categoryId != null && !m.categoryIds.any((id) => _dentro(id, categoryId!, albero))) return false;
    if (etichetta != null) {
      final cercata = etichetta!.toLowerCase();
      if (!m.etichette.any((e) => e.toLowerCase() == cercata)) return false;
    }
    if (testo.isEmpty) return true;
    final q = normalizzaTesto(testo);
    return [
          m.descrizione,
          m.note ?? '',
          m.categorie,
          m.conto,
          ...m.etichette,
        ].any((t) => normalizzaTesto(t).contains(q)) ||
        formattaEuro(m.importoCent).contains(testo.trim());
  }

  /// [id] e' [cercata] o una sua sottocategoria.
  static bool _dentro(String id, String cercata, AlberoCategorie? albero) {
    if (id == cercata) return true;
    if (albero == null) return false;
    return albero.percorso(id).any((c) => c.id == cercata);
  }
}

/// Totali dei movimenti trovati, come nel cruscotto: giroconti esclusi, i rimborsi riducono le uscite.
class TotaliRicerca {
  TotaliRicerca(Iterable<VoceMovimento> movimenti) {
    for (final m in movimenti) {
      numero++;
      if (m.tipo == 'entrata') entrateCent += m.importoCent;
      if (m.tipo == 'uscita' || m.tipo == 'rimborso') usciteCent -= m.importoCent;
    }
  }

  int numero = 0;
  int entrateCent = 0;
  int usciteCent = 0;
}
