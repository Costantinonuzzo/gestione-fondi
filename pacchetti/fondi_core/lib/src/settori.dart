import 'regole.dart' show normalizzaTesto;
import 'ricorrenze.dart';

/// Un settore di pagamenti abituali (es. "Luce, gas e acqua", "Auto e moto").
class Settore {
  const Settore(this.chiave, this.nome);
  final String chiave;
  final String nome;
}

/// Una voce di pagamento abituale dentro un settore: porta con se' il tipo di
/// scadenza, la categoria della tassonomia e la frequenza tipica.
class VoceSettore {
  const VoceSettore(
    this.chiave,
    this.nome, {
    required this.categoria,
    required this.tipo,
    this.frequenza = Frequenza.mensile,
    this.stimato = false,
    this.esempi,
  });

  /// Chiave stabile: settore e voce separati da un punto (es. "utenze.luce").
  final String chiave;
  final String nome;

  /// Chiave della categoria nella tassonomia (null = da scegliere).
  final String? categoria;

  /// Valore dell'enum recurrence_kind.
  final String tipo;
  final Frequenza frequenza;

  /// L'importo cambia di volta in volta (bollette, consumi).
  final bool stimato;

  /// Esempi mostrati sotto il nome (fornitori, casi tipici).
  final String? esempi;

  String get settore => chiave.substring(0, chiave.indexOf('.'));
  bool get entrata => categoria?.startsWith('entrata.') ?? settore == 'entrate';
}

/// Un fornitore riconoscibile dal testo dei movimenti.
class _Fornitore {
  const _Fornitore(this.nome, this.voce, this.parole, {this.minimoCent});
  final String nome;
  final String voce;

  /// Parole (anche piu' di una) che compaiono nella descrizione del movimento.
  final List<String> parole;

  /// Importo minimo (in valore assoluto) per distinguere, ad esempio,
  /// internet di casa (piu' caro) dalla SIM dello stesso operatore.
  final int? minimoCent;
}

class FornitoreRiconosciuto {
  const FornitoreRiconosciuto(this.nome, this.voce);
  final String nome;
  final VoceSettore voce;
}

const settori = <Settore>[
  Settore('casa', 'Casa, affitto e mutuo'),
  Settore('utenze', 'Luce, gas, acqua e rifiuti'),
  Settore('telefonia', 'Telefono e internet'),
  Settore('servizi_casa', 'Servizi per la casa'),
  Settore('veicoli', 'Auto e moto'),
  Settore('trasporti', 'Trasporti pubblici e sharing'),
  Settore('assicurazioni', 'Assicurazioni'),
  Settore('streaming', 'Streaming, musica e TV'),
  Settore('digitale', 'App, cloud e software'),
  Settore('altri_abbonamenti', 'Altri abbonamenti'),
  Settore('salute', 'Salute e cure'),
  Settore('sport', 'Sport e benessere'),
  Settore('figli', 'Figli e scuola'),
  Settore('famiglia', 'Famiglia e aiuto domestico'),
  Settore('animali', 'Animali'),
  Settore('istruzione', 'Studio e formazione'),
  Settore('tempo_libero', 'Tempo libero'),
  Settore('tasse', 'Tasse e tributi'),
  Settore('banca', 'Banca e carte'),
  Settore('prestiti', 'Prestiti e acquisti a rate'),
  Settore('risparmio', 'Risparmio e investimenti'),
  Settore('lavoro', 'Lavoro e partita IVA'),
  Settore('donazioni', 'Donazioni e associazioni'),
  Settore('entrate', 'Entrate fisse'),
  Settore('altro', 'Altre scadenze'),
];

/// Catalogo delle voci di pagamento abituali, nell'ordine in cui si mostrano.
const vociSettori = <VoceSettore>[
  // Casa
  VoceSettore('casa.affitto', 'Affitto', categoria: 'spesa.casa.abitazione.affitto', tipo: 'affitto'),
  VoceSettore('casa.mutuo', 'Rata del mutuo', categoria: 'spesa.casa.abitazione.rata_mutuo', tipo: 'mutuo'),
  VoceSettore(
    'casa.condominio',
    'Spese condominiali',
    categoria: 'spesa.casa.abitazione.spese_condominiali',
    tipo: 'altro',
    frequenza: Frequenza.trimestrale,
    stimato: true,
    esempi: 'rate dell\'amministratore',
  ),
  VoceSettore(
    'casa.arredamento_rate',
    'Mobili o elettrodomestici a rate',
    categoria: 'spesa.casa.arredamento.mobili',
    tipo: 'rata',
  ),
  // Utenze
  VoceSettore(
    'utenze.luce',
    'Luce',
    categoria: 'spesa.casa.utenze.energia_elettrica',
    tipo: 'bolletta',
    frequenza: Frequenza.bimestrale,
    stimato: true,
    esempi: 'Enel, A2A, Iren, Hera, Edison, Plenitude, Sorgenia',
  ),
  VoceSettore(
    'utenze.gas',
    'Gas',
    categoria: 'spesa.casa.utenze.gas',
    tipo: 'bolletta',
    frequenza: Frequenza.bimestrale,
    stimato: true,
    esempi: 'Eni, Enel, Hera, A2A, Iren',
  ),
  VoceSettore(
    'utenze.acqua',
    'Acqua',
    categoria: 'spesa.casa.utenze.acqua',
    tipo: 'bolletta',
    frequenza: Frequenza.trimestrale,
    stimato: true,
    esempi: 'gestore idrico del comune',
  ),
  VoceSettore(
    'utenze.tari',
    'Rifiuti (TARI)',
    categoria: 'spesa.casa.utenze.rifiuti_tari',
    tipo: 'tassa',
    frequenza: Frequenza.semestrale,
    esempi: 'tassa rifiuti del comune, in 2-4 rate',
  ),
  VoceSettore(
    'utenze.teleriscaldamento',
    'Teleriscaldamento',
    categoria: 'spesa.casa.utenze.teleriscaldamento',
    tipo: 'bolletta',
    stimato: true,
  ),
  VoceSettore(
    'utenze.riscaldamento',
    'Pellet, gasolio o GPL',
    categoria: 'spesa.casa.utenze.riscaldamento_pellet_gasolio_gpl',
    tipo: 'bolletta',
    frequenza: Frequenza.annuale,
    stimato: true,
    esempi: 'rifornimento del serbatoio o della stufa',
  ),
  // Telefono e internet
  VoceSettore(
    'telefonia.internet',
    'Internet di casa',
    categoria: 'spesa.casa.telecomunicazioni.internet_casa',
    tipo: 'abbonamento',
    esempi: 'fibra, ADSL o FWA: TIM, Fastweb, Vodafone, WindTre, Iliad',
  ),
  VoceSettore(
    'telefonia.mobile',
    'Cellulare (SIM)',
    categoria: 'spesa.casa.telecomunicazioni.telefonia_mobile',
    tipo: 'abbonamento',
    esempi: 'ho. Mobile, Iliad, Kena, Very, TIM, Vodafone',
  ),
  VoceSettore(
    'telefonia.fisso',
    'Telefono fisso',
    categoria: 'spesa.casa.telecomunicazioni.telefono_fisso',
    tipo: 'abbonamento',
  ),
  VoceSettore(
    'telefonia.smartphone',
    'Smartphone a rate',
    categoria: 'spesa.tecnologia.dispositivi.smartphone',
    tipo: 'rata',
    esempi: 'rate con l\'operatore o in negozio',
  ),
  // Servizi per la casa
  VoceSettore(
    'servizi_casa.pulizie',
    'Pulizie (impresa o servizio)',
    categoria: 'spesa.casa.manutenzione.pulizie',
    tipo: 'altro',
    frequenza: Frequenza.settimanale,
    esempi: 'Helpling, Batmaid',
  ),
  VoceSettore(
    'servizi_casa.giardiniere',
    'Giardiniere',
    categoria: 'spesa.casa.manutenzione.giardino',
    tipo: 'altro',
  ),
  VoceSettore(
    'servizi_casa.allarme',
    'Allarme e vigilanza',
    categoria: 'spesa.casa.manutenzione.allarme_e_vigilanza',
    tipo: 'abbonamento',
    esempi: 'Verisure, Securitas Direct',
  ),
  VoceSettore(
    'servizi_casa.caldaia',
    'Manutenzione caldaia',
    categoria: 'spesa.casa.manutenzione.caldaia_revisione',
    tipo: 'altro',
    frequenza: Frequenza.annuale,
    esempi: 'controllo annuale e bollino',
  ),
  // Auto e moto
  VoceSettore(
    'veicoli.rata_auto',
    'Rata auto o leasing',
    categoria: 'spesa.trasporti.auto.rata_auto_leasing',
    tipo: 'rata',
    esempi: 'finanziamento della concessionaria',
  ),
  VoceSettore(
    'veicoli.noleggio',
    'Noleggio a lungo termine',
    categoria: 'spesa.trasporti.auto.noleggio_lungo_termine',
    tipo: 'rata',
    esempi: 'Leasys, Ayvens, Arval',
  ),
  VoceSettore(
    'veicoli.bollo',
    'Bollo auto',
    categoria: 'spesa.trasporti.auto_fisse.bollo_auto',
    tipo: 'tassa',
    frequenza: Frequenza.annuale,
  ),
  VoceSettore(
    'veicoli.rc_auto',
    'Assicurazione RC auto',
    categoria: 'spesa.trasporti.auto_fisse.assicurazione_rc_auto',
    tipo: 'assicurazione',
    frequenza: Frequenza.annuale,
    esempi: 'Prima, Verti, Linear, Genertel, UnipolSai, Allianz',
  ),
  VoceSettore(
    'veicoli.kasko',
    'Furto, incendio e kasko',
    categoria: 'spesa.trasporti.auto_fisse.furto_incendio_kasko',
    tipo: 'assicurazione',
    frequenza: Frequenza.annuale,
  ),
  VoceSettore(
    'veicoli.revisione',
    'Revisione',
    categoria: 'spesa.trasporti.auto_fisse.revisione',
    tipo: 'altro',
    frequenza: Frequenza.biennale,
    esempi: 'ogni 2 anni (la prima dopo 4)',
  ),
  VoceSettore(
    'veicoli.tagliando',
    'Tagliando',
    categoria: 'spesa.trasporti.auto_fisse.tagliando',
    tipo: 'altro',
    frequenza: Frequenza.annuale,
    stimato: true,
  ),
  VoceSettore(
    'veicoli.gomme',
    'Cambio gomme',
    categoria: 'spesa.trasporti.auto_fisse.pneumatici',
    tipo: 'altro',
    frequenza: Frequenza.semestrale,
    stimato: true,
    esempi: 'estive e invernali',
  ),
  VoceSettore(
    'veicoli.telepass',
    'Telepass e pedaggi',
    categoria: 'spesa.trasporti.auto_uso.telepass',
    tipo: 'abbonamento',
    stimato: true,
    esempi: 'Telepass, UnipolMove',
  ),
  VoceSettore(
    'veicoli.parcheggio',
    'Abbonamento parcheggio o ZTL',
    categoria: 'spesa.trasporti.auto_uso.parcheggio',
    tipo: 'abbonamento',
    esempi: 'EasyPark, permesso residenti',
  ),
  VoceSettore(
    'veicoli.garage',
    'Garage o posto auto',
    categoria: 'spesa.casa.abitazione.garage_posto_auto',
    tipo: 'affitto',
    esempi: 'box in affitto',
  ),
  VoceSettore(
    'veicoli.ricarica',
    'Ricarica auto elettrica',
    categoria: 'spesa.trasporti.auto.ricarica_elettrica',
    tipo: 'abbonamento',
    stimato: true,
    esempi: 'Enel X Way, Be Charge, Ionity',
  ),
  VoceSettore(
    'veicoli.bollo_moto',
    'Bollo moto',
    categoria: 'spesa.trasporti.moto_bici.bollo_moto',
    tipo: 'tassa',
    frequenza: Frequenza.annuale,
  ),
  VoceSettore(
    'veicoli.assicurazione_moto',
    'Assicurazione moto o scooter',
    categoria: 'spesa.trasporti.moto_bici.assicurazione_moto',
    tipo: 'assicurazione',
    frequenza: Frequenza.annuale,
  ),
  // Trasporti pubblici
  VoceSettore(
    'trasporti.bus_metro',
    'Abbonamento bus e metro',
    categoria: 'spesa.trasporti.mezzi_pubblici.abbonamento_bus_metro',
    tipo: 'abbonamento',
    esempi: 'ATM, ATAC, GTT, TPER',
  ),
  VoceSettore(
    'trasporti.treno',
    'Abbonamento treno',
    categoria: 'spesa.trasporti.mezzi_pubblici.abbonamento_treno',
    tipo: 'abbonamento',
    esempi: 'Trenitalia, Trenord, Italo',
  ),
  VoceSettore(
    'trasporti.sharing',
    'Sharing (bici, monopattino, auto)',
    categoria: 'spesa.trasporti.mezzi_pubblici.sharing_auto_bici_monopattino',
    tipo: 'abbonamento',
    stimato: true,
    esempi: 'BikeMi, Lime, Dott, Zity',
  ),
  // Assicurazioni
  VoceSettore(
    'assicurazioni.casa',
    'Assicurazione casa',
    categoria: 'spesa.casa.assicurazione_casa.multirischi_abitazione',
    tipo: 'assicurazione',
    frequenza: Frequenza.annuale,
    esempi: 'multirischi abitazione',
  ),
  VoceSettore(
    'assicurazioni.incendio',
    'Incendio e scoppio (del mutuo)',
    categoria: 'spesa.casa.assicurazione_casa.incendio_scoppio',
    tipo: 'assicurazione',
    frequenza: Frequenza.annuale,
  ),
  VoceSettore(
    'assicurazioni.rc_famiglia',
    'RC capofamiglia',
    categoria: 'spesa.casa.assicurazione_casa.rc_capofamiglia',
    tipo: 'assicurazione',
    frequenza: Frequenza.annuale,
  ),
  VoceSettore(
    'assicurazioni.tutela_legale',
    'Tutela legale',
    categoria: 'spesa.casa.assicurazione_casa.tutela_legale',
    tipo: 'assicurazione',
    frequenza: Frequenza.annuale,
  ),
  VoceSettore(
    'assicurazioni.vita',
    'Vita o TCM',
    categoria: 'spesa.finanza.assicurazioni_vita.vita_tcm',
    tipo: 'assicurazione',
    frequenza: Frequenza.annuale,
    esempi: 'temporanea caso morte',
  ),
  VoceSettore(
    'assicurazioni.infortuni',
    'Infortuni',
    categoria: 'spesa.finanza.assicurazioni_vita.infortuni',
    tipo: 'assicurazione',
    frequenza: Frequenza.annuale,
  ),
  VoceSettore(
    'assicurazioni.sanitaria',
    'Polizza sanitaria',
    categoria: 'spesa.salute.assicurazione_sanitaria.polizza_sanitaria',
    tipo: 'assicurazione',
    frequenza: Frequenza.annuale,
    esempi: 'UniSalute, RBM, polizze dentali',
  ),
  VoceSettore(
    'assicurazioni.fondo_sanitario',
    'Fondo sanitario integrativo',
    categoria: 'spesa.salute.assicurazione_sanitaria.fondo_sanitario_integrativo',
    tipo: 'assicurazione',
    frequenza: Frequenza.annuale,
    esempi: 'Metasalute, FASI',
  ),
  VoceSettore(
    'assicurazioni.viaggio',
    'Assicurazione viaggio annuale',
    categoria: 'spesa.tempo_libero.viaggi.assicurazione_viaggio',
    tipo: 'assicurazione',
    frequenza: Frequenza.annuale,
    esempi: 'Heymondo, Allianz Travel',
  ),
  // Streaming, musica e TV
  VoceSettore(
    'streaming.video',
    'Film e serie TV',
    categoria: 'spesa.abbonamenti.streaming.video_streaming',
    tipo: 'abbonamento',
    esempi: 'Netflix, Disney+, Prime Video, Paramount+, Apple TV+',
  ),
  VoceSettore(
    'streaming.pay_tv',
    'Pay TV e sport',
    categoria: 'spesa.abbonamenti.streaming.pay_tv_e_sport',
    tipo: 'abbonamento',
    esempi: 'Sky, NOW, DAZN, TIMVISION',
  ),
  VoceSettore(
    'streaming.musica',
    'Musica',
    categoria: 'spesa.abbonamenti.streaming.musica',
    tipo: 'abbonamento',
    esempi: 'Spotify, Apple Music, YouTube Music, Amazon Music',
  ),
  VoceSettore(
    'streaming.giornali',
    'Giornali e riviste',
    categoria: 'spesa.abbonamenti.streaming.giornali_e_riviste',
    tipo: 'abbonamento',
    esempi: 'Corriere, Repubblica, Il Post, Il Sole 24 Ore',
  ),
  VoceSettore(
    'streaming.audiolibri',
    'Audiolibri ed ebook',
    categoria: 'spesa.abbonamenti.streaming.audiolibri',
    tipo: 'abbonamento',
    esempi: 'Audible, Storytel, Kindle Unlimited',
  ),
  VoceSettore(
    'streaming.gaming',
    'Videogiochi in abbonamento',
    categoria: 'spesa.abbonamenti.streaming.gaming_online',
    tipo: 'abbonamento',
    esempi: 'PlayStation Plus, Xbox Game Pass, Nintendo Switch Online',
  ),
  // App, cloud e software
  VoceSettore(
    'digitale.cloud',
    'Spazio cloud',
    categoria: 'spesa.abbonamenti.software.archiviazione_cloud',
    tipo: 'abbonamento',
    esempi: 'iCloud, Google One, Dropbox, OneDrive',
  ),
  VoceSettore(
    'digitale.software',
    'Software e produttivita\'',
    categoria: 'spesa.abbonamenti.software.software',
    tipo: 'abbonamento',
    esempi: 'Microsoft 365, Adobe, Canva, Notion',
  ),
  VoceSettore(
    'digitale.ia',
    'Intelligenza artificiale',
    categoria: 'spesa.abbonamenti.software.servizi_ia',
    tipo: 'abbonamento',
    esempi: 'ChatGPT, Claude, Gemini, Perplexity',
  ),
  VoceSettore(
    'digitale.app',
    'Abbonamenti negli store',
    categoria: 'spesa.abbonamenti.software.app',
    tipo: 'abbonamento',
    esempi: 'App Store e Google Play',
  ),
  VoceSettore(
    'digitale.sicurezza',
    'VPN, antivirus e password',
    categoria: 'spesa.abbonamenti.software.vpn',
    tipo: 'abbonamento',
    frequenza: Frequenza.annuale,
    esempi: 'NordVPN, Norton, 1Password',
  ),
  VoceSettore(
    'digitale.hosting',
    'Domini, hosting e PEC',
    categoria: 'spesa.abbonamenti.software.domini_e_hosting',
    tipo: 'abbonamento',
    frequenza: Frequenza.annuale,
    esempi: 'Aruba, Register.it, OVH',
  ),
  // Altri abbonamenti
  VoceSettore(
    'altri_abbonamenti.prime',
    'Amazon Prime',
    categoria: 'spesa.abbonamenti.altri_abbonamenti.abbonamenti_spedizioni',
    tipo: 'abbonamento',
    frequenza: Frequenza.annuale,
  ),
  VoceSettore(
    'altri_abbonamenti.club',
    'Consegne, box e club',
    categoria: 'spesa.abbonamenti.altri_abbonamenti.box_e_club',
    tipo: 'abbonamento',
    esempi: 'Glovo Prime, Deliveroo Plus, Uber One, HelloFresh',
  ),
  VoceSettore(
    'altri_abbonamenti.associazioni',
    'Tessere e circoli',
    categoria: 'spesa.abbonamenti.altri_abbonamenti.associazioni',
    tipo: 'abbonamento',
    frequenza: Frequenza.annuale,
    esempi: 'ACI, Touring Club, circoli',
  ),
  // Salute
  VoceSettore(
    'salute.farmaci',
    'Farmaci abituali',
    categoria: 'spesa.salute.farmacia.farmaci',
    tipo: 'altro',
    stimato: true,
  ),
  VoceSettore(
    'salute.lenti',
    'Lenti a contatto',
    categoria: 'spesa.salute.farmacia.lenti_a_contatto',
    tipo: 'altro',
    frequenza: Frequenza.trimestrale,
  ),
  VoceSettore(
    'salute.psicologo',
    'Psicologo o psicoterapia',
    categoria: 'spesa.salute.spese_mediche.psicologo',
    tipo: 'altro',
    frequenza: Frequenza.settimanale,
    esempi: 'anche online: Unobravo, Serenis',
  ),
  VoceSettore(
    'salute.fisioterapia',
    'Fisioterapia',
    categoria: 'spesa.salute.spese_mediche.fisioterapia',
    tipo: 'altro',
    frequenza: Frequenza.settimanale,
  ),
  VoceSettore(
    'salute.dentista',
    'Dentista o apparecchio a rate',
    categoria: 'spesa.salute.spese_mediche.dentista',
    tipo: 'rata',
  ),
  VoceSettore(
    'salute.visite',
    'Visite di controllo',
    categoria: 'spesa.salute.spese_mediche.visite_specialistiche',
    tipo: 'altro',
    frequenza: Frequenza.annuale,
    stimato: true,
  ),
  // Sport e benessere
  VoceSettore(
    'sport.palestra',
    'Palestra',
    categoria: 'spesa.cura_persona.sport.palestra',
    tipo: 'abbonamento',
    esempi: 'McFIT, Virgin Active, Anytime Fitness, Wellhub',
  ),
  VoceSettore('sport.piscina', 'Piscina', categoria: 'spesa.cura_persona.sport.piscina', tipo: 'abbonamento'),
  VoceSettore(
    'sport.corsi',
    'Corsi sportivi',
    categoria: 'spesa.cura_persona.sport.corsi_sportivi',
    tipo: 'abbonamento',
    esempi: 'calcetto, danza, yoga, tennis, arti marziali',
  ),
  VoceSettore(
    'sport.parrucchiere',
    'Parrucchiere o barbiere',
    categoria: 'spesa.cura_persona.benessere.parrucchiere_barbiere',
    tipo: 'altro',
    stimato: true,
  ),
  VoceSettore(
    'sport.estetista',
    'Estetista',
    categoria: 'spesa.cura_persona.benessere.estetista',
    tipo: 'altro',
    stimato: true,
  ),
  // Figli e scuola
  VoceSettore('figli.nido', 'Asilo nido', categoria: 'spesa.famiglia.figli.asilo_nido', tipo: 'altro'),
  VoceSettore(
    'figli.retta',
    'Retta scolastica',
    categoria: 'spesa.famiglia.figli.retta_scolastica',
    tipo: 'altro',
  ),
  VoceSettore(
    'figli.mensa',
    'Mensa scolastica',
    categoria: 'spesa.famiglia.figli.mensa',
    tipo: 'altro',
    stimato: true,
  ),
  VoceSettore(
    'figli.baby_sitter',
    'Baby sitter',
    categoria: 'spesa.famiglia.figli.baby_sitter',
    tipo: 'altro',
    frequenza: Frequenza.settimanale,
    stimato: true,
  ),
  VoceSettore(
    'figli.attivita',
    'Attivita\' extrascolastiche',
    categoria: 'spesa.famiglia.figli.attivita_extrascolastiche',
    tipo: 'abbonamento',
    esempi: 'sport, musica, lingue',
  ),
  VoceSettore(
    'figli.paghetta',
    'Paghetta',
    categoria: 'spesa.famiglia.figli.paghetta',
    tipo: 'altro',
    frequenza: Frequenza.settimanale,
  ),
  // Famiglia e aiuto domestico
  VoceSettore(
    'famiglia.colf',
    'Colf',
    categoria: 'spesa.famiglia.familiari.collaboratrice_domestica_colf',
    tipo: 'altro',
  ),
  VoceSettore('famiglia.badante', 'Badante', categoria: 'spesa.famiglia.familiari.badante', tipo: 'altro'),
  VoceSettore(
    'famiglia.contributi',
    'Contributi INPS colf e badante',
    categoria: 'spesa.famiglia.familiari.contributi_colf_e_badante',
    tipo: 'tassa',
    frequenza: Frequenza.trimestrale,
  ),
  VoceSettore(
    'famiglia.mantenimento',
    'Assegno di mantenimento',
    categoria: 'spesa.famiglia.familiari.assegno_di_mantenimento',
    tipo: 'altro',
  ),
  VoceSettore(
    'famiglia.genitori',
    'Aiuto ai genitori',
    categoria: 'spesa.famiglia.familiari.aiuto_a_genitori',
    tipo: 'altro',
  ),
  // Animali
  VoceSettore(
    'animali.cibo',
    'Cibo per animali',
    categoria: 'spesa.animali.animali_domestici.cibo',
    tipo: 'altro',
    stimato: true,
    esempi: 'Zooplus, Arcaplanet, Isola dei Tesori',
  ),
  VoceSettore(
    'animali.veterinario',
    'Veterinario',
    categoria: 'spesa.animali.animali_domestici.veterinario',
    tipo: 'altro',
    frequenza: Frequenza.annuale,
    stimato: true,
    esempi: 'vaccini e controlli, piani salute',
  ),
  VoceSettore(
    'animali.assicurazione',
    'Assicurazione animali',
    categoria: 'spesa.animali.animali_domestici.assicurazione_animali',
    tipo: 'assicurazione',
    frequenza: Frequenza.annuale,
  ),
  VoceSettore(
    'animali.toelettatura',
    'Toelettatura',
    categoria: 'spesa.animali.animali_domestici.toelettatura',
    tipo: 'altro',
    stimato: true,
  ),
  // Studio e formazione
  VoceSettore(
    'istruzione.universita',
    'Tasse universitarie',
    categoria: 'spesa.istruzione.formazione.universita_tasse',
    tipo: 'tassa',
    frequenza: Frequenza.semestrale,
  ),
  VoceSettore(
    'istruzione.lingue',
    'Corso di lingue',
    categoria: 'spesa.istruzione.formazione.lingue',
    tipo: 'abbonamento',
    esempi: 'Babbel, Duolingo, Preply, British Council',
  ),
  VoceSettore(
    'istruzione.corsi',
    'Corsi e formazione online',
    categoria: 'spesa.istruzione.formazione.corsi',
    tipo: 'abbonamento',
    esempi: 'Coursera, Udemy, LinkedIn Learning',
  ),
  // Tempo libero
  VoceSettore(
    'tempo_libero.stadio',
    'Abbonamento allo stadio',
    categoria: 'spesa.tempo_libero.svago.eventi_sportivi',
    tipo: 'abbonamento',
    frequenza: Frequenza.annuale,
  ),
  VoceSettore(
    'tempo_libero.cinema',
    'Abbonamento al cinema',
    categoria: 'spesa.tempo_libero.svago.cinema',
    tipo: 'abbonamento',
    esempi: 'UCI, The Space',
  ),
  VoceSettore(
    'tempo_libero.musei',
    'Tessera musei e teatro',
    categoria: 'spesa.tempo_libero.svago.musei',
    tipo: 'abbonamento',
    frequenza: Frequenza.annuale,
  ),
  VoceSettore(
    'tempo_libero.hobby',
    'Hobby e corsi (musica, arte)',
    categoria: 'spesa.tempo_libero.svago.hobby',
    tipo: 'abbonamento',
  ),
  // Tasse e tributi
  VoceSettore(
    'tasse.imu',
    'IMU',
    categoria: 'spesa.tasse.imposte.imu',
    tipo: 'tassa',
    frequenza: Frequenza.semestrale,
    esempi: 'acconto a giugno, saldo a dicembre',
  ),
  VoceSettore(
    'tasse.canone_rai',
    'Canone RAI',
    categoria: 'spesa.tasse.canoni_tributi.canone_rai',
    tipo: 'tassa',
    frequenza: Frequenza.annuale,
    esempi: 'se non e\' nella bolletta della luce',
  ),
  VoceSettore(
    'tasse.irpef',
    'IRPEF: saldo e acconti',
    categoria: 'spesa.tasse.imposte.irpef_saldo_e_acconti',
    tipo: 'tassa',
    frequenza: Frequenza.semestrale,
    stimato: true,
  ),
  VoceSettore(
    'tasse.f24',
    'Altri pagamenti F24',
    categoria: 'spesa.tasse.imposte.f24',
    tipo: 'tassa',
    frequenza: Frequenza.annuale,
    stimato: true,
  ),
  VoceSettore(
    'tasse.bollo_conto',
    'Imposta di bollo su conti e titoli',
    categoria: 'spesa.tasse.imposte.imposta_di_bollo_conti_titoli',
    tipo: 'tassa',
    frequenza: Frequenza.trimestrale,
  ),
  VoceSettore(
    'tasse.commercialista',
    'Commercialista',
    categoria: 'spesa.tasse.professionisti.commercialista',
    tipo: 'altro',
    frequenza: Frequenza.trimestrale,
  ),
  VoceSettore(
    'tasse.caf',
    'CAF e dichiarazione 730',
    categoria: 'spesa.tasse.professionisti.caf_730',
    tipo: 'altro',
    frequenza: Frequenza.annuale,
  ),
  // Banca e carte
  VoceSettore(
    'banca.canone_conto',
    'Canone del conto',
    categoria: 'spesa.finanza.costi_bancari.canone_conto',
    tipo: 'abbonamento',
    esempi: 'piano Revolut Premium o Metal, conto in banca',
  ),
  VoceSettore(
    'banca.canone_carta',
    'Canone della carta',
    categoria: 'spesa.finanza.costi_bancari.canone_carta',
    tipo: 'abbonamento',
    frequenza: Frequenza.annuale,
  ),
  // Prestiti e rate
  VoceSettore(
    'prestiti.personale',
    'Prestito personale',
    categoria: 'spesa.finanza.debiti.rata_prestito_personale',
    tipo: 'rata',
    esempi: 'Findomestic, Agos, Compass, Cofidis, Younited',
  ),
  VoceSettore(
    'prestiti.quinto',
    'Cessione del quinto',
    categoria: 'spesa.finanza.debiti.cessione_del_quinto',
    tipo: 'rata',
  ),
  VoceSettore(
    'prestiti.rate',
    'Acquisti a rate',
    categoria: 'spesa.finanza.debiti.finanziamento_a_rate',
    tipo: 'rata',
    esempi: 'Klarna, Scalapay, PayPal in 3 rate',
  ),
  VoceSettore(
    'prestiti.revolving',
    'Carta revolving',
    categoria: 'spesa.finanza.debiti.carta_revolving',
    tipo: 'rata',
    stimato: true,
  ),
  VoceSettore(
    'prestiti.privati',
    'Restituzione di un prestito a privati',
    categoria: 'spesa.finanza.debiti.restituzione_a_privati',
    tipo: 'rata',
  ),
  // Risparmio e investimenti
  VoceSettore(
    'risparmio.pac',
    'Piano di accumulo (PAC)',
    categoria: 'spesa.risparmio.accantonamenti.pac',
    tipo: 'altro',
    esempi: 'Trade Republic, Scalable, Moneyfarm',
  ),
  VoceSettore(
    'risparmio.fondo_pensione',
    'Fondo pensione',
    categoria: 'spesa.risparmio.accantonamenti.fondo_pensione',
    tipo: 'altro',
  ),
  VoceSettore(
    'risparmio.obiettivo',
    'Versamento per un obiettivo',
    categoria: 'spesa.risparmio.accantonamenti.versamento_obiettivo',
    tipo: 'altro',
  ),
  VoceSettore(
    'risparmio.salvadanaio',
    'Salvadanaio Revolut',
    categoria: 'spesa.risparmio.accantonamenti.salvadanaio_revolut',
    tipo: 'altro',
  ),
  VoceSettore(
    'risparmio.deposito',
    'Conto deposito',
    categoria: 'spesa.risparmio.accantonamenti.conto_deposito',
    tipo: 'altro',
  ),
  // Lavoro e partita IVA
  VoceSettore(
    'lavoro.inps',
    'Contributi INPS (partita IVA)',
    categoria: 'spesa.lavoro.spese_professionali.contributi_inps_partita_iva',
    tipo: 'tassa',
    frequenza: Frequenza.trimestrale,
  ),
  VoceSettore(
    'lavoro.albo',
    'Quota ordine o albo',
    categoria: 'spesa.lavoro.spese_professionali.ordine_professionale_albo',
    tipo: 'tassa',
    frequenza: Frequenza.annuale,
  ),
  VoceSettore(
    'lavoro.coworking',
    'Coworking',
    categoria: 'spesa.lavoro.spese_professionali.coworking',
    tipo: 'abbonamento',
  ),
  // Donazioni e associazioni
  VoceSettore(
    'donazioni.adozione',
    'Adozione a distanza',
    categoria: 'spesa.regali.donazioni.adozione_a_distanza',
    tipo: 'altro',
    esempi: 'ActionAid, Save the Children, SOS Villaggi dei Bambini',
  ),
  VoceSettore(
    'donazioni.ricorrente',
    'Donazione ricorrente',
    categoria: 'spesa.regali.donazioni.beneficenza',
    tipo: 'altro',
    esempi: 'Emergency, Medici Senza Frontiere, UNICEF, AIRC',
  ),
  VoceSettore(
    'donazioni.quote',
    'Quote associative',
    categoria: 'spesa.regali.donazioni.quote_associative',
    tipo: 'altro',
    frequenza: Frequenza.annuale,
  ),
  // Entrate fisse
  VoceSettore(
    'entrate.stipendio',
    'Stipendio',
    categoria: 'entrata.lavoro_dipendente.retribuzione.stipendio',
    tipo: 'stipendio',
  ),
  VoceSettore(
    'entrate.tredicesima',
    'Tredicesima',
    categoria: 'entrata.lavoro_dipendente.retribuzione.tredicesima',
    tipo: 'stipendio',
    frequenza: Frequenza.annuale,
  ),
  VoceSettore(
    'entrate.quattordicesima',
    'Quattordicesima',
    categoria: 'entrata.lavoro_dipendente.retribuzione.quattordicesima',
    tipo: 'stipendio',
    frequenza: Frequenza.annuale,
  ),
  VoceSettore(
    'entrate.pensione',
    'Pensione',
    categoria: 'entrata.stato_welfare.prestazioni.pensione',
    tipo: 'stipendio',
  ),
  VoceSettore(
    'entrate.compensi',
    'Compensi da clienti',
    categoria: 'entrata.lavoro_autonomo.compensi.fatture_incassate',
    tipo: 'altro',
    stimato: true,
    esempi: 'fatture ricorrenti, consulenze',
  ),
  VoceSettore(
    'entrate.assegno_unico',
    'Assegno unico figli',
    categoria: 'entrata.stato_welfare.prestazioni.assegno_unico',
    tipo: 'altro',
  ),
  VoceSettore(
    'entrate.affitto',
    'Affitto incassato',
    categoria: 'entrata.patrimonio.rendite.affitti_incassati',
    tipo: 'affitto',
  ),
  VoceSettore(
    'entrate.cointestato',
    'Versamento sul conto cointestato',
    categoria: 'entrata.famiglia_entrate.trasferimenti_familiari.versamento_sul_conto_cointestato',
    tipo: 'altro',
    esempi: 'la quota di ognuno per le spese comuni',
  ),
  VoceSettore(
    'entrate.mantenimento',
    'Mantenimento ricevuto',
    categoria: 'entrata.famiglia_entrate.trasferimenti_familiari.mantenimento_ricevuto',
    tipo: 'altro',
  ),
  VoceSettore(
    'entrate.altra',
    'Altra entrata fissa',
    categoria: 'entrata.altre_entrate.varie_entrate.varie',
    tipo: 'altro',
  ),
  // Altro
  VoceSettore('altro.generica', 'Altra spesa fissa', categoria: null, tipo: 'altro'),
];

/// Settore di ogni ramo della tassonomia: vale il prefisso piu' lungo.
const _settorePerRamo = <String, String>{
  'spesa.casa': 'casa',
  'spesa.casa.abitazione.garage_posto_auto': 'veicoli',
  'spesa.casa.utenze': 'utenze',
  'spesa.casa.telecomunicazioni': 'telefonia',
  'spesa.casa.manutenzione': 'servizi_casa',
  'spesa.casa.prodotti_casa': 'servizi_casa',
  'spesa.casa.assicurazione_casa': 'assicurazioni',
  'spesa.trasporti': 'veicoli',
  'spesa.trasporti.mezzi_pubblici': 'trasporti',
  'spesa.salute': 'salute',
  'spesa.salute.assicurazione_sanitaria': 'assicurazioni',
  'spesa.cura_persona': 'sport',
  'spesa.famiglia.figli': 'figli',
  'spesa.famiglia.familiari': 'famiglia',
  'spesa.animali': 'animali',
  'spesa.istruzione': 'istruzione',
  'spesa.tempo_libero': 'tempo_libero',
  'spesa.tempo_libero.viaggi.assicurazione_viaggio': 'assicurazioni',
  'spesa.abbonamenti.streaming': 'streaming',
  'spesa.abbonamenti.software': 'digitale',
  'spesa.abbonamenti.altri_abbonamenti': 'altri_abbonamenti',
  'spesa.tecnologia.dispositivi.smartphone': 'telefonia',
  'spesa.tasse': 'tasse',
  'spesa.finanza.costi_bancari': 'banca',
  'spesa.finanza.debiti': 'prestiti',
  'spesa.finanza.assicurazioni_vita': 'assicurazioni',
  'spesa.regali': 'donazioni',
  'spesa.lavoro': 'lavoro',
  'spesa.risparmio': 'risparmio',
  'entrata': 'entrate',
};

/// Settore quando la scadenza non ha una categoria: dal suo tipo.
const _settorePerTipo = <String, String>{
  'affitto': 'casa',
  'mutuo': 'casa',
  'bolletta': 'utenze',
  'abbonamento': 'altri_abbonamenti',
  'rata': 'prestiti',
  'assicurazione': 'assicurazioni',
  'tassa': 'tasse',
  'stipendio': 'entrate',
};

/// Fornitori riconoscibili. Vale il primo che corrisponde: i nomi piu'
/// specifici ("Enel X", "Unipol Move") stanno prima di quelli generici.
const _fornitori = <_Fornitore>[
  // Ricarica elettrica e pedaggi prima dei nomi di luce e assicurazioni
  _Fornitore('Enel X Way', 'veicoli.ricarica', ['enel x', 'enelx']),
  _Fornitore('Be Charge', 'veicoli.ricarica', ['be charge', 'becharge']),
  _Fornitore('Ionity', 'veicoli.ricarica', ['ionity']),
  _Fornitore('Tesla Supercharger', 'veicoli.ricarica', ['supercharger', 'tesla']),
  _Fornitore('Plenitude On The Road', 'veicoli.ricarica', ['plenitude on the road']),
  _Fornitore('Free To X', 'veicoli.ricarica', ['free to x']),
  _Fornitore('Telepass', 'veicoli.telepass', ['telepass']),
  _Fornitore('UnipolMove', 'veicoli.telepass', ['unipolmove', 'unipol move']),
  _Fornitore('Mooney Go', 'veicoli.telepass', ['mooney go', 'mooneygo', 'movea']),
  _Fornitore('EasyPark', 'veicoli.parcheggio', ['easypark', 'easy park', 'mycicero', 'parkappy']),
  // Luce e gas
  _Fornitore('Eni Plenitude', 'utenze.gas', ['eni gas e luce', 'eni gas']),
  _Fornitore('Plenitude', 'utenze.luce', ['plenitude', 'eni plenitude']),
  _Fornitore('Servizio Elettrico Nazionale', 'utenze.luce', ['servizio elettrico nazionale']),
  _Fornitore('Enel Energia', 'utenze.luce', ['enel energia', 'enel']),
  _Fornitore('A2A', 'utenze.luce', ['a2a']),
  _Fornitore('Iren', 'utenze.luce', ['iren']),
  _Fornitore('Acea Ato', 'utenze.acqua', ['acea ato', 'acea acqua']),
  _Fornitore('Acea Energia', 'utenze.luce', ['acea energia', 'acea']),
  _Fornitore('Hera', 'utenze.luce', ['hera comm', 'hera']),
  _Fornitore('Edison', 'utenze.luce', ['edison']),
  _Fornitore('Sorgenia', 'utenze.luce', ['sorgenia']),
  _Fornitore('Engie', 'utenze.luce', ['engie']),
  _Fornitore('Illumia', 'utenze.luce', ['illumia']),
  _Fornitore('Octopus Energy', 'utenze.luce', ['octopus energy', 'octopus']),
  _Fornitore('E.ON', 'utenze.luce', ['e on energia', 'eon energia', 'e on']),
  _Fornitore('Iberdrola', 'utenze.luce', ['iberdrola']),
  _Fornitore('Pulsee', 'utenze.luce', ['pulsee']),
  _Fornitore('Wekiwi', 'utenze.luce', ['wekiwi']),
  _Fornitore('Dolomiti Energia', 'utenze.luce', ['dolomiti energia']),
  _Fornitore('Estra', 'utenze.gas', ['estra']),
  _Fornitore('Alperia', 'utenze.luce', ['alperia']),
  _Fornitore('AGSM AIM', 'utenze.luce', ['agsm']),
  _Fornitore('Liquigas', 'utenze.riscaldamento', ['liquigas', 'butangas', 'pellet', 'gpl']),
  // Acqua e rifiuti
  _Fornitore('Acquedotto', 'utenze.acqua', [
    'acquedotto',
    'servizio idrico',
    'abbanoa',
    'smat',
    'publiacqua',
    'aqp',
    'gori',
    'acque veronesi',
    'acque spa',
    'metropolitana milanese',
    'mm spa',
    'abc napoli',
    'amap',
    'gaia spa',
  ]),
  _Fornitore('TARI', 'utenze.tari', ['tari', 'ta ri', 'tassa rifiuti', 'tares']),
  // Telefono e internet: stessi operatori per casa e SIM, si distingue dall'importo
  _Fornitore('ho. Mobile', 'telefonia.mobile', ['ho mobile', 'homobile']),
  _Fornitore('Kena Mobile', 'telefonia.mobile', ['kena']),
  _Fornitore('Very Mobile', 'telefonia.mobile', ['very mobile', 'verymobile']),
  _Fornitore('PosteMobile', 'telefonia.mobile', ['postemobile', 'poste mobile']),
  _Fornitore('CoopVoce', 'telefonia.mobile', ['coopvoce']),
  _Fornitore('Lycamobile', 'telefonia.mobile', ['lycamobile', 'spusu', 'digi mobil']),
  _Fornitore('Sky WiFi', 'telefonia.internet', ['sky wifi']),
  _Fornitore('TIM', 'telefonia.internet', ['tim', 'telecom italia'], minimoCent: 1800),
  _Fornitore('Fastweb', 'telefonia.internet', ['fastweb'], minimoCent: 1800),
  _Fornitore('Vodafone', 'telefonia.internet', ['vodafone'], minimoCent: 1800),
  _Fornitore('WindTre', 'telefonia.internet', ['windtre', 'wind tre', 'wind'], minimoCent: 1800),
  _Fornitore('Iliad', 'telefonia.internet', ['iliad'], minimoCent: 1500),
  _Fornitore('TIM', 'telefonia.mobile', ['tim', 'telecom italia']),
  _Fornitore('Fastweb', 'telefonia.mobile', ['fastweb']),
  _Fornitore('Vodafone', 'telefonia.mobile', ['vodafone']),
  _Fornitore('WindTre', 'telefonia.mobile', ['windtre', 'wind tre', 'wind']),
  _Fornitore('Iliad', 'telefonia.mobile', ['iliad']),
  _Fornitore('Tiscali', 'telefonia.internet', ['tiscali', 'eolo', 'linkem', 'starlink', 'open fiber']),
  // Streaming, musica e TV
  _Fornitore('Netflix', 'streaming.video', ['netflix']),
  _Fornitore('Disney+', 'streaming.video', ['disney plus', 'disneyplus', 'disney']),
  _Fornitore('Prime Video', 'streaming.video', ['prime video', 'primevideo']),
  _Fornitore('Paramount+', 'streaming.video', ['paramount']),
  _Fornitore('Apple TV+', 'streaming.video', ['apple tv']),
  _Fornitore('Crunchyroll', 'streaming.video', ['crunchyroll']),
  _Fornitore('Mediaset Infinity', 'streaming.video', ['mediaset infinity', 'infinity plus']),
  _Fornitore('Discovery+', 'streaming.video', ['discovery plus', 'discoveryplus']),
  _Fornitore('MUBI', 'streaming.video', ['mubi', 'rakuten tv', 'chili tv']),
  _Fornitore('YouTube Music', 'streaming.musica', ['youtube music', 'youtubemusic']),
  _Fornitore('YouTube Premium', 'streaming.video', ['youtube premium', 'youtube', 'youtubepremium']),
  _Fornitore('DAZN', 'streaming.pay_tv', ['dazn']),
  _Fornitore('NOW', 'streaming.pay_tv', ['now tv', 'nowtv', 'now entertainment']),
  _Fornitore('Sky', 'streaming.pay_tv', ['sky italia', 'sky']),
  _Fornitore('TIMVISION', 'streaming.pay_tv', ['timvision']),
  _Fornitore('Spotify', 'streaming.musica', ['spotify']),
  _Fornitore('Apple Music', 'streaming.musica', ['apple music']),
  _Fornitore('Amazon Music', 'streaming.musica', ['amazon music']),
  _Fornitore('Deezer', 'streaming.musica', ['deezer', 'tidal']),
  _Fornitore('Audible', 'streaming.audiolibri', ['audible']),
  _Fornitore('Storytel', 'streaming.audiolibri', ['storytel', 'kobo plus']),
  _Fornitore('Kindle Unlimited', 'streaming.audiolibri', ['kindle unlimited', 'kindle']),
  _Fornitore('Corriere della Sera', 'streaming.giornali', ['corriere della sera', 'corriere it']),
  _Fornitore('la Repubblica', 'streaming.giornali', ['la repubblica', 'repubblica it', 'gedi']),
  _Fornitore('Il Sole 24 Ore', 'streaming.giornali', ['sole 24 ore', 'ilsole24ore']),
  _Fornitore('Il Post', 'streaming.giornali', ['il post', 'ilpost']),
  _Fornitore('Giornali', 'streaming.giornali', [
    'gazzetta dello sport',
    'la stampa',
    'il fatto quotidiano',
    'internazionale it',
    'substack',
  ]),
  _Fornitore('PlayStation Plus', 'streaming.gaming', ['playstation', 'sony interactive', 'psn']),
  _Fornitore('Xbox Game Pass', 'streaming.gaming', ['xbox', 'game pass']),
  _Fornitore('Nintendo Switch Online', 'streaming.gaming', ['nintendo']),
  _Fornitore('Ubisoft+', 'streaming.gaming', ['ubisoft', 'ea play', 'geforce now']),
  // Altri abbonamenti (prima di "amazon" e "google")
  _Fornitore('Amazon Prime', 'altri_abbonamenti.prime', ['amazon prime', 'amzn prime', 'prime amazon']),
  _Fornitore('Glovo Prime', 'altri_abbonamenti.club', ['glovo prime']),
  _Fornitore('Deliveroo Plus', 'altri_abbonamenti.club', ['deliveroo plus']),
  _Fornitore('Uber One', 'altri_abbonamenti.club', ['uber one', 'just eat plus']),
  _Fornitore('HelloFresh', 'altri_abbonamenti.club', ['hellofresh', 'hello fresh']),
  _Fornitore('Touring Club', 'altri_abbonamenti.associazioni', ['touring club', 'tessera aci']),
  // App, cloud e software
  _Fornitore('iCloud', 'digitale.cloud', ['icloud']),
  _Fornitore('Google One', 'digitale.cloud', ['google one', 'google storage']),
  _Fornitore('Dropbox', 'digitale.cloud', ['dropbox', 'onedrive', 'pcloud']),
  _Fornitore('App Store', 'digitale.app', ['apple com bill', 'apple com', 'app store']),
  _Fornitore('Google Play', 'digitale.app', ['google play']),
  _Fornitore('Microsoft 365', 'digitale.software', ['microsoft 365', 'office 365', 'microsoft', 'msft']),
  _Fornitore('Adobe', 'digitale.software', ['adobe']),
  _Fornitore('Canva', 'digitale.software', ['canva', 'notion', 'evernote', 'github']),
  _Fornitore('ChatGPT', 'digitale.ia', ['openai', 'chatgpt']),
  _Fornitore('Claude', 'digitale.ia', ['anthropic', 'claude ai']),
  _Fornitore('Perplexity', 'digitale.ia', ['perplexity', 'midjourney']),
  _Fornitore('NordVPN', 'digitale.sicurezza', [
    'nordvpn',
    'expressvpn',
    'surfshark',
    'proton',
    'norton',
    'mcafee',
    'kaspersky',
    'bitdefender',
    'avast',
    '1password',
    'bitwarden',
    'lastpass',
    'dashlane',
  ]),
  _Fornitore('Aruba', 'digitale.hosting', [
    'aruba',
    'register it',
    'ovh',
    'godaddy',
    'siteground',
    'hostinger',
    'ionos',
    'netsons',
    'namecheap',
    'squarespace',
    'legalmail',
    'infocert',
    'namirial',
  ]),
  // Auto e moto
  _Fornitore('Leasys', 'veicoli.noleggio', [
    'leasys',
    'ayvens',
    'ald automotive',
    'leaseplan',
    'arval',
    'drivalia',
    'free2move lease',
  ]),
  _Fornitore('Finanziamento auto', 'veicoli.rata_auto', [
    'fca bank',
    'ca auto bank',
    'stellantis financial',
    'volkswagen bank',
    'vw bank',
    'bmw bank',
    'mercedes benz financial',
    'toyota financial',
    'mobilize financial',
    'rci banque',
    'santander consumer',
  ]),
  _Fornitore('Bollo auto', 'veicoli.bollo', ['bollo auto', 'tassa automobilistica']),
  _Fornitore('Caldaia', 'servizi_casa.caldaia', ['caldaia', 'bollino blu']),
  _Fornitore('Revisione', 'veicoli.revisione', ['revisione', 'motorizzazione']),
  _Fornitore('Tagliando', 'veicoli.tagliando', ['tagliando']),
  _Fornitore('Gommista', 'veicoli.gomme', ['gommista', 'pneumatici']),
  _Fornitore('Poste Assicura', 'assicurazioni.casa', ['poste assicura']),
  _Fornitore(
      'UniSalute', 'assicurazioni.sanitaria', ['unisalute', 'rbm salute', 'rbm', 'previmedical', 'caspie']),
  _Fornitore('Fondo sanitario', 'assicurazioni.fondo_sanitario', ['metasalute', 'fasi', 'fasdac']),
  _Fornitore('Heymondo', 'assicurazioni.viaggio', ['heymondo', 'allianz travel', 'europ assistance']),
  _Fornitore('Assicurazione auto', 'veicoli.rc_auto', [
    'prima assicurazioni',
    'prima it',
    'verti',
    'linear',
    'genertel',
    'genialloyd',
    'conte it',
    'zurich connect',
    'allianz direct',
    'quixa',
    'direct line',
    'unipolsai',
    'unipol',
    'generali',
    'allianz',
    'axa',
    'reale mutua',
    'cattolica assicurazioni',
    'vittoria assicurazioni',
    'sara assicurazioni',
    'itas',
    'helvetia',
    'groupama',
    'zurich',
  ]),
  // Trasporti pubblici e sharing
  _Fornitore('Trasporto pubblico', 'trasporti.bus_metro', [
    'atm milano',
    'atac',
    'gtt',
    'tper',
    'actv',
    'cotral',
    'ataf',
    'amat palermo',
    'anm napoli',
    'amt genova',
    'busitalia',
  ]),
  _Fornitore('Trenitalia', 'trasporti.treno', ['trenitalia', 'trenord', 'italotreno', 'italo treno', 'ntv']),
  _Fornitore('Sharing', 'trasporti.sharing', [
    'bikemi',
    'lime',
    'ridedott',
    'share now',
    'zity',
    'sharengo',
    'free2move',
  ]),
  // Servizi per la casa
  _Fornitore('Verisure', 'servizi_casa.allarme', [
    'verisure',
    'securitas direct',
    'sicuritalia',
    'ivri',
    'mondialpol',
  ]),
  _Fornitore('Helpling', 'servizi_casa.pulizie', ['helpling', 'batmaid']),
  // Salute e sport
  _Fornitore('Unobravo', 'salute.psicologo', ['unobravo', 'serenis', 'psicologo', 'psicoterapia']),
  _Fornitore('Fisioterapia', 'salute.fisioterapia', ['fisioterapia', 'fisioterapista']),
  _Fornitore('Palestra', 'sport.palestra', [
    'mcfit',
    'virgin active',
    'anytime fitness',
    'fitactive',
    'fit active',
    'getfit',
    'wellhub',
    'gympass',
    'urban sports club',
    'palestra',
    'fitness',
  ]),
  _Fornitore('Piscina', 'sport.piscina', ['piscina']),
  _Fornitore('Parrucchiere', 'sport.parrucchiere', ['parrucchiere', 'barbiere', 'barber']),
  _Fornitore('Estetista', 'sport.estetista', ['estetista', 'centro estetico']),
  // Figli
  _Fornitore('Asilo nido', 'figli.nido', ['asilo nido', 'asilo']),
  _Fornitore('Mensa scolastica', 'figli.mensa', ['mensa scolastica', 'refezione']),
  _Fornitore('Baby sitter', 'figli.baby_sitter', ['baby sitter', 'babysitter', 'sitly', 'yoopies']),
  _Fornitore('Paghetta', 'figli.paghetta', ['paghetta']),
  // Animali
  _Fornitore('Zooplus', 'animali.cibo', [
    'zooplus',
    'arcaplanet',
    'isola dei tesori',
    'maxi zoo',
    'maxizoo',
    'bitiba',
  ]),
  _Fornitore('Veterinario', 'animali.veterinario', ['veterinario', 'veterinaria']),
  _Fornitore('Toelettatura', 'animali.toelettatura', ['toelettatura']),
  // Studio
  _Fornitore('Corso di lingue', 'istruzione.lingue', [
    'babbel',
    'duolingo',
    'preply',
    'italki',
    'busuu',
    'wall street english',
    'british council',
    'berlitz',
  ]),
  _Fornitore('Corsi online', 'istruzione.corsi', [
    'coursera',
    'udemy',
    'linkedin learning',
    'masterclass',
    'skillshare',
  ]),
  _Fornitore('Universita\'', 'istruzione.universita', [
    'universita',
    'ateneo',
    'politecnico',
    'pegaso',
    'ecampus',
    'mercatorum',
    'uninettuno',
  ]),
  // Tempo libero
  _Fornitore('Cinema', 'tempo_libero.cinema', ['uci cinemas', 'the space cinema', 'cinemapass']),
  _Fornitore('Tessera musei', 'tempo_libero.musei', ['abbonamento musei', 'tessera musei']),
  // Tasse
  _Fornitore('IMU', 'tasse.imu', ['imu']),
  _Fornitore('Canone RAI', 'tasse.canone_rai', ['canone rai', 'canone tv']),
  _Fornitore('Imposta di bollo', 'tasse.bollo_conto', ['imposta di bollo']),
  _Fornitore('F24', 'tasse.f24', ['agenzia delle entrate', 'agenzia entrate', 'f24']),
  _Fornitore('Commercialista', 'tasse.commercialista', ['commercialista']),
  _Fornitore('CAF', 'tasse.caf', ['caf']),
  // Banca
  _Fornitore('Piano Revolut', 'banca.canone_conto', [
    'piano premium',
    'piano metal',
    'piano plus',
    'piano ultra',
    'revolut premium',
    'revolut metal',
    'revolut plus',
    'revolut ultra',
    'plan fee',
    'canone conto',
    'canone mensile',
  ]),
  _Fornitore('Canone carta', 'banca.canone_carta', ['canone carta', 'quota annuale carta']),
  // Prestiti e rate
  _Fornitore('Cessione del quinto', 'prestiti.quinto', ['cessione del quinto', 'ibl banca']),
  _Fornitore('Prestito', 'prestiti.personale', [
    'findomestic',
    'agos',
    'compass',
    'cofidis',
    'younited',
    'fiditalia',
    'deutsche bank easy',
    'sella personal credit',
    'creditis',
  ]),
  _Fornitore('Klarna', 'prestiti.rate', ['klarna', 'scalapay', 'pay in 3', 'pagodil', 'heidipay', 'soisy']),
  // Risparmio
  _Fornitore('Piano di accumulo', 'risparmio.pac', [
    'trade republic',
    'scalable capital',
    'scalable',
    'moneyfarm',
    'directa',
    'piano di accumulo',
    'pac',
  ]),
  _Fornitore('Fondo pensione', 'risparmio.fondo_pensione', [
    'fondo pensione',
    'previdenza complementare',
    'cometa',
    'secondapensione',
  ]),
  // Lavoro
  _Fornitore('Coworking', 'lavoro.coworking', ['coworking', 'regus', 'talent garden', 'copernico']),
  _Fornitore('Ordine professionale', 'lavoro.albo', ['ordine dei', 'albo']),
  // Donazioni
  _Fornitore('Adozione a distanza', 'donazioni.adozione', [
    'actionaid',
    'save the children',
    'sos villaggi',
    'world vision',
    'plan international',
    'avsi',
    'adozione a distanza',
  ]),
  _Fornitore('Donazione', 'donazioni.ricorrente', [
    'emergency',
    'medici senza frontiere',
    'msf',
    'unicef',
    'wwf',
    'airc',
    'telethon',
    'amnesty',
    'greenpeace',
    'lega del filo d oro',
    'croce rossa',
    'lilt',
    'fondazione veronesi',
  ]),
  _Fornitore('Quota associativa', 'donazioni.quote', ['quota associativa', 'tesseramento']),
  // Entrate (valgono solo per i soldi in arrivo) e voci di casa e famiglia
  _Fornitore('Stipendio', 'entrate.stipendio', [
    'stipendio',
    'emolumenti',
    'competenze',
    'retribuzione',
    'cedolino',
    'salary',
    'payroll',
  ]),
  _Fornitore('Tredicesima', 'entrate.tredicesima', ['tredicesima']),
  _Fornitore('Quattordicesima', 'entrate.quattordicesima', ['quattordicesima']),
  _Fornitore('Assegno unico', 'entrate.assegno_unico', ['assegno unico']),
  _Fornitore('Pensione', 'entrate.pensione', ['pensione', 'inps']),
  _Fornitore('Contributi INPS', 'lavoro.inps', ['inps']),
  _Fornitore('Affitto', 'entrate.affitto', ['affitto', 'canone locazione', 'locazione']),
  _Fornitore('Affitto', 'casa.affitto', ['affitto', 'canone locazione', 'locazione']),
  _Fornitore('Mutuo', 'casa.mutuo', ['rata mutuo', 'mutuo']),
  _Fornitore('Condominio', 'casa.condominio', ['condominio', 'condominiale', 'condominiali']),
  _Fornitore('Garage', 'veicoli.garage', ['garage', 'box auto', 'posto auto']),
  _Fornitore('Mantenimento', 'entrate.mantenimento', ['mantenimento']),
  _Fornitore('Mantenimento', 'famiglia.mantenimento', ['mantenimento']),
];

final _perChiave = {for (final v in vociSettori) v.chiave: v};
final _perCategoria = <String, VoceSettore>{
  for (final v in vociSettori.reversed)
    if (v.categoria != null) v.categoria!: v,
};
final _settori = {for (final s in settori) s.chiave: s};

Settore settore(String chiave) => _settori[chiave] ?? _settori['altro']!;

VoceSettore? voceSettore(String chiave) => _perChiave[chiave];

List<VoceSettore> vociDelSettore(String chiaveSettore) => [
      for (final v in vociSettori)
        if (v.settore == chiaveSettore) v,
    ];

/// La voce del catalogo che usa esattamente questa categoria.
VoceSettore? voceDaCategoria(String? chiaveCategoria) =>
    chiaveCategoria == null ? null : _perCategoria[chiaveCategoria];

/// Settore di una scadenza: dalla categoria (ramo piu' specifico) o, se manca,
/// dal tipo. Le entrate stanno sempre in "Entrate fisse".
Settore settorePer({String? chiaveCategoria, String tipo = 'altro', bool entrata = false}) {
  if (entrata) return settore('entrate');
  if (chiaveCategoria != null) {
    var ramo = chiaveCategoria;
    while (true) {
      final s = _settorePerRamo[ramo];
      if (s != null) return settore(s);
      final punto = ramo.lastIndexOf('.');
      if (punto < 0) break;
      ramo = ramo.substring(0, punto);
    }
    return settore('altro');
  }
  return settore(_settorePerTipo[tipo] ?? 'altro');
}

List<String> _parole(String testo) => [
      for (final p in normalizzaTesto(testo).split(RegExp(r'[^a-z0-9]+')))
        if (p.isNotEmpty) p,
    ];

final _paroleFornitori = [
  for (final f in _fornitori) [for (final p in f.parole) ' ${_parole(p).join(' ')} '],
];

/// Riconosce il fornitore dal testo di un movimento o dal nome di una
/// scadenza. [importoCent] (negativo = uscita) o [entrata] servono a
/// distinguere stipendio e pensione dalle spese, e internet di casa dalla SIM.
FornitoreRiconosciuto? riconosciFornitore(String testo, {int? importoCent, bool? entrata}) {
  final parole = _parole(testo);
  if (parole.isEmpty) return null;
  final frase = ' ${parole.join(' ')} ';
  final inArrivo = importoCent == null ? entrata : importoCent > 0;
  for (var i = 0; i < _fornitori.length; i++) {
    final f = _fornitori[i];
    final voce = _perChiave[f.voce]!;
    if (inArrivo != null && voce.entrata != inArrivo) continue;
    if (inArrivo == null && voce.entrata) continue;
    if (f.minimoCent != null && importoCent != null && importoCent.abs() < f.minimoCent!) continue;
    if (_paroleFornitori[i].any(frase.contains)) return FornitoreRiconosciuto(f.nome, voce);
  }
  return null;
}

/// Voci del catalogo che corrispondono a una ricerca: per nome, esempi,
/// settore o nome di un fornitore (es. "netflix" trova "Film e serie TV").
List<VoceSettore> cercaVoci(String ricerca) {
  final cercate = _parole(ricerca);
  if (cercate.isEmpty) return vociSettori;
  final testi = <String, String>{
    for (final v in vociSettori)
      v.chiave: _parole('${v.nome} ${v.esempi ?? ''} ${settore(v.settore).nome}').join(' '),
  };
  for (var i = 0; i < _fornitori.length; i++) {
    final f = _fornitori[i];
    testi[f.voce] = '${testi[f.voce]} ${_parole(f.nome).join(' ')} ${_paroleFornitori[i].join(' ')}';
  }
  return [
    for (final v in vociSettori)
      if (cercate.every((c) => testi[v.chiave]!.split(' ').any((p) => p.startsWith(c)))) v,
  ];
}
