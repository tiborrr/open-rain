package com.casteleijn.openrain

import android.app.Activity
import android.appwidget.AppWidgetManager
import android.content.Intent
import android.os.Bundle
import android.view.Gravity
import android.widget.Button
import android.widget.SeekBar
import android.widget.Switch
import android.widget.TextView
import es.antonborri.home_widget.HomeWidgetPlugin
import java.text.NumberFormat

/**
 * The settings of one widget: how opaque its background is, and whether the texts have a
 * shadow.
 *
 * The launcher opens it when the user holds the widget and picks its settings. It lies over the
 * home screen, where the widget follows each change.
 */
class WidgetSettingsActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val id =
            intent.getIntExtra(
                AppWidgetManager.EXTRA_APPWIDGET_ID,
                AppWidgetManager.INVALID_APPWIDGET_ID,
            )
        if (id == AppWidgetManager.INVALID_APPWIDGET_ID) return finish()
        // Before Android 12 this also opens for a new widget, which is only added when it is OK.
        setResult(RESULT_OK, Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id))

        setContentView(R.layout.widget_settings)
        window.setGravity(Gravity.BOTTOM)
        val data = HomeWidgetPlugin.getData(this)
        val key = RainWidgetProvider.backgroundKey(id)
        val value = findViewById<TextView>(R.id.widget_settings_value)
        fun redraw() =
            sendBroadcast(
                Intent(this, RainWidgetProvider::class.java)
                    .setAction(AppWidgetManager.ACTION_APPWIDGET_UPDATE)
                    .putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, intArrayOf(id)),
            )
        fun describe(percent: Int) {
            value.text =
                if (percent == 0) getString(R.string.widget_background_none)
                else NumberFormat.getPercentInstance().format(percent / 100.0)
        }
        findViewById<SeekBar>(R.id.widget_settings_background).run {
            progress = data.getInt(key, 0) / STEP
            describe(progress * STEP)
            setOnSeekBarChangeListener(
                object : SeekBar.OnSeekBarChangeListener {
                    override fun onProgressChanged(bar: SeekBar, progress: Int, fromUser: Boolean) {
                        describe(progress * STEP)
                        data.edit().putInt(key, progress * STEP).apply()
                        redraw()
                    }

                    override fun onStartTrackingTouch(bar: SeekBar) = Unit

                    override fun onStopTrackingTouch(bar: SeekBar) = Unit
                },
            )
        }
        findViewById<Switch>(R.id.widget_settings_shadow).run {
            val shadowKey = RainWidgetProvider.shadowKey(id)
            isChecked = data.getBoolean(shadowKey, true)
            setOnCheckedChangeListener { _, isOn ->
                data.edit().putBoolean(shadowKey, isOn).apply()
                redraw()
            }
        }
        findViewById<Button>(R.id.widget_settings_done).setOnClickListener { finish() }
    }

    private companion object {
        /** In percent; the slider in widget_settings.xml has 10 steps. */
        const val STEP = 10
    }
}
