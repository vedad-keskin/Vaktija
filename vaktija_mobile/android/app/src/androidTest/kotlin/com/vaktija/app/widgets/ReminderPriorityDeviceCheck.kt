package com.vaktija.app.widgets

import android.appwidget.AppWidgetManager
import android.content.Context
import es.antonborri.home_widget.HomeWidgetPlugin
import io.flutter.plugins.sharedpreferences.SHARED_PREFERENCES_NAME
import org.json.JSONArray
import org.json.JSONObject

/** Device-only setup. The real app and background worker schedule the notifications. */
internal fun prepareReminderPriorityScenario(context: Context, scenario: String) {
    val app = context.getSharedPreferences(SHARED_PREFERENCES_NAME, Context.MODE_PRIVATE)
    val data = HomeWidgetPlugin.getData(context)
    val backup = context.getSharedPreferences("reminder_priority_backup", Context.MODE_PRIVATE)
    val keys = listOf("flutter.prayerReminders", "flutter.prayerReminderOptions", "flutter.fastingWidgetReminders", "flutter.language")
    val ids = AppWidgetManager.getInstance(context).getAppWidgetIds(PrayerWidgetGallery.provider(context, PrayerWidgetLayout.FASTING))
    check(ids.isNotEmpty()) { "Install a fasting widget before this check" }
    if (scenario == "restore") {
        check(backup.contains("app")) { "No reminder snapshot to restore" }
        val widgets = JSONObject(backup.getString("widgets", "{}")!!)
        val editor = data.edit()
        for (id in ids) if (widgets.has("$id")) {
            val masks = widgets.getJSONArray("$id")
            PrayerCountdown.writeAppearance(editor, id, PrayerCountdown.appearance(data, id).copy(
                sehurReminders = masks.getInt(0), iftarReminders = masks.getInt(1)))
        }
        editor.commit()
        val original = JSONObject(backup.getString("app", "{}")!!)
        val restore = app.edit()
        for (key in keys) if (original.isNull(key)) restore.remove(key) else restore.putString(key, original.getString(key))
        restore.commit()
        backup.edit().clear().commit()
        return
    }
    val parts = scenario.split(".")
    check(parts.size == 2 && parts[0] in listOf("bs", "en") && parts[1] in listOf("both", "prayer", "fasting"))
    if (!backup.contains("app")) {
        val original = JSONObject()
        for (key in keys) original.put(key, app.getString(key, null) ?: JSONObject.NULL)
        val widgets = JSONObject()
        for (id in ids) {
            val appearance = PrayerCountdown.appearance(data, id)
            widgets.put("$id", JSONArray(listOf(appearance.sehurReminders, appearance.iftarReminders)))
        }
        backup.edit().putString("app", original.toString()).putString("widgets", widgets.toString()).commit()
    }
    val configuration = JSONObject(data.getString("vaktija.widgets.configuration", null)!!)
    val prayer = parts[1] != "fasting"
    val fasting = parts[1] != "prayer"
    val editor = data.edit()
    for (id in ids) PrayerCountdown.writeAppearance(editor, id, PrayerCountdown.appearance(data, id).copy(
        sehurReminders = if (fasting) 2 else 0, iftarReminders = if (fasting) 2 else 0))
    editor.commit()
    fun selection(enabled: Boolean) = JSONObject().put("city", configuration.getInt("city"))
        .put("method", configuration.getString("method")).put("bosnian", parts[0] == "bs")
        .put("enabled", JSONArray(if (enabled) listOf("fajr.10", "maghrib.10") else emptyList<String>())).toString()
    app.edit().putString("flutter.prayerReminders", selection(prayer))
        .putString("flutter.fastingWidgetReminders", selection(fasting))
        .putString("flutter.prayerReminderOptions", "{\"paused\":false}")
        .putString("flutter.language", parts[0]).commit()
}
