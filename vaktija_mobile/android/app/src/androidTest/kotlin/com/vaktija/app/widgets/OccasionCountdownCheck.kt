package com.vaktija.app.widgets

import android.content.Context
import android.util.SizeF
import android.view.View
import android.widget.FrameLayout
import android.widget.TextView
import com.vaktija.app.R
import org.json.JSONArray
import org.json.JSONObject
import java.time.Instant
import java.time.LocalDate

// Run by CountdownLabelsCheck on the device's main thread.
internal object OccasionCountdownCheck {
    fun run(context: Context) {
        val data = context.getSharedPreferences("occasion_countdown_check", Context.MODE_PRIVATE)
        data.edit().clear().commit()
        fun at(value: String) = Instant.parse(value).toEpochMilli()
        fun language(bs: Boolean) {
            data.edit().putString("vaktija.widgets.configuration", JSONObject()
                .put("version", 1).put("timezone", "Europe/Sarajevo").put("city", 77)
                .put("cityName", "Sarajevo").put("method", "iz").put("language", if (bs) "bs" else "en")
                .put("key", "77.iz.${if (bs) "bs" else "en"}").toString()).commit()
        }
        try {
            val bsContext = PrayerCountdown.localizedContext(context, WidgetSettings("", "", true, true))
            val enContext = PrayerCountdown.localizedContext(context, WidgetSettings("", "", false, true))
            val bsNames = bsContext.resources.getStringArray(R.array.widget_occasion_choices)
            val enNames = enContext.resources.getStringArray(R.array.widget_occasion_choices)
            val rows = JSONArray()
            for ((index, key) in OccasionCountdown.choices.withIndex()) {
                val start = if (key == "ramadan") "2027-02-08" else if (key.startsWith("qadr")) "2027-02-27" else "2027-03-28"
                val end = if (key == "ramadan") "2027-03-08" else if (key.startsWith("sacred")) "2027-04-25" else start
                for (offset in 0L..1L) rows.put(JSONObject().put("key", key)
                    .put("start", LocalDate.parse(start).plusDays(offset * 354).toString())
                    .put("end", LocalDate.parse(end).plusDays(offset * 354).toString())
                    .put("bs", bsNames[index]).put("en", enNames[index])
                    .put("evening", key.startsWith("qadr.")).put("projected", false))
            }
            data.edit().putString("vaktija.widgets.occasions", rows.toString()).commit()
            language(false)
            check(OccasionCountdown.entries(data).size == 28)
            val initial = PrayerCountdown.appearance(data, -1)
            val ramadan = OccasionCountdown.resolve(data, initial, at("2027-01-27T12:00:00Z"))
            check(ramadan.occasionStart == "2027-02-08")
            check(OccasionCountdown.orderedChoices(data, at("2027-01-27T12:00:00Z")).take(6) ==
                listOf("ramadan", "qadr.21", "qadr.23", "qadr.25", "qadr.27", "qadr.29"))
            check(OccasionCountdown.orderedChoices(data, at("2027-04-01T12:00:00Z")).take(4).all { it.startsWith("sacredMonths.") })
            check(OccasionCountdown.display(context, data, ramadan, at("2027-01-27T12:00:00Z"))!!.title == "Ramadan in")
            check(OccasionCountdown.display(context, data, ramadan, at("2027-03-11T12:00:00Z"))!!.title == "Ramadan")
            check(OccasionCountdown.next(data, ramadan, at("2027-01-27T12:00:00Z")) == null)
            fun text(appearance: CountdownAppearance, timestamp: String) =
                OccasionCountdown.display(context, data, appearance, at(timestamp))?.text
            check(text(ramadan, "2027-01-27T12:00:00Z") == "12 days")
            check(text(ramadan, "2027-02-07T12:00:00Z") == "1 day")
            check(text(ramadan, "2027-02-08T12:00:00Z") == "Ongoing")
            check(text(ramadan, "2027-03-08T22:59:59Z") == "Ongoing")
            check(text(ramadan, "2027-03-08T23:00:00Z") == "1 day ago")
            check(text(ramadan, "2027-03-11T12:00:00Z") == "3 days ago")
            check(OccasionCountdown.resolve(data, ramadan, at("2027-12-01T12:00:00Z")) == ramadan)
            rows.getJSONObject(0).put("occurrence", "2027-02-08").put("start", "2027-02-09")
            data.edit().putString("vaktija.widgets.occasions", rows.toString()).commit()
            check(OccasionCountdown.resolve(data, ramadan).occasionStart == "2027-02-09")
            check(text(ramadan, "2027-01-27T12:00:00Z") == "13 days")
            rows.getJSONObject(0).put("start", "2027-02-08")
            data.edit().putString("vaktija.widgets.occasions", rows.toString()).commit()
            rows.getJSONObject(0).put("occurrence", "1448")
            data.edit().putString("vaktija.widgets.occasions", rows.toString()).commit()
            check(OccasionCountdown.resolve(data, ramadan).occasionId == "1448")
            check(OccasionCountdown.next(data, ramadan, at("2027-03-11T12:00:00Z"))!!.occasionStart != ramadan.occasionStart)
            val ashura = initial.copy(occasion = "ashura", occasionStart = "2027-03-28")
            check(text(ashura, "2027-03-27T12:00:00Z") == "1 day") // 23-hour DST day.
            check(text(ashura, "2027-03-28T12:00:00Z") == "Today")
            check(text(ashura, "2027-03-28T22:00:00Z") == "1 day ago")

            val night = initial.copy(occasion = "qadr.21", occasionStart = "2027-02-27")
            check(text(night, "2027-02-27T12:00:00Z") == "Tonight")
            val prayers = JSONArray()
            for (kind in listOf("fajr", "sunrise", "dhuhr", "asr", "maghrib", "isha")) prayers.put(
                JSONObject().put("kind", kind).put("name", kind).put("time", "05:00")
                    .put("nextDay", false).put("at", "2027-02-28T04:00:00.000Z"))
            data.edit().putString("vaktija.widgets.day.77.iz.en.2027-02-28", JSONObject()
                .put("version", 2).put("configuration", "77.iz.en").put("day", "2027-02-28")
                .put("weekday", "Sunday").put("date", "28 February 2027").put("shortDate", "28 Feb")
                .put("calendarRows", prayers).toString()).commit()
            check(text(night, "2027-02-28T03:59:59Z") == "Tonight")
            check(OccasionCountdown.display(context, data, night, at("2027-02-28T03:00:00Z"))!!.nextUpdate == at("2027-02-28T04:00:00Z"))
            check(text(night, "2027-02-28T04:00:00Z") == "Earlier today")
            val afterDawn = OccasionCountdown.orderedChoices(data, at("2027-02-28T04:00:00Z"))
            check(afterDawn.indexOf("fitr") < afterDawn.indexOf("qadr.21"))
            check(text(night, "2027-03-01T12:00:00Z") == "1 day ago")

            language(true)
            check(text(ramadan, "2027-01-27T12:00:00Z") == "12 dana")
            check(text(ramadan, "2027-02-07T12:00:00Z") == "1 dan")
            check(text(ramadan, "2027-03-11T12:00:00Z") == "Prije 3 dana")
            check(text(ashura, "2027-03-28T12:00:00Z") == "Danas")
            check(text(night, "2027-02-27T12:00:00Z") == "Večeras")

            for (bs in listOf(false, true)) {
                language(bs)
                val localized = PrayerCountdown.localizedContext(context, WidgetSettings("", "", bs, true))
                val order = OccasionCountdown.orderedChoices(data, at("2027-01-27T12:00:00Z"))
                val adapter = occasionChoiceAdapter(localized, order)
                check(adapter.count == 14 && adapter.areAllItemsEnabled())
                check(adapter.getItem(order.indexOf("sacredMonths.7")) == if (bs) "Sveti mjesec – Redžeb" else "Sacred month – Rajab")
                check(adapter.getItem(order.indexOf("qadr.21")) == if (bs) "21. noć ramazana" else "21st night of Ramadan")
                for (index in 0 until adapter.count) {
                    val row = adapter.getDropDownView(index, null, FrameLayout(localized))
                    check(row.findViewById<android.widget.ImageView>(R.id.widget_occasion_choice_icon).drawable != null)
                    check(row.findViewById<TextView>(R.id.widget_occasion_choice_label).text == adapter.getItem(index))
                }
                for (choice in OccasionCountdown.choices) {
                    val selected = OccasionCountdown.resolve(data, initial.copy(occasion = choice), at("2027-01-27T12:00:00Z"))
                    val display = OccasionCountdown.display(context, data, selected, at("2027-01-27T12:00:00Z"))!!
                    val name = (if (bs) bsNames else enNames)[OccasionCountdown.choices.indexOf(choice)]
                    check(display.title == if (bs) "$name je za" else "$name in")
                    for (theme in CountdownTheme.entries) for (size in listOf(SizeF(144f, 72f), SizeF(240f, 72f), SizeF(340f, 96f))) {
                        val render = OccasionCountdown.preview(context, data, selected, at("2027-01-27T12:00:00Z"))
                        val view = render.views(size, 1f, selected.copy(theme = theme), null).apply(context, FrameLayout(context))
                        val density = context.resources.displayMetrics.density
                        view.measure(View.MeasureSpec.makeMeasureSpec((size.width * density).toInt(), View.MeasureSpec.EXACTLY),
                            View.MeasureSpec.makeMeasureSpec((size.height * density).toInt(), View.MeasureSpec.EXACTLY))
                        view.layout(0, 0, view.measuredWidth, view.measuredHeight)
                        check(view.findViewById<View>(R.id.widget_countdown_progress).visibility == View.GONE)
                        check(view.findViewById<TextView>(R.id.widget_countdown_timer).text.toString() == display.text)
                        check(view.findViewById<View>(R.id.widget_countdown_icon).visibility ==
                            if (size.width >= 190) View.VISIBLE else View.GONE)
                        if (android.os.Build.VERSION.SDK_INT >= 31) {
                            val gear = view.findViewById<View>(R.id.widget_countdown_gear)
                            val slot = view.findViewById<View>(R.id.widget_countdown_settings)
                            check(kotlin.math.abs(gear.width - 30f * density) <= 1)
                            check(kotlin.math.abs(gear.left + gear.width / 2f - slot.width / 2f) <= 1)
                            check(kotlin.math.abs(gear.top + gear.height / 2f - slot.height / 2f) <= 1)
                        }
                    }
                }
            }
            val editor = data.edit()
            PrayerCountdown.writeAppearance(editor, 101, ramadan.copy(theme = CountdownTheme.DARK))
            PrayerCountdown.writeAppearance(editor, 202, night.copy(theme = CountdownTheme.LIGHT))
            editor.commit()
            check(PrayerCountdown.appearance(data, 101).occasionStart == ramadan.occasionStart)
            check(PrayerCountdown.appearance(data, 202).occasion == "qadr.21")
            data.edit().also { PrayerCountdown.removeAppearance(it, 101) }.commit()
            check(PrayerCountdown.appearance(data, 202).occasionStart == night.occasionStart)
            data.edit().putString("vaktija.widgets.occasions", "invalid").commit()
            check(OccasionCountdown.display(context, data, ramadan) == null)
        } finally { data.edit().clear().commit() }
    }
}
