package com.casteleijn.openrain

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.net.Uri
import android.os.Bundle
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetBackgroundIntent
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetPlugin
import es.antonborri.home_widget.HomeWidgetProvider
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject

/**
 * The home screen widget: when it will rain.
 *
 * It only draws. The texts and the chart come from lib/services/rain_widget_content.dart, with a
 * text for each moment it changes.
 */
class RainWidgetProvider : HomeWidgetProvider() {
    override fun onEnabled(context: Context) {
        super.onEnabled(context)
        requestWeather(context)
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != ACTION_REFRESH) return super.onReceive(context, intent)
        val manager = AppWidgetManager.getInstance(context)
        val id = intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, 0)
        val views = RemoteViews(context.packageName, R.layout.rain_widget)
        views.setTextViewText(R.id.widget_updated, context.getString(R.string.widget_updating))
        manager.partiallyUpdateAppWidget(id, views)
        requestWeather(context)
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        for (id in appWidgetIds) draw(context, appWidgetManager, id, widgetData)
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle,
    ) = draw(context, appWidgetManager, appWidgetId, HomeWidgetPlugin.getData(context))

    /** Runs rainWidgetCallback in lib/services/rain_widget_service_io.dart. */
    private fun requestWeather(context: Context) =
        HomeWidgetBackgroundIntent.getBroadcast(context, Uri.parse("openrain://refresh")).send()

    private fun draw(
        context: Context,
        manager: AppWidgetManager,
        id: Int,
        data: SharedPreferences,
    ) {
        val views = RemoteViews(context.packageName, R.layout.rain_widget)
        views.setOnClickPendingIntent(
            android.R.id.background,
            HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java),
        )
        val content =
            try {
                data.getString(CONTENT_KEY, null)?.let(::JSONObject)
            } catch (_: JSONException) {
                null
            }
        if (content != null) {
            val (width, height) = size(context, manager.getAppWidgetOptions(id))
            show(context, views, content, width, height)
            views.setOnClickPendingIntent(R.id.widget_refresh, refreshIntent(context, id))
        }
        manager.updateAppWidget(id, views)
    }

    private fun show(
        context: Context,
        views: RemoteViews,
        content: JSONObject,
        width: Int,
        height: Int,
    ) {
        val now = System.currentTimeMillis()
        val texts = content.getJSONArray("texts").objects()
        val text = texts.lastOrNull { it.getLong("from") <= now } ?: texts.first()
        val kind = text.getString("kind")
        val isWet = kind == "rainNow" || kind == "rainLater"

        views.setInt(
            android.R.id.background,
            "setBackgroundResource",
            if (isWet) R.drawable.widget_wet else R.drawable.widget_dry,
        )
        views.setImageViewResource(
            R.id.widget_icon,
            when (kind) {
                "dry" -> R.drawable.widget_ic_dry
                "drops" -> R.drawable.widget_ic_drops
                "unknown" -> R.drawable.widget_ic_unknown
                else -> R.drawable.widget_ic_umbrella
            },
        )
        views.setTextViewText(R.id.widget_title, text.getString("title"))
        views.setTextViewText(R.id.widget_detail, text.getString("detail"))
        views.setViewVisibility(R.id.widget_detail, View.VISIBLE)
        views.setTextViewText(
            R.id.widget_updated,
            listOf(content.getString("place"), content.getString("updated"))
                .filter { it.isNotEmpty() }
                .joinToString(" · "),
        )

        // Large text needs the room.
        val room = height / context.resources.configuration.fontScale
        val isLarge = room >= CHART_MIN_HEIGHT && width >= LARGE_TEXT_MIN_WIDTH
        views.setTextViewTextSize(
            R.id.widget_title,
            TypedValue.COMPLEX_UNIT_SP,
            if (isLarge) 20f else 16f,
        )
        views.setTextViewTextSize(
            R.id.widget_detail,
            TypedValue.COMPLEX_UNIT_SP,
            if (isLarge) 14f else 13f,
        )
        views.setViewVisibility(
            R.id.widget_footer,
            if (room >= FOOTER_MIN_HEIGHT) View.VISIBLE else View.GONE,
        )
        val chart =
            if (room >= CHART_MIN_HEIGHT) chart(context, content, now, width - PADDING) else null
        views.setViewVisibility(R.id.widget_chart, if (chart == null) View.GONE else View.VISIBLE)
        chart?.let { (bars, hours) ->
            views.setImageViewBitmap(R.id.widget_bars, bars)
            views.setImageViewBitmap(R.id.widget_hours, hours)
        }
    }

    /**
     * The bars and the clock times below them, or null when it stays dry. White: the layout gives
     * them their color, which follows the dark theme.
     */
    private fun chart(
        context: Context,
        content: JSONObject,
        now: Long,
        widthDp: Int,
    ): Pair<Bitmap, Bitmap>? {
        val step = content.getLong("stepMs")
        val bars = content.getJSONArray("bars").objects().filter { it.getLong("at") + step > now }
        if (bars.none { it.getDouble("height") > 0 }) return null

        val metrics = context.resources.displayMetrics
        fun px(unit: Int, value: Float) = TypedValue.applyDimension(unit, value, metrics)
        val dp = px(TypedValue.COMPLEX_UNIT_DIP, 1f)
        val width = (widthDp * dp).toInt().coerceAtLeast(1)
        val start = bars.first().getLong("at")
        val end = bars.last().getLong("at") + step
        fun x(time: Long) = (time - start).toFloat() / (end - start) * width

        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE }
        val barsHeight = CHART_HEIGHT * dp
        val barsBitmap = Bitmap.createBitmap(width, barsHeight.toInt(), Bitmap.Config.ARGB_8888)
        Canvas(barsBitmap).run {
            for (bar in bars) {
                val value = bar.getDouble("height").toFloat()
                if (value <= 0) continue
                val at = bar.getLong("at")
                val top = barsHeight - (value * barsHeight).coerceAtLeast(3 * dp)
                drawRect(x(at), top, x(at + step) - dp, barsHeight, paint)
            }
            drawRect(0f, barsHeight - dp, width.toFloat(), barsHeight, paint)
        }

        paint.textSize = px(TypedValue.COMPLEX_UNIT_SP, 11f)
        val lineHeight = paint.fontMetrics.run { bottom - top }
        val hoursBitmap =
            Bitmap.createBitmap(width, lineHeight.toInt() + 1, Bitmap.Config.ARGB_8888)
        Canvas(hoursBitmap).run {
            var free = 0f
            for (hour in content.getJSONArray("hours").objects()) {
                val label = hour.getString("label")
                val labelWidth = paint.measureText(label)
                val left = x(hour.getLong("at")) - labelWidth / 2
                if (left < free || left + labelWidth > width) continue
                drawText(label, left, -paint.fontMetrics.top, paint)
                free = left + labelWidth + 8 * dp
            }
        }
        return barsBitmap to hoursBitmap
    }

    /** The size in dp. The launcher gives a range: narrow and high is upright. */
    private fun size(context: Context, options: Bundle): Pair<Int, Int> {
        val isUpright =
            context.resources.configuration.orientation != Configuration.ORIENTATION_LANDSCAPE
        fun option(key: String, otherwise: Int) = options.getInt(key).takeIf { it > 0 } ?: otherwise
        return if (isUpright) {
            option(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 250) to
                option(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 110)
        } else {
            option(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, 250) to
                option(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 110)
        }
    }

    private fun refreshIntent(context: Context, id: Int): PendingIntent =
        PendingIntent.getBroadcast(
            context,
            id,
            Intent(context, RainWidgetProvider::class.java)
                .setAction(ACTION_REFRESH)
                .putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

    private fun JSONArray.objects() = List(length()) { getJSONObject(it) }

    private companion object {
        const val ACTION_REFRESH = "com.casteleijn.openrain.REFRESH_WIDGET"
        const val CONTENT_KEY = "rain_widget"

        // In dp.
        const val PADDING = 28
        const val CHART_HEIGHT = 48
        const val FOOTER_MIN_HEIGHT = 100
        const val CHART_MIN_HEIGHT = 150
        const val LARGE_TEXT_MIN_WIDTH = 250
    }
}
