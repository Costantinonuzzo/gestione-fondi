// Tutto quello che serve ai test: i pacchetti dell'app e il banco di prova.

export 'dart:convert';
export 'dart:io';

export 'package:flutter/services.dart';
export 'package:flutter_test/flutter_test.dart';
export 'package:fondi_core/fondi_core.dart';
export 'package:gestione_fondi/dati/aggiornamenti.dart';
export 'package:gestione_fondi/dati/archivio.dart';
export 'package:gestione_fondi/dati/banca.dart';
export 'package:gestione_fondi/dati/blocco.dart';
export 'package:gestione_fondi/comune/conti.dart';
export 'package:gestione_fondi/comune/grafici.dart';
export 'package:gestione_fondi/dati/coppia.dart';
export 'package:gestione_fondi/dati/interessi_deposito.dart';
export 'package:gestione_fondi/dati/mutui.dart';
export 'package:gestione_fondi/dati/letture.dart';
export 'package:gestione_fondi/dati/lettura_scontrini.dart';
export 'package:gestione_fondi/dati/notifiche.dart';
export 'package:gestione_fondi/dati/registro.dart';
export 'package:gestione_fondi/dati/scadenze.dart';
export 'package:gestione_fondi/dati/schema.dart';
export 'package:gestione_fondi/dati/scontrini.dart';
export 'package:gestione_fondi/dati/segnalazioni.dart';
export 'package:gestione_fondi/dati/servizi.dart';
export 'package:gestione_fondi/dati/sincronizzazione.dart';
export 'package:gestione_fondi/guscio.dart';
export 'package:gestione_fondi/main.dart';
export 'package:gestione_fondi/schermate/backup.dart';
export 'package:gestione_fondi/schermate/banca.dart';
export 'package:gestione_fondi/schermate/banca_chiave.dart'
    show indirizzoPrivacy, indirizzoRitornoPredefinito, indirizzoTermini;
export 'package:gestione_fondi/schermate/benvenuto.dart';
export 'package:gestione_fondi/schermate/calendario.dart';
export 'package:gestione_fondi/schermate/come_iniziare.dart';
export 'package:gestione_fondi/schermate/movimenti.dart' show testoInAttesa;
export 'package:gestione_fondi/schermate/coppia.dart';
export 'package:gestione_fondi/schermate/giacenze.dart';
export 'package:gestione_fondi/schermate/salute.dart';
export 'package:gestione_fondi/schermate/resoconto_coppia.dart';
export 'package:gestione_fondi/schermate/detraibili.dart';
export 'package:gestione_fondi/schermate/abbonamenti.dart';
export 'package:gestione_fondi/schermate/anno_in_breve.dart';
export 'package:gestione_fondi/schermate/accesso.dart';
export 'package:gestione_fondi/schermate/aggiornamento.dart';
export 'package:gestione_fondi/schermate/analisi.dart';
export 'package:gestione_fondi/schermate/conto_deposito.dart';
export 'package:gestione_fondi/schermate/contanti.dart';
export 'package:gestione_fondi/schermate/mutuo.dart';
export 'package:gestione_fondi/schermate/esporta.dart';
export 'package:gestione_fondi/schermate/flusso.dart';
export 'package:gestione_fondi/schermate/importa_estratto.dart';
export 'package:gestione_fondi/schermate/investimenti.dart';
export 'package:gestione_fondi/schermate/letture.dart';
export 'package:gestione_fondi/schermate/registro.dart';
export 'package:gestione_fondi/schermate/previsione.dart';
export 'package:gestione_fondi/schermate/scadenze.dart';
export 'package:gestione_fondi/schermate/spendibile.dart';
export 'package:intl/date_symbol_data_local.dart';
export 'package:material_ui/material_ui.dart';
export 'package:powersync/powersync.dart' hide Column, Table, Index;
export 'package:supabase_flutter/supabase_flutter.dart' show AuthClientOptions, SupabaseClient;

export 'ponte_finto.dart';

export 'package:gestione_fondi/comune/errori.dart' show testoOffline;
export 'package:gestione_fondi/schermate/cancello.dart' show motivoSessioneScaduta;

export 'banco_schermo.dart';
