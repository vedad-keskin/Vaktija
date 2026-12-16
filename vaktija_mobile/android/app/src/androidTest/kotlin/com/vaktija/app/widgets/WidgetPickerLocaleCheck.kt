package com.vaktija.app.widgets

import android.content.Context
import android.content.res.Configuration
import android.os.LocaleList
import android.util.TypedValue
import com.vaktija.app.R

internal fun checkWidgetPickerLocales(context: Context) {
    fun resources(tag: String) = context.createConfigurationContext(Configuration(context.resources.configuration).apply {
        setLocales(LocaleList.forLanguageTags(tag))
    }).resources
    val images = listOf(
        R.drawable.widget_checklist_preview to R.drawable.widget_checklist_preview_bs,
        R.drawable.widget_countdown_preview to R.drawable.widget_countdown_preview_bs,
        R.drawable.widget_grid_preview to R.drawable.widget_grid_preview_bs,
        R.drawable.widget_list_preview to R.drawable.widget_list_preview_bs,
        R.drawable.widget_occasion_preview to R.drawable.widget_occasion_preview_bs,
    )
    val bosnian = resources("bs-BA")
    val english = resources("en-US")
    val labels = listOf(R.string.widget_checklist_picker_name, R.string.widget_countdown_picker_name,
        R.string.widget_fasting_picker_name, R.string.widget_grid_picker_name, R.string.widget_list_picker_name,
        R.string.widget_occasion_picker_name, R.string.widget_checklist_description, R.string.widget_countdown_description,
        R.string.widget_fasting_description, R.string.widget_grid_description, R.string.widget_list_description,
        R.string.widget_occasion_description)
    for (tag in listOf("bs-BA", "hr-HR", "sr-RS", "sr-Cyrl-RS", "sr-Latn-RS", "en-US", "de-DE", "ar", "sl")) {
        val regional = tag.substringBefore('-') in listOf("bs", "hr", "sr")
        val localized = resources(tag)
        for ((preview, shared) in images) {
            val actual = TypedValue().also { localized.getValue(preview, it, true) }.string.toString()
            val expected = TypedValue().also { english.getValue(if (regional) shared else preview, it, true) }.string.toString()
            check(actual == expected) { "$tag resolves the wrong picker preview: $actual" }
        }
        for (label in labels) check(localized.getString(label) == (if (regional) bosnian else english).getString(label)) {
            "$tag resolves the wrong picker name or description"
        }
    }
}
