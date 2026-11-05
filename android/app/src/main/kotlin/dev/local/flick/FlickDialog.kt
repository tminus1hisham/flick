package dev.local.flick

import android.app.Activity
import android.app.Dialog
import android.graphics.Typeface
import android.graphics.drawable.ColorDrawable
import android.graphics.drawable.Drawable
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.StateListDrawable
import android.util.TypedValue
import android.view.Gravity
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import io.flutter.FlutterInjector

// The Afterglow tokens these pages need; lib/theme.dart holds the originals.
private const val BACKGROUND = 0xFF080808.toInt()
private const val SURFACE_1 = 0xFF141414.toInt()
private const val SURFACE_2 = 0xFF242424.toInt()
private const val OUTLINE = 0xFF454545.toInt()
private const val TEXT_PRIMARY = 0xFFF4F7FA.toInt()
private const val TEXT_SECONDARY = 0xFFB5B5B5.toInt()
private const val ACCENT = 0xFFD91C2B.toInt()
private const val ON_ACCENT = 0xFFFFFFFF.toInt()

private fun Activity.dp(value: Int): Int =
    TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, value.toFloat(), resources.displayMetrics).toInt()

private fun Activity.manrope(weight: Int): Typeface? = try {
    val key = FlutterInjector.instance().flutterLoader().getLookupKeyForAsset("assets/fonts/Manrope-$weight.ttf")
    Typeface.createFromAsset(assets, key)
} catch (_: RuntimeException) {
    null // The system font still reads fine.
}

/** A full-screen page in the app's colours, for the provider pages that have to be native. */
fun flickDialog(activity: Activity): Dialog = Dialog(activity, android.R.style.Theme_Material_NoActionBar).also {
    it.window?.setBackgroundDrawable(ColorDrawable(BACKGROUND))
}

fun flickMessage(activity: Activity, message: String): TextView = TextView(activity).apply {
    text = message
    setTextColor(TEXT_SECONDARY)
    setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f)
    activity.manrope(500)?.let { typeface = it }
    setPadding(activity.dp(20), activity.dp(16), activity.dp(20), activity.dp(16))
}

/** The app's button: 48 dp, 12 dp corners, a 3 dp ring under a remote's focus. */
fun flickButton(activity: Activity, label: String, primary: Boolean = false): Button =
    Button(activity, null, 0).apply {
        text = label
        isAllCaps = false
        gravity = Gravity.CENTER
        minHeight = activity.dp(48)
        minimumHeight = activity.dp(48)
        setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f)
        setTextColor(if (primary) ON_ACCENT else TEXT_PRIMARY)
        activity.manrope(600)?.let { typeface = it }
        val fill = if (primary) ACCENT else SURFACE_1
        fun shape(color: Int, strokeDp: Int, stroke: Int): Drawable = GradientDrawable().apply {
            cornerRadius = activity.dp(12).toFloat()
            setColor(color)
            if (strokeDp > 0) setStroke(activity.dp(strokeDp), stroke)
        }
        background = StateListDrawable().apply {
            addState(intArrayOf(android.R.attr.state_focused), shape(fill, 3, TEXT_PRIMARY))
            addState(intArrayOf(android.R.attr.state_pressed), shape(if (primary) ACCENT else SURFACE_2, 1, OUTLINE))
            addState(intArrayOf(), shape(fill, if (primary) 0 else 1, OUTLINE))
        }
    }

/** Room around a button at the foot of a page, or beside another. */
fun flickButtonParams(activity: Activity, weighted: Boolean = false): LinearLayout.LayoutParams {
    val margin = activity.dp(8)
    return (if (weighted) LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        else LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT))
        .apply { setMargins(margin, margin, margin, margin) }
}
