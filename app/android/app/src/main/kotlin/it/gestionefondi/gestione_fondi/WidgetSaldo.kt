package it.gestionefondi.gestione_fondi

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.net.Uri
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

// Widget della schermata Home: saldo dei conti, spesa del mese e prossima scadenza.
// I testi li prepara l'app (lib/dati/widget_home.dart); qui si mostrano soltanto.
class WidgetSaldo : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        val apri = HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java)
        val nuovo = HomeWidgetLaunchIntent.getActivity(
            context,
            MainActivity::class.java,
            Uri.parse("gestionefondi://nuovo"),
        )
        appWidgetIds.forEach { id ->
            val views = RemoteViews(context.packageName, R.layout.widget_saldo).apply {
                setTextViewText(R.id.widget_saldo, widgetData.getString("saldo", null) ?: "—")
                setTextViewText(
                    R.id.widget_speso,
                    widgetData.getString("speso", null) ?: "Apri l'app per vedere i tuoi conti",
                )
                val scadenza = widgetData.getString("scadenza", null) ?: ""
                setTextViewText(R.id.widget_scadenza, scadenza)
                setViewVisibility(R.id.widget_scadenza, if (scadenza.isEmpty()) View.GONE else View.VISIBLE)
                setTextViewText(R.id.widget_aggiornato, widgetData.getString("aggiornato", null) ?: "")
                setOnClickPendingIntent(R.id.widget_radice, apri)
                setOnClickPendingIntent(R.id.widget_nuovo, nuovo)
            }
            appWidgetManager.updateAppWidget(id, views)
        }
    }
}
