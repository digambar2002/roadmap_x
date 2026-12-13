package com.naviwix.roadmapx

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.content.res.ColorStateList
import android.graphics.Color
import android.os.Build
import android.os.Bundle
import android.view.View
import android.widget.RemoteViews

private const val DONE_GREEN = 0xFF34D399.toInt()
private const val TODO_DOT = 0xFF2F333C.toInt()

/** Shared behaviour for the habit widgets: tap a habit to tick it. */
abstract class HabitWidgetBase : AppWidgetProvider() {
    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        WidgetUpdater.updateAll(context)
    }

    override fun onAppWidgetOptionsChanged(context: Context, mgr: AppWidgetManager, id: Int, newOptions: Bundle) {
        WidgetUpdater.updateAll(context)
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == WidgetUpdater.ACTION_TOGGLE_HABIT) {
            val uid = intent.getStringExtra(WidgetUpdater.EXTRA_HABIT_UID)
            if (!uid.isNullOrEmpty()) WidgetData.toggleHabit(context, uid)
            return
        }
        super.onReceive(context, intent)
    }
}

internal fun RemoteViews.tint(viewId: Int, color: Int) {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
        setColorStateList(viewId, "setImageTintList", ColorStateList.valueOf(color))
    } else {
        setInt(viewId, "setColorFilter", color)
    }
}

private fun streakText(n: Int) = when (n) {
    0 -> "Not started"
    1 -> "1-day streak"
    else -> "$n-day streak"
}

class HabitsWidgetProvider : HabitWidgetBase() {
    companion object {
        private val tiles = intArrayOf(R.id.tile_0, R.id.tile_1, R.id.tile_2, R.id.tile_3, R.id.tile_4, R.id.tile_5)
        private val dots = intArrayOf(R.id.tile_0_dot, R.id.tile_1_dot, R.id.tile_2_dot, R.id.tile_3_dot, R.id.tile_4_dot, R.id.tile_5_dot)
        private val checks = intArrayOf(R.id.tile_0_check, R.id.tile_1_check, R.id.tile_2_check, R.id.tile_3_check, R.id.tile_4_check, R.id.tile_5_check)
        private val labels = intArrayOf(R.id.tile_0_label, R.id.tile_1_label, R.id.tile_2_label, R.id.tile_3_label, R.id.tile_4_label, R.id.tile_5_label)
        private val streaks = intArrayOf(R.id.tile_0_streak, R.id.tile_1_streak, R.id.tile_2_streak, R.id.tile_3_streak, R.id.tile_4_streak, R.id.tile_5_streak)
        private val rows = intArrayOf(R.id.habits_row_0, R.id.habits_row_1, R.id.habits_row_2)

        fun update(context: Context, mgr: AppWidgetManager, id: Int) {
            try {
                val data = WidgetData.habitsToday(context)
                val v = RemoteViews(context.packageName, R.layout.widget_habits)

                // Rows that fit: header ~72dp, each row 58dp.
                val heightDp = mgr.getAppWidgetOptions(id)?.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 0) ?: 0
                val fitRows = if (heightDp <= 0) 2 else ((heightDp - 28 - 72) / 58).coerceIn(1, 3)

                v.setTextViewText(
                    R.id.habits_subtitle,
                    if (data.total == 0) WidgetData.headerDate()
                    else "${data.done} of ${data.total} done · ${WidgetData.headerDate()}"
                )
                v.setTextViewText(R.id.habits_streak_text, data.streak.toString())
                v.setViewVisibility(R.id.habits_streak, if (data.streak > 0) View.VISIBLE else View.GONE)
                v.setProgressBar(R.id.habits_progress, 100, if (data.total == 0) 0 else data.done * 100 / data.total, false)

                val open = WidgetUpdater.openApp(context, "habits", 10)
                v.setOnClickPendingIntent(R.id.habits_header, open)
                v.setOnClickPendingIntent(R.id.habits_empty, open)

                val empty = data.habits.isEmpty()
                v.setViewVisibility(R.id.habits_empty, if (empty) View.VISIBLE else View.GONE)
                v.setViewVisibility(R.id.habits_progress, if (empty) View.GONE else View.VISIBLE)

                // Unticked habits first, so the ones still to do are visible.
                val shown = data.habits.sortedBy { it.checked }.take(fitRows * 2)
                for (r in rows.indices) {
                    val visible = !empty && r < fitRows && shown.size > r * 2
                    v.setViewVisibility(rows[r], if (visible) View.VISIBLE else View.GONE)
                }
                for (i in tiles.indices) {
                    val h = shown.getOrNull(i)
                    if (h == null) {
                        v.setViewVisibility(tiles[i], View.INVISIBLE)
                        continue
                    }
                    v.setViewVisibility(tiles[i], View.VISIBLE)
                    v.setInt(tiles[i], "setBackgroundResource", if (h.checked) R.drawable.widget_tile_done else R.drawable.widget_tile)
                    v.tint(dots[i], if (h.checked) DONE_GREEN else (h.color and 0x00FFFFFF) or 0x55000000)
                    v.setViewVisibility(checks[i], if (h.checked) View.VISIBLE else View.GONE)
                    v.setTextViewText(labels[i], h.label)
                    v.setTextViewText(streaks[i], streakText(h.streak))
                    v.setOnClickPendingIntent(
                        tiles[i],
                        WidgetUpdater.pendingBroadcast(
                            context, HabitsWidgetProvider::class.java, WidgetUpdater.ACTION_TOGGLE_HABIT, 2000 + id * 10 + i, h.uid
                        )
                    )
                }
                mgr.updateAppWidget(id, v)
            } catch (e: Exception) {
                android.util.Log.e("HabitsWidget", "update failed", e)
            }
        }
    }
}

class HabitsCompactWidgetProvider : HabitWidgetBase() {
    companion object {
        private val tiles = intArrayOf(R.id.c_0, R.id.c_1, R.id.c_2, R.id.c_3)
        private val texts = intArrayOf(R.id.c_0_text, R.id.c_1_text, R.id.c_2_text, R.id.c_3_text)
        private val checks = intArrayOf(R.id.c_0_check, R.id.c_1_check, R.id.c_2_check, R.id.c_3_check)

        fun update(context: Context, mgr: AppWidgetManager, id: Int) {
            try {
                val data = WidgetData.habitsToday(context)
                val v = RemoteViews(context.packageName, R.layout.widget_habits_compact)
                v.setTextViewText(R.id.compact_count, if (data.total == 0) "" else "${data.done}/${data.total}")
                v.setOnClickPendingIntent(R.id.compact_root, WidgetUpdater.openApp(context, "habits", 11))
                val empty = data.habits.isEmpty()
                v.setViewVisibility(R.id.compact_empty, if (empty) View.VISIBLE else View.GONE)
                v.setViewVisibility(R.id.c_row_0, if (empty) View.GONE else View.VISIBLE)
                v.setViewVisibility(R.id.c_row_1, if (empty || data.habits.size <= 2) View.GONE else View.VISIBLE)
                val shown = data.habits.sortedBy { it.checked }.take(4)
                for (i in tiles.indices) {
                    val h = shown.getOrNull(i)
                    if (h == null) {
                        v.setViewVisibility(tiles[i], View.INVISIBLE)
                        continue
                    }
                    v.setViewVisibility(tiles[i], View.VISIBLE)
                    v.setInt(tiles[i], "setBackgroundResource", if (h.checked) R.drawable.widget_tile_done else R.drawable.widget_tile)
                    v.setTextViewText(texts[i], if (h.checked) "" else h.initial)
                    v.setViewVisibility(checks[i], if (h.checked) View.VISIBLE else View.GONE)
                    v.tint(checks[i], DONE_GREEN)
                    v.setContentDescription(tiles[i], (if (h.checked) "Undo " else "Mark done: ") + h.label)
                    v.setOnClickPendingIntent(
                        tiles[i],
                        WidgetUpdater.pendingBroadcast(
                            context, HabitsCompactWidgetProvider::class.java, WidgetUpdater.ACTION_TOGGLE_HABIT, 3000 + id * 10 + i, h.uid
                        )
                    )
                }
                mgr.updateAppWidget(id, v)
            } catch (e: Exception) {
                android.util.Log.e("HabitsCompactWidget", "update failed", e)
            }
        }
    }
}

class NextHabitWidgetProvider : HabitWidgetBase() {
    companion object {
        fun update(context: Context, mgr: AppWidgetManager, id: Int) {
            try {
                val data = WidgetData.habitsToday(context)
                val v = RemoteViews(context.packageName, R.layout.widget_next_habit)
                val open = WidgetUpdater.openApp(context, "habits", 12)
                v.setOnClickPendingIntent(R.id.next_root, open)
                val next = data.habits.firstOrNull { !it.checked }
                when {
                    data.habits.isEmpty() -> {
                        v.setTextViewText(R.id.next_kicker, "HABITS")
                        v.setTextViewText(R.id.next_title, "No habits yet")
                        v.setTextViewText(R.id.next_sub, "Add one in RoadmapX")
                        v.setTextViewText(R.id.next_btn, "Open app")
                        v.setOnClickPendingIntent(R.id.next_btn, open)
                    }
                    next == null -> {
                        v.setTextViewText(R.id.next_kicker, "TODAY")
                        v.setTextViewText(R.id.next_title, "All done for today")
                        v.setTextViewText(
                            R.id.next_sub,
                            if (data.streak > 0) "${data.streak}-day streak" else "${data.total} habits ticked"
                        )
                        v.setTextViewText(R.id.next_btn, "See habits")
                        v.setOnClickPendingIntent(R.id.next_btn, open)
                    }
                    else -> {
                        v.setTextViewText(R.id.next_kicker, "NEXT HABIT")
                        v.setTextViewText(R.id.next_title, next.label)
                        v.setTextViewText(R.id.next_sub, streakText(next.streak))
                        v.setTextViewText(R.id.next_btn, "Mark done")
                        v.setOnClickPendingIntent(
                            R.id.next_btn,
                            WidgetUpdater.pendingBroadcast(
                                context, NextHabitWidgetProvider::class.java, WidgetUpdater.ACTION_TOGGLE_HABIT, 4000 + id, next.uid
                            )
                        )
                    }
                }
                mgr.updateAppWidget(id, v)
            } catch (e: Exception) {
                android.util.Log.e("NextHabitWidget", "update failed", e)
            }
        }
    }
}
