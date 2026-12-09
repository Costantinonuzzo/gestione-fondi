/// Conti sui giorni di calendario che non risentono dell'ora legale.
///
/// Con le date locali, `b.difference(a).inDays` conta le ore: tra il 20 marzo
/// e il 5 aprile ci sono 16 giorni ma solo 15*24+23 ore, quindi risulterebbe 15.
/// Allo stesso modo `d.add(Duration(days: 1))` il giorno del cambio d'ora non
/// porta alla mezzanotte del giorno dopo. Qui si contano le date, non le ore.
library;

/// Giorni di calendario da [da] ad [a] (negativo se [a] viene prima).
int giorniTra(DateTime da, DateTime a) =>
    DateTime.utc(a.year, a.month, a.day).difference(DateTime.utc(da.year, da.month, da.day)).inDays;

/// Il giorno [n] giorni dopo [d] (prima, se negativo), a mezzanotte.
DateTime piuGiorni(DateTime d, int n) => DateTime(d.year, d.month, d.day + n);

/// Il giorno di [d], a mezzanotte.
DateTime soloGiorno(DateTime d) => DateTime(d.year, d.month, d.day);
