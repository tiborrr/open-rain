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
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Shader
import android.net.Uri
import android.os.Bundle
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetBackgroundIntent
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetPlugin
import es.antonborri.home_widget.HomeWidgetProvider
import kotlin.math.sqrt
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
        val fontScale = context.resources.configuration.fontScale
        val room = height / fontScale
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
        // Estimate the non-plot chrome (padding, margin, footer + scaled header and hours)
        // so the line bitmap matches its slot height and does not stretch on tall widgets.
        val textHeight = if (isLarge) LARGE_TEXT_HEIGHT else SMALL_TEXT_HEIGHT
        val chromeHeight = FIXED_CHROME_HEIGHT + (textHeight * fontScale).toInt()
        val chartHeightDp = (height - chromeHeight).coerceAtLeast(MIN_CHART_HEIGHT)
        val chart =
            if (room >= CHART_MIN_HEIGHT) {
                chart(context, content, now, width - PADDING, chartHeightDp)
            } else {
                null
            }
        views.setViewVisibility(R.id.widget_chart, if (chart == null) View.GONE else View.VISIBLE)
        chart?.let { (line, hours) ->
            views.setImageViewBitmap(R.id.widget_line, line)
            views.setImageViewBitmap(R.id.widget_hours, hours)
        }
    }

    /**
     * The rain line and the clock times below it, or null when it stays dry. White: the layout
     * gives them their color, which follows the dark theme.
     */
    private fun chart(
        context: Context,
        content: JSONObject,
        now: Long,
        widthDp: Int,
        heightDp: Int,
    ): Pair<Bitmap, Bitmap>? {
        val step = content.getLong("stepMs")
        val points = content.getJSONArray("bars").objects().filter { it.getLong("at") + step > now }
        if (points.none { it.getDouble("height") > 0 }) return null

        val metrics = context.resources.displayMetrics
        fun px(unit: Int, value: Float) = TypedValue.applyDimension(unit, value, metrics)
        val dp = px(TypedValue.COMPLEX_UNIT_DIP, 1f)
        val width = (widthDp * dp).toInt().coerceAtLeast(1)
        val start = points.first().getLong("at")
        val end = if (points.size == 1) start + step else points.last().getLong("at")
        fun x(time: Long) = (time - start).toFloat() / (end - start) * width

        val chartHeightPx = (heightDp * dp).toInt().coerceAtLeast(1)
        val chartHeight = chartHeightPx.toFloat()
        val strokeWidth = 2.5f * dp
        val halfStroke = strokeWidth / 2f
        val topPad = halfStroke
        val bottomY = chartHeight - halfStroke
        val plotHeight = bottomY - topPad
        fun y(height: Float) = bottomY - height.coerceIn(0f, 1f) * plotHeight

        val xs: FloatArray
        val ys: FloatArray
        if (points.size == 1) {
            val singleY = y(points.first().getDouble("height").toFloat())
            xs = floatArrayOf(0f, width.toFloat())
            ys = floatArrayOf(singleY, singleY)
        } else {
            xs = FloatArray(points.size) { x(points[it].getLong("at")) }
            ys = FloatArray(points.size) { y(points[it].getDouble("height").toFloat()) }
        }

        val linePath = smoothLinePath(xs, ys)
        val fillPath =
            Path(linePath).apply {
                lineTo(xs.last(), chartHeight)
                lineTo(xs.first(), chartHeight)
                close()
            }
        val peakY = ys.min().coerceAtMost(chartHeight - 1f)
        val fillPaint =
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.FILL
                shader =
                    LinearGradient(
                        0f,
                        peakY,
                        0f,
                        chartHeight,
                        Color.argb(115, 255, 255, 255),
                        Color.argb(26, 255, 255, 255),
                        Shader.TileMode.CLAMP,
                    )
            }
        val strokePaint =
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.WHITE
                style = Paint.Style.STROKE
                this.strokeWidth = strokeWidth
                strokeCap = Paint.Cap.ROUND
                strokeJoin = Paint.Join.ROUND
            }

        val lineBitmap = Bitmap.createBitmap(width, chartHeightPx, Bitmap.Config.ARGB_8888)
        Canvas(lineBitmap).run {
            drawPath(fillPath, fillPaint)
            drawPath(linePath, strokePaint)
        }

        val textPaint =
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.WHITE
                textSize = px(TypedValue.COMPLEX_UNIT_SP, 11f)
            }
        val lineHeight = textPaint.fontMetrics.run { bottom - top }
        val hoursBitmap =
            Bitmap.createBitmap(width, lineHeight.toInt() + 1, Bitmap.Config.ARGB_8888)
        Canvas(hoursBitmap).run {
            var free = 0f
            for (hour in content.getJSONArray("hours").objects()) {
                val label = hour.getString("label")
                val labelWidth = textPaint.measureText(label)
                val left = x(hour.getLong("at")) - labelWidth / 2
                if (left < free || left + labelWidth > width) continue
                drawText(label, left, -textPaint.fontMetrics.top, textPaint)
                free = left + labelWidth + 8 * dp
            }
        }
        return lineBitmap to hoursBitmap
    }

    /**
     * Smooth curve through `(xs, ys)` that never overshoots peaks or dips below the baseline
     * (Fritsch-Carlson monotone cubic Hermite interpolation).
     */
    private fun smoothLinePath(xs: FloatArray, ys: FloatArray): Path {
        val n = xs.size
        val path = Path().apply { moveTo(xs[0], ys[0]) }
        if (n == 2) {
            path.lineTo(xs[1], ys[1])
            return path
        }

        val dx = FloatArray(n - 1) { xs[it + 1] - xs[it] }
        val slopes = FloatArray(n - 1) { i ->
            if (dx[i] > 0f) (ys[i + 1] - ys[i]) / dx[i] else 0f
        }
        val tangents = FloatArray(n)
        tangents[0] = slopes[0]
        tangents[n - 1] = slopes[n - 2]
        for (i in 1 until n - 1) {
            val prev = slopes[i - 1]
            val next = slopes[i]
            tangents[i] = if (prev * next <= 0f) 0f else (prev + next) / 2f
        }
        for (i in 0 until n - 1) {
            val s = slopes[i]
            if (s == 0f) {
                tangents[i] = 0f
                tangents[i + 1] = 0f
            } else {
                val a = tangents[i] / s
                val b = tangents[i + 1] / s
                val sum = a * a + b * b
                if (sum > 9f) {
                    val scale = 3f / sqrt(sum)
                    tangents[i] = scale * a * s
                    tangents[i + 1] = scale * b * s
                }
            }
        }

        for (i in 0 until n - 1) {
            val h = dx[i] / 3f
            path.cubicTo(
                xs[i] + h,
                ys[i] + tangents[i] * h,
                xs[i + 1] - h,
                ys[i + 1] - tangents[i + 1] * h,
                xs[i + 1],
                ys[i + 1],
            )
        }
        return path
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
        const val MIN_CHART_HEIGHT = 24
        const val FIXED_CHROME_HEIGHT = 62
        const val LARGE_TEXT_HEIGHT = 82
        const val SMALL_TEXT_HEIGHT = 68
        const val FOOTER_MIN_HEIGHT = 100
        const val CHART_MIN_HEIGHT = 150
        const val LARGE_TEXT_MIN_WIDTH = 250
    }
}
