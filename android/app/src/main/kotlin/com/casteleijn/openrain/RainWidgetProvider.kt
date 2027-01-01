package com.casteleijn.openrain

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.BlurMaskFilter
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Shader
import android.graphics.Typeface
import android.net.Uri
import android.os.Bundle
import android.text.StaticLayout
import android.text.TextPaint
import android.text.TextUtils
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetBackgroundIntent
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetPlugin
import es.antonborri.home_widget.HomeWidgetProvider
import kotlin.math.ceil
import kotlin.math.sqrt
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject

/**
 * The home screen widget: when it will rain, and how warm it is.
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
        val views = views(context, id, HomeWidgetPlugin.getData(context))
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

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        super.onDeleted(context, appWidgetIds)
        HomeWidgetPlugin.getData(context).edit().run {
            for (id in appWidgetIds) {
                remove(backgroundKey(id))
                remove(shadowKey(id))
            }
            apply()
        }
    }

    /** Runs rainWidgetCallback in lib/services/rain_widget_service_io.dart. */
    private fun requestWeather(context: Context) =
        HomeWidgetBackgroundIntent.getBroadcast(context, Uri.parse("openrain://refresh")).send()

    /** Every update of a widget, a partial one too, must name the layout that it has. */
    private fun views(context: Context, id: Int, data: SharedPreferences) =
        RemoteViews(
            context.packageName,
            if (hasShadow(id, data)) R.layout.rain_widget else R.layout.rain_widget_no_shadow,
        )

    private fun hasShadow(id: Int, data: SharedPreferences) = data.getBoolean(shadowKey(id), true)

    private fun draw(
        context: Context,
        manager: AppWidgetManager,
        id: Int,
        data: SharedPreferences,
    ) {
        val views = views(context, id, data)
        views.setOnClickPendingIntent(
            android.R.id.background,
            HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java),
        )
        val background = data.getInt(backgroundKey(id), 0).coerceIn(0, 100)
        views.setViewVisibility(
            R.id.widget_background,
            if (background == 0) View.GONE else View.VISIBLE,
        )
        views.setInt(R.id.widget_background, "setImageAlpha", background * 255 / 100)
        val content =
            try {
                data.getString(CONTENT_KEY, null)?.let(::JSONObject)
            } catch (_: JSONException) {
                null
            }
        if (content != null) {
            val (width, height) = size(context, manager.getAppWidgetOptions(id))
            show(context, views, content, width, height, hasShadow(id, data))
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
        hasShadow: Boolean,
    ) {
        val now = System.currentTimeMillis()
        val texts = content.getJSONArray("texts").objects()
        val text = texts.lastOrNull { it.getLong("from") <= now } ?: texts.first()
        val kind = text.getString("kind")
        views.setImageViewBitmap(
            R.id.widget_icon,
            icon(
                context,
                when {
                    kind == "dry" -> R.drawable.widget_ic_dry
                    kind == "drops" -> R.drawable.widget_ic_drops
                    kind == "unknown" -> R.drawable.widget_ic_unknown
                    text.optBoolean("isSnow") -> R.drawable.widget_ic_snow
                    else -> R.drawable.widget_ic_umbrella
                },
                HEADER_ICON_SIZE,
                hasShadow,
            ),
        )
        views.setImageViewBitmap(
            R.id.widget_refresh,
            icon(context, R.drawable.widget_ic_refresh, REFRESH_ICON_SIZE, hasShadow),
        )
        val title = text.getString("title")
        val detail = text.getString("detail")
        views.setTextViewText(R.id.widget_title, title)
        views.setTextViewText(R.id.widget_detail, detail)
        // Large text needs the room.
        val fontScale = context.resources.configuration.fontScale
        val room = height / fontScale
        val isLarge = room >= CHART_MIN_HEIGHT && width >= LARGE_TEXT_MIN_WIDTH
        val titleSp = if (isLarge) 20f else 16f
        val detailSp = if (isLarge) 14f else 13f
        views.setTextViewTextSize(R.id.widget_title, TypedValue.COMPLEX_UNIT_SP, titleSp)
        views.setTextViewTextSize(R.id.widget_detail, TypedValue.COMPLEX_UNIT_SP, detailSp)
        val showFooter = room >= FOOTER_MIN_HEIGHT
        views.setViewVisibility(
            R.id.widget_footer,
            if (showFooter) View.VISIBLE else View.GONE,
        )
        // Measure the header so the plot bitmap matches its slot height and level labels do not
        // stretch on tall or compact widgets.
        val dp = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, 1f, context.resources.displayMetrics)
        val fullTextWidthPx =
            ((width - PADDING - HEADER_ICON_WIDTH - 2 * TEXT_PADDING) * dp).toInt().coerceAtLeast(1)
        // Not in what an older version of the app saved.
        val temperature = text.optString("temperature")
        val temperatureSp = if (isLarge) 28f else 24f
        val besideTemperaturePx =
            fullTextWidthPx - temperatureWidth(context, temperature, temperatureSp)
        // When the rain matters more than there is room for, the temperature goes to the footer.
        val isTemperatureBeside =
            temperature.isNotEmpty() &&
                fits(context, title, titleSp, bold = true, besideTemperaturePx) &&
                fits(context, detail, detailSp, bold = false, besideTemperaturePx)
        views.setTextViewText(R.id.widget_temperature, temperature)
        views.setContentDescription(R.id.widget_temperature, text.optString("temperatureLabel"))
        views.setTextViewTextSize(
            R.id.widget_temperature,
            TypedValue.COMPLEX_UNIT_SP,
            temperatureSp,
        )
        views.setViewVisibility(
            R.id.widget_temperature,
            if (isTemperatureBeside) View.VISIBLE else View.GONE,
        )
        views.setTextViewText(
            R.id.widget_updated,
            listOf(
                    if (isTemperatureBeside) "" else temperature,
                    content.getString("place"),
                    content.getString("updated"),
                )
                .filter { it.isNotEmpty() }
                .joinToString(" · "),
        )
        val headerTextWidthPx = if (isTemperatureBeside) besideTemperaturePx else fullTextWidthPx
        val titleHeightPx =
            measuredTextHeight(context, title, titleSp, bold = true, headerTextWidthPx, maxLines = 2)
        val detailHeightPx =
            measuredTextHeight(context, detail, detailSp, bold = false, headerTextWidthPx, maxLines = 2)
        // One row of the home screen can be too low for the usual padding, or for both texts.
        val verticalPaddingPx = ((if (showFooter) 10 else LOW_PADDING) * dp).toInt()
        val sidePaddingPx = (PADDING / 2 * dp).toInt()
        views.setViewPadding(
            R.id.widget_content, sidePaddingPx, verticalPaddingPx, sidePaddingPx, verticalPaddingPx)
        val hasRoomForDetail =
            showFooter ||
                titleHeightPx + detailHeightPx <= (height * dp).toInt() - 2 * verticalPaddingPx
        views.setViewVisibility(
            R.id.widget_detail,
            if (detail.isNotEmpty() && hasRoomForDetail) View.VISIBLE else View.GONE,
        )
        val headerHeightPx =
            maxOf(
                (HEADER_ICON_SIZE * dp).toInt(),
                if (isTemperatureBeside) {
                    measuredTextHeight(
                        context, temperature, temperatureSp, bold = false, fullTextWidthPx, maxLines = 1)
                } else {
                    0
                },
                titleHeightPx + detailHeightPx,
            )
        val fixedHeightDp = VERTICAL_PADDING + if (showFooter) FOOTER_HEIGHT else 0
        val availableHeightPx = (height * dp).toInt() - (fixedHeightDp * dp).toInt() - headerHeightPx
        val chart =
            if (room >= CHART_MIN_HEIGHT) {
                chart(context, content, now, width - PADDING, availableHeightPx, hasShadow)
            } else {
                null
            }
        views.setViewVisibility(R.id.widget_chart, if (chart == null) View.GONE else View.VISIBLE)
        chart?.let { (grid, line, hours) ->
            views.setImageViewBitmap(R.id.widget_grid, grid)
            views.setImageViewBitmap(R.id.widget_line, line)
            views.setImageViewBitmap(R.id.widget_hours, hours)
        }
    }

    /** A white icon. The shadow makes it show on a light wallpaper too. */
    private fun icon(context: Context, id: Int, sizeDp: Int, hasShadow: Boolean): Bitmap {
        val dp = context.resources.displayMetrics.density
        val size = (sizeDp * dp).toInt()
        val shape = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        context.getDrawable(id)?.run {
            // Room for the shadow. The vectors have a margin of their own.
            setBounds(0, 0, size, size)
            draw(Canvas(shape))
        }
        return if (hasShadow) withShadow(shape, dp) else shape
    }

    /** Puts a soft dark edge behind what is drawn on [shape]. */
    private fun withShadow(shape: Bitmap, dp: Float): Bitmap {
        val result = Bitmap.createBitmap(shape.width, shape.height, Bitmap.Config.ARGB_8888)
        val offset = IntArray(2)
        val blur =
            Paint().apply { maskFilter = BlurMaskFilter(SHADOW_RADIUS * dp, BlurMaskFilter.Blur.NORMAL) }
        val shadow = shape.extractAlpha(blur, offset)
        Canvas(result).run {
            drawBitmap(
                shadow,
                offset[0].toFloat(),
                offset[1] + SHADOW_OFFSET * dp,
                Paint().apply { color = SHADOW_COLOR },
            )
            drawBitmap(shape, 0f, 0f, null)
        }
        return result
    }

    private data class Level(val height: Float, val label: String, val color: Int)

    private data class ChartBitmaps(val grid: Bitmap, val line: Bitmap, val hours: Bitmap)

    private fun measuredTextHeight(
        context: Context,
        text: String,
        sp: Float,
        bold: Boolean,
        widthPx: Int,
        maxLines: Int,
    ): Int {
        if (text.isEmpty() || widthPx <= 0) return 0
        return StaticLayout.Builder
            .obtain(text, 0, text.length, textPaint(context, sp, bold), widthPx)
            .setMaxLines(maxLines)
            .setEllipsize(TextUtils.TruncateAt.END)
            .build()
            .height + (2 * TEXT_PADDING * context.resources.displayMetrics.density).toInt()
    }

    private fun textPaint(context: Context, sp: Float, bold: Boolean) =
        TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            textSize =
                TypedValue.applyDimension(
                    TypedValue.COMPLEX_UNIT_SP,
                    sp,
                    context.resources.displayMetrics,
                )
            if (bold) typeface = Typeface.DEFAULT_BOLD
        }

    /** Whether all of [text] shows on the two lines it has. */
    private fun fits(context: Context, text: String, sp: Float, bold: Boolean, widthPx: Int): Boolean {
        if (widthPx <= 0) return false
        val paint = textPaint(context, sp, bold)
        // A longer word would be broken in the middle.
        return text.split(' ').all { paint.measureText(it) <= widthPx } &&
            StaticLayout.Builder.obtain(text, 0, text.length, paint, widthPx).build().lineCount <= 2
    }

    /** The room that widget_temperature takes, with its margin and padding. */
    private fun temperatureWidth(context: Context, text: String, sp: Float): Int {
        val dp = context.resources.displayMetrics.density
        return ceil(
                textPaint(context, sp, bold = false).measureText(text) +
                    (TEMPERATURE_MARGIN + 2 * TEXT_PADDING) * dp)
            .toInt()
    }

    /**
     * The intensity guide lines, rain line and clock times below it, or null when it stays dry.
     * White, like the texts, with the map's colours below the rain line.
     */
    private fun chart(
        context: Context,
        content: JSONObject,
        now: Long,
        widthDp: Int,
        availableHeightPx: Int,
        hasShadow: Boolean,
    ): ChartBitmaps? {
        val step = content.getLong("stepMs")
        val points = content.getJSONArray("bars").objects().filter { it.getLong("at") + step > now }
        if (points.none { it.getDouble("height") > 0 }) return null

        val metrics = context.resources.displayMetrics
        fun px(unit: Int, value: Float) = TypedValue.applyDimension(unit, value, metrics)
        val dp = px(TypedValue.COMPLEX_UNIT_DIP, 1f)
        val width = (widthDp * dp).toInt().coerceAtLeast(1)

        val hoursTextPaint =
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.WHITE
                textSize = px(TypedValue.COMPLEX_UNIT_SP, 11f)
            }
        val hoursHeightPx = hoursTextPaint.fontMetrics.run { bottom - top }.toInt() + 1

        val levels =
            content.optJSONArray("levels")?.objects()?.mapNotNull { obj ->
                val label = obj.optString("label", "")
                val h = obj.optDouble("height", Double.NaN)
                if (label.isEmpty() || h.isNaN() || h <= 0.0 || h >= 1.0) null
                else Level(h.toFloat(), label, obj.optInt("color", Color.WHITE))
            } ?: emptyList()

        val fontScale = context.resources.configuration.fontScale
        val levelTextPaint =
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.WHITE
                textSize = LEVEL_TEXT_SP * dp * fontScale.coerceAtMost(MAX_LEVEL_FONT_SCALE)
            }
        val labelGap = 6f * dp
        // The map's colour for this much rain, before its name.
        val dotRadius = 4f * dp
        val dotWidth = 2 * dotRadius + 4f * dp
        val maxLabelWidth = levels.maxOfOrNull { dotWidth + levelTextPaint.measureText(it.label) } ?: 0f
        val showLevelLabels =
            levels.isNotEmpty() && width - maxLabelWidth - labelGap >= MIN_PLOT_WIDTH * dp
        val plotWidth =
            if (showLevelLabels) width - maxLabelWidth - labelGap else width.toFloat()

        val start = points.first().getLong("at")
        val end = if (points.size == 1) start + step else points.last().getLong("at")
        fun x(time: Long) = (time - start).toFloat() / (end - start) * plotWidth

        val chartHeightPx =
            (availableHeightPx - hoursHeightPx).coerceAtLeast((MIN_CHART_HEIGHT * dp).toInt())
        val chartHeight = chartHeightPx.toFloat()
        val strokeWidth = 2.5f * dp
        val halfStroke = strokeWidth / 2f
        val topPad = halfStroke
        val bottomY = chartHeight - halfStroke
        val plotHeight = bottomY - topPad
        fun y(height: Float) = bottomY - height.coerceIn(0f, 1f) * plotHeight

        val gridBitmap = Bitmap.createBitmap(width, chartHeightPx, Bitmap.Config.ARGB_8888)
        if (showLevelLabels) {
            val gridLinePaint =
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = Color.argb(110, 255, 255, 255)
                    style = Paint.Style.STROKE
                    this.strokeWidth = 1f * dp
                }
            val dotPaint = Paint(Paint.ANTI_ALIAS_FLAG)
            val fm = levelTextPaint.fontMetrics
            val minLabelHeight = fm.bottom - fm.top
            val minGap = 1f * dp
            var lastBottom = Float.NEGATIVE_INFINITY
            Canvas(gridBitmap).run {
                if (chartHeight >= minLabelHeight) {
                    for ((levelHeight, label, levelColor) in levels.sortedByDescending { it.height }) {
                        val ly = y(levelHeight)
                        val baseline =
                            (ly - (fm.ascent + fm.descent) / 2f).coerceIn(
                                -fm.top,
                                chartHeight - fm.bottom,
                            )
                        val ascentTop = baseline + fm.ascent
                        if (ascentTop < lastBottom + minGap) continue
                        drawLine(0f, ly, plotWidth, ly, gridLinePaint)
                        dotPaint.color = levelColor
                        drawCircle(
                            plotWidth + labelGap + dotRadius,
                            baseline + (fm.ascent + fm.descent) / 2f,
                            dotRadius,
                            dotPaint,
                        )
                        drawText(label, plotWidth + labelGap + dotWidth, baseline, levelTextPaint)
                        lastBottom = baseline + fm.descent
                    }
                }
            }
        }

        val xs: FloatArray
        val ys: FloatArray
        if (points.size == 1) {
            val singleY = y(points.first().getDouble("height").toFloat())
            xs = floatArrayOf(0f, plotWidth)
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
        // Not in what an older version of the app saved.
        val colors = content.optJSONArray("colors")?.objects() ?: emptyList()
        val fillPaint =
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.FILL
                if (colors.isEmpty()) {
                    color = Color.argb(77, 255, 255, 255)
                } else {
                    // Each colour from its start to the next one: sharp edges, as in the app.
                    val starts = colors.map { it.getDouble("height").toFloat() }
                    shader =
                        LinearGradient(
                            0f,
                            y(0f),
                            0f,
                            y(1f),
                            colors.flatMap { c -> List(2) { c.getInt("color") } }.toIntArray(),
                            (starts.zip(starts.drop(1) + 1f).flatMap { it.toList() }).toFloatArray(),
                            Shader.TileMode.CLAMP,
                        )
                }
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

        val hoursBitmap = Bitmap.createBitmap(width, hoursHeightPx, Bitmap.Config.ARGB_8888)
        Canvas(hoursBitmap).run {
            var free = 0f
            for (hour in content.getJSONArray("hours").objects()) {
                val label = hour.getString("label")
                val labelWidth = hoursTextPaint.measureText(label)
                val left = x(hour.getLong("at")) - labelWidth / 2
                if (left < free || left + labelWidth > width) continue
                drawText(label, left, -hoursTextPaint.fontMetrics.top, hoursTextPaint)
                free = left + labelWidth + 8 * dp
            }
        }
        fun finish(shape: Bitmap) = if (hasShadow) withShadow(shape, dp) else shape
        return ChartBitmaps(finish(gridBitmap), finish(lineBitmap), finish(hoursBitmap))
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

    companion object {
        /** Where the opacity of the background of widget [id] is, in percent. */
        fun backgroundKey(id: Int) = "rain_widget_background_$id"

        /** Where it is whether widget [id] has a shadow behind its texts, icons and chart. */
        fun shadowKey(id: Int) = "rain_widget_shadow_$id"

        private const val ACTION_REFRESH = "com.casteleijn.openrain.REFRESH_WIDGET"
        private const val CONTENT_KEY = "rain_widget"

        // In dp.
        private const val PADDING = 28
        private const val VERTICAL_PADDING = 26 // 10dp top + 10dp bottom + 6dp chart top margin
        private const val LOW_PADDING = 4 // top and bottom, without the footer
        private const val HEADER_ICON_SIZE = 28
        private const val REFRESH_ICON_SIZE = 24
        private const val HEADER_ICON_WIDTH = 38 // 28dp icon + 10dp marginEnd
        private const val TEMPERATURE_MARGIN = 8
        private const val FOOTER_HEIGHT = 36
        private const val MIN_CHART_HEIGHT = 24
        private const val MIN_PLOT_WIDTH = 56
        private const val FOOTER_MIN_HEIGHT = 100
        private const val CHART_MIN_HEIGHT = 150
        private const val LARGE_TEXT_MIN_WIDTH = 250

        private const val LEVEL_TEXT_SP = 10f
        private const val MAX_LEVEL_FONT_SCALE = 1.5f

        // As in rain_widget_content.xml. The padding keeps the shadow from being cut off.
        private const val TEXT_PADDING = 2
        private const val SHADOW_RADIUS = 2f
        private const val SHADOW_OFFSET = 0.5f
        private const val SHADOW_COLOR = 0xFF000000.toInt()
    }
}
