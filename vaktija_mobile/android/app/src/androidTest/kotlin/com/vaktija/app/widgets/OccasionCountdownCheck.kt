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
            data.edit().putBoolean("vaktija.widgets.occasion.tomorrow.-1", false).commit()
            check(OccasionCountdown.entries(data).size == 28)
            val initial = PrayerCountdown.appearance(data, -1)
            checkReminderTable(bsContext, initial)
            checkReminderTable(enContext, initial)
            val reminders = initial.copy(occasionReminders = setOf("calendar.qadr.21.onDate", "calendar.sacredMonths.7.dayBefore"))
            val reminderEditor = data.edit()
            PrayerCountdown.writeAppearance(reminderEditor, 101, reminders)
            reminderEditor.commit()
            check(PrayerCountdown.appearance(data, 101) == reminders)
            check(PrayerCountdown.appearance(data, 102).occasionReminders.isEmpty())
            val removed = data.edit()
            PrayerCountdown.removeAppearance(removed, 101)
            removed.commit()
            check(PrayerCountdown.appearance(data, 101).occasionReminders.isEmpty())
            data.edit().putStringSet("vaktija.widgets.occasion.reminders.101", setOf("calendar.qadr.21.atMaghrib", "calendar.qadr.21.onDate")).commit()
            check(PrayerCountdown.appearance(data, 101).occasionReminders == setOf("calendar.qadr.21.onDate"))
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
            check(text(ramadan, "2027-02-07T12:00:00Z") == "Tomorrow")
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
            check(text(ashura, "2027-03-27T12:00:00Z") == "Tomorrow") // 23-hour DST day.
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
            writePickerPreview(bsContext, data, initial)
            check(text(ramadan, "2027-01-27T12:00:00Z") == "12 dana")
            check(text(ramadan, "2027-02-07T12:00:00Z") == "Sutra")
            check(text(ramadan, "2027-03-11T12:00:00Z") == "Prije 3 dana")
            check(text(ashura, "2027-03-28T12:00:00Z") == "Danas")
            check(text(night, "2027-02-27T12:00:00Z") == "Večeras")

            for (bs in listOf(false, true)) {
                language(bs)
                val tomorrow = OccasionCountdown.display(context, data,
                    ramadan, at("2027-02-07T12:00:00Z"))!!
                check(tomorrow.title == if (bs) "Ramazan" else "Ramadan")
                check(tomorrow.text == if (bs) "Sutra" else "Tomorrow")
                check(tomorrow.date == if (bs) "8. feb" else "8 Feb")
                val dateAppearance = ramadan.copy(showPrayerTime = true)
                val dateRender = OccasionCountdown.preview(context, data, dateAppearance, at("2027-01-27T12:00:00Z"))
                for (width in listOf(144f, 340f)) {
                    val dated = dateRender.views(SizeF(width, 72f), 1f, dateAppearance, null).apply(context, FrameLayout(context))
                    val title = dated.findViewById<TextView>(R.id.widget_countdown_title).text.toString()
                    check(title.contains(" · ") == (width == 340f))
                }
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
            PrayerCountdown.writeAppearance(editor, 101, ramadan.copy(theme = CountdownTheme.DARK,
                occasionAutomatic = true, showPrayerTime = true))
            PrayerCountdown.writeAppearance(editor, 202, night.copy(theme = CountdownTheme.LIGHT))
            editor.commit()
            check(PrayerCountdown.appearance(data, 101).occasionStart == ramadan.occasionStart)
            check(PrayerCountdown.appearance(data, 101).occasionAutomatic && PrayerCountdown.appearance(data, 101).showPrayerTime)
            check(PrayerCountdown.appearance(data, 202).occasion == "qadr.21")
            data.edit().also { PrayerCountdown.removeAppearance(it, 101) }.commit()
            check(PrayerCountdown.appearance(data, 202).occasionStart == night.occasionStart)
            data.edit().putString("vaktija.widgets.occasions", "invalid").commit()
            check(OccasionCountdown.display(context, data, ramadan) == null)
            checkAutomatic(context, initial)
            checkRamadanSequence(context, initial)
        } finally { data.edit().clear().commit() }
    }

    private fun writePickerPreview(context: Context, data: android.content.SharedPreferences, initial: CountdownAppearance) {
        val previewContext = context.createConfigurationContext(android.content.res.Configuration(context.resources.configuration).apply {
            fontScale = 1f
        })
        val appearance = initial.copy(opacity = 255, theme = CountdownTheme.DARK, showPrayerTime = false)
        val size = SizeF(280f, 72f)
        val render = OccasionCountdown.preview(previewContext, data, appearance, Instant.parse("2026-12-07T12:00:00Z").toEpochMilli())
        val view = render.views(size, 1f, appearance, null).apply(previewContext, FrameLayout(previewContext))
        check(view.findViewById<TextView>(R.id.widget_countdown_title).text == "Ramazan je za")
        check(view.findViewById<TextView>(R.id.widget_countdown_timer).text == "63 dana")
        val density = previewContext.resources.displayMetrics.density
        val width = (size.width * density).toInt()
        val height = (size.height * density).toInt()
        view.measure(View.MeasureSpec.makeMeasureSpec(width, View.MeasureSpec.EXACTLY),
            View.MeasureSpec.makeMeasureSpec(height, View.MeasureSpec.EXACTLY))
        view.layout(0, 0, width, height)
        // Match the canvas and pill bounds of the prayer/fasting picker PNGs.
        val bitmap = android.graphics.Bitmap.createBitmap(2172, 724, android.graphics.Bitmap.Config.ARGB_8888)
        val canvas = android.graphics.Canvas(bitmap)
        canvas.translate(56f, 100f)
        canvas.scale(2059f / width, 529f / height)
        view.draw(canvas)
        java.io.File(context.getExternalFilesDir(null), "occasion-picker-preview.png").outputStream().use {
            bitmap.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, it)
        }
        bitmap.recycle()
    }

    private fun checkReminderTable(context: Context, initial: CountdownAppearance) {
        for (choice in OccasionCountdown.choices) {
            var appearance = initial.copy(occasion = choice, occasionReminders = setOf("calendar.$choice.onDate"))
            val table = occasionReminderTable(context, appearance, true) { key, checked ->
                appearance = appearance.copy(occasionReminders = if (checked) appearance.occasionReminders + key else appearance.occasionReminders - key)
                true
            }
            check(table.childCount == 3) // Header, separator, and the selected occasion only.
            check(table.findViewWithTag<View>("calendar.$choice.atMaghrib") == null)
            for (other in OccasionCountdown.choices.filter { it != choice }) {
                check(table.findViewWithTag<View>("calendar.$other.onDate") == null)
            }
            for (reminder in listOf("dayBefore", "onDate")) {
                val key = "calendar.$choice.$reminder"
                val cell = table.findViewWithTag<View>(key)
                check(cell != null && cell.contentDescription.isNotBlank())
                check(cell.isSelected == (key in appearance.occasionReminders))
                if (cell.isSelected) check(androidx.core.view.ViewCompat.getStateDescription(cell) != null)
                val previous = key in appearance.occasionReminders
                cell.performClick()
                check(cell.isSelected == !previous && (key in appearance.occasionReminders) == !previous)
            }
        }
        val pickerOrder = listOf(PrayerWidgetLayout.COUNTDOWN, PrayerWidgetLayout.OCCASION,
            PrayerWidgetLayout.FASTING, PrayerWidgetLayout.LIST, PrayerWidgetLayout.GRID)
        val manager = android.appwidget.AppWidgetManager.getInstance(context)
        val labels = pickerOrder.map { layout -> manager.installedProviders.single {
            it.provider == PrayerWidgetGallery.provider(context, layout)
        }.loadLabel(context.packageManager) }
        check(labels.sorted() == labels) { "Picker labels must sort countdowns, list, then grid" }
    }

    private fun checkAutomatic(context: Context, initial: CountdownAppearance) {
        val data = context.getSharedPreferences("occasion_automatic_check", Context.MODE_PRIVATE)
        data.edit().clear().commit()
        fun at(value: String) = Instant.parse(value).toEpochMilli()
        try {
            val rows = JSONArray()
            for ((choice, start, end) in listOf(
                Triple("ashura", "2027-01-10", "2027-01-10"),
                Triple("fitr", "2027-01-10", "2027-01-12"),
                Triple("arafah", "2027-01-11", "2027-01-11"),
                Triple("adha", "2027-01-13", "2027-01-16"),
                Triple("sacredMonths.7", "2027-01-14", "2027-02-12"),
                Triple("qadr.21", "2027-01-17", "2027-01-17"),
                Triple("ramadan", "2027-02-15", "2027-03-15"),
            )) rows.put(JSONObject().put("key", choice).put("start", start).put("end", end)
                .put("bs", choice).put("en", choice).put("projected", false).put("evening", choice.startsWith("qadr.")))
            data.edit().putString("vaktija.widgets.occasions", rows.toString()).commit()
            val picked = initial.copy(occasion = "ashura", occasionStart = "2027-01-10", occasionId = null, occasionAutomatic = true)
            fun resolve(appearance: CountdownAppearance, timestamp: String) = OccasionCountdown.resolve(data, appearance, at(timestamp))
            check(resolve(picked, "2027-01-10T22:59:59Z").occasion == "ashura") // Today lasts all day.
            val eid = resolve(picked, "2027-01-10T23:00:00Z")
            check(eid.occasion == "fitr") // Same-date occasion is still in progress.
            check(resolve(eid, "2027-01-12T22:59:59Z").occasion == "fitr")
            val adha = resolve(eid, "2027-01-12T23:00:00Z")
            check(adha.occasion == "adha") // The intervening one-day occasion has finished.
            check(resolve(adha, "2027-01-15T12:00:00Z").occasion == "adha") // A month cannot interrupt it.
            val month = resolve(adha, "2027-01-16T23:00:00Z")
            check(month.occasion == "sacredMonths.7")
            check(resolve(month, "2027-02-12T22:59:59Z").occasion == "sacredMonths.7")
            check(resolve(month, "2027-02-12T23:00:00Z").occasion == "ramadan") // Skip the expired odd night.
            check(resolve(adha, "2027-01-10T12:00:00Z").occasion == "adha") // Honor a chosen future target.
            check(resolve(picked.copy(occasionAutomatic = false), "2027-02-13T12:00:00Z").occasion == "ashura")

            data.edit().putString("vaktija.widgets.configuration", JSONObject()
                .put("version", 1).put("timezone", "Europe/Sarajevo").put("city", 77).put("cityName", "Sarajevo")
                .put("method", "iz").put("language", "en").put("key", "77.iz.en").toString()).commit()
            val prayers = JSONArray()
            for (kind in listOf("fajr", "sunrise", "dhuhr", "asr", "maghrib", "isha")) prayers.put(
                JSONObject().put("kind", kind).put("name", kind).put("time", "05:00").put("nextDay", false)
                    .put("at", "2027-01-18T04:00:00.000Z"))
            data.edit().putString("vaktija.widgets.day.77.iz.en.2027-01-18", JSONObject()
                .put("version", 2).put("configuration", "77.iz.en").put("day", "2027-01-18")
                .put("weekday", "Monday").put("date", "18 January 2027").put("shortDate", "18 Jan")
                .put("calendarRows", prayers).toString()).commit()
            val night = picked.copy(occasion = "qadr.21", occasionStart = "2027-01-17")
            check(resolve(night, "2027-01-18T03:59:59Z").occasion == "qadr.21")
            check(resolve(night, "2027-01-18T04:00:00Z").occasion == "ramadan")
            val rendered = OccasionCountdown.display(context, data, picked, at("2027-02-13T12:00:00Z"))!!
            check(rendered.title == "ramadan in" && rendered.icon == R.drawable.widget_occasion_ramadan)
        } finally { data.edit().clear().commit() }
    }

    private fun checkRamadanSequence(context: Context, initial: CountdownAppearance) {
        val data = context.getSharedPreferences("occasion_ramadan_check", Context.MODE_PRIVATE)
        data.edit().clear().commit()
        fun at(value: String) = Instant.parse(value).toEpochMilli()
        val start = LocalDate.parse("2027-02-08")
        val rows = JSONArray()
        fun event(choice: String, date: LocalDate, end: LocalDate, name: String) = JSONObject()
            .put("key", choice).put("start", date.toString()).put("end", end.toString())
            .put("bs", name).put("en", name).put("projected", false).put("evening", choice.startsWith("qadr."))
        try {
            rows.put(event("ramadan", start, LocalDate.parse("2027-03-08"), "Ramadan"))
            for (night in listOf(21, 23, 25, 27, 29)) {
                val evening = start.plusDays(night - 2L)
                rows.put(event("qadr.$night", evening, evening, "$night. night"))
                val morning = evening.plusDays(1)
                val prayers = JSONArray()
                for (kind in listOf("fajr", "sunrise", "dhuhr", "asr", "maghrib", "isha")) prayers.put(
                    JSONObject().put("kind", kind).put("name", kind).put("time", "05:00").put("nextDay", false)
                        .put("at", "${morning}T04:00:00.000Z"))
                data.edit().putString("vaktija.widgets.day.77.iz.en.$morning", JSONObject()
                    .put("version", 2).put("configuration", "77.iz.en").put("day", morning.toString())
                    .put("weekday", "Day").put("date", morning.toString()).put("shortDate", morning.toString())
                    .put("calendarRows", prayers).toString()).commit()
            }
            rows.put(event("fitr", LocalDate.parse("2027-03-09"), LocalDate.parse("2027-03-11"), "Eid al-Fitr"))
            data.edit().putString("vaktija.widgets.occasions", rows.toString())
                .putString("vaktija.widgets.configuration", JSONObject().put("version", 1)
                    .put("timezone", "Europe/Sarajevo").put("city", 77).put("cityName", "Sarajevo")
                    .put("method", "iz").put("language", "en").put("key", "77.iz.en").toString()).commit()
            val ramadan = initial.copy(occasion = "ramadan", occasionStart = start.toString(),
                occasionId = null, occasionAutomatic = true)
            fun resolve(value: CountdownAppearance, timestamp: String) = OccasionCountdown.resolve(data, value, at(timestamp))
            check(resolve(ramadan, "2027-02-25T22:59:59Z").occasion == "ramadan") // Last moment of fasting day 18.
            val night21 = resolve(ramadan, "2027-02-25T23:00:00Z") // Midnight begins fasting day 19.
            check(night21.occasion == "qadr.21")
            val tomorrow = OccasionCountdown.display(context, data, ramadan, at("2027-02-26T12:00:00Z"))!!
            check(tomorrow.text == "Tomorrow" && tomorrow.title == "21. night")
            for (night in listOf(21, 23, 25, 27, 29)) {
                val evening = start.plusDays(night - 2L)
                val picked = ramadan.copy(occasion = "qadr.$night", occasionStart = evening.toString())
                check(OccasionCountdown.display(context, data, picked, at("${evening}T12:00:00Z"))!!.text == "Tonight")
                val morning = evening.plusDays(1)
                check(resolve(picked, "${morning}T03:59:59Z").occasion == "qadr.$night")
                val next = resolve(picked, "${morning}T04:00:00Z")
                check(next.occasion == if (night == 29) "fitr" else "qadr.${night + 2}")
                check(OccasionCountdown.display(context, data, next, at("${morning}T04:00:00Z"))!!.text == "Tomorrow")
            }
            check(resolve(ramadan.copy(occasionStart = null), "2027-03-03T12:00:00Z").occasion == "qadr.25")
            check(resolve(ramadan, "2027-03-08T04:00:00Z").occasion == "fitr")
            check(resolve(ramadan.copy(occasionAutomatic = false), "2027-03-03T12:00:00Z").occasion == "ramadan")
            check(resolve(night21.copy(occasionAutomatic = false), "2027-03-03T12:00:00Z").occasion == "qadr.21")

            // A 30-day month leaves two days to Eid after the 29th night.
            rows.getJSONObject(0).put("end", "2027-03-09")
            rows.getJSONObject(6).put("start", "2027-03-10").put("end", "2027-03-12")
            data.edit().putString("vaktija.widgets.occasions", rows.toString()).commit()
            val eid = OccasionCountdown.display(context, data, ramadan, at("2027-03-08T04:00:00Z"))!!
            check(eid.title == "Eid al-Fitr in" && eid.text == "2 days")
        } finally { data.edit().clear().commit() }
    }
}
