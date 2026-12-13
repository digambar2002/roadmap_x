package com.naviwix.roadmapx

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.net.Uri
import android.os.Build
import es.antonborri.home_widget.HomeWidgetBackgroundIntent
import es.antonborri.home_widget.HomeWidgetPlugin
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale

/**
 * Everything the widgets show is worked out here, at draw time, from raw
 * data the app saves (habits with their schedules and streak counts, tasks
 * with their due dates). "Today", "Overdue", the date and which habits are
 * ticked therefore stay right after midnight or a time change even when the
 * app has not run since.
 */
object WidgetData {
    const val ACCENT = 0xFF5B9CF6.toInt()
    private val keyFormat = SimpleDateFormat("yyyy-MM-dd", Locale.US)

    fun prefs(context: Context): SharedPreferences = HomeWidgetPlugin.getData(context)

    fun dayKey(cal: Calendar): String = keyFormat.format(cal.time)

    fun today(): Calendar = Calendar.getInstance().apply {
        set(Calendar.HOUR_OF_DAY, 0); set(Calendar.MINUTE, 0)
        set(Calendar.SECOND, 0); set(Calendar.MILLISECOND, 0)
    }

    private fun parseDay(key: String): Calendar? = try {
        val d = keyFormat.parse(key) ?: null
        d?.let { Calendar.getInstance().apply { time = it } }
    } catch (_: Exception) {
        null
    }

    /** 1 = Monday … 7 = Sunday, as the app stores repeat days. */
    private fun weekday(cal: Calendar): Int =
        ((cal.get(Calendar.DAY_OF_WEEK) + 5) % 7) + 1

    private fun daysBetween(from: Calendar, to: Calendar): Int {
        val a = from.clone() as Calendar
        var n = 0
        if (a.before(to)) {
            while (a.before(to) && n < 4000) { a.add(Calendar.DAY_OF_MONTH, 1); n++ }
            return n
        }
        while (to.before(a) && n < 4000) { a.add(Calendar.DAY_OF_MONTH, -1); n-- }
        return n
    }

    fun headerDate(): String =
        SimpleDateFormat("EEE, d MMM", Locale.getDefault()).format(Calendar.getInstance().time)

    // ── Habits ───────────────────────────────────────────

    data class HabitItem(
        val uid: String,
        val label: String,
        val color: Int,
        val checked: Boolean,
        val streak: Int,
    ) {
        val initial: String get() = label.trim().take(1).uppercase()
    }

    data class HabitsToday(
        val habits: List<HabitItem>,
        val done: Int,
        val total: Int,
        val streak: Int,
    )

    fun habitsToday(context: Context): HabitsToday {
        val p = prefs(context)
        val today = today()
        val todayKey = dayKey(today)
        val syncDay = parseDay(p.getString("habits_sync_day", "") ?: "") ?: today
        val syncKey = dayKey(syncDay)
        val gap = daysBetween(syncDay, today)
        val overallBase = p.getInt("habits_overall_base", 0)

        val arr = try {
            JSONArray(p.getString("habits_json", "[]") ?: "[]")
        } catch (_: Exception) {
            JSONArray()
        }
        val list = mutableListOf<HabitItem>()
        var syncDayExpected = 0
        var syncDayChecked = 0
        for (i in 0 until arr.length()) {
            val o = arr.optJSONObject(i) ?: continue
            val days = o.optJSONArray("days")
            fun scheduled(cal: Calendar): Boolean {
                if (days == null || days.length() == 0) return true
                val wd = weekday(cal)
                for (j in 0 until days.length()) if (days.optInt(j) == wd) return true
                return false
            }
            val last = o.optString("lastChecked", "")
            val streakBase = o.optInt("streakBase", 0)
            if (scheduled(syncDay)) {
                syncDayExpected++
                if (last == syncKey) syncDayChecked++
            }
            if (!scheduled(today)) continue
            val checked = last == todayKey
            val base = when {
                gap <= 0 -> streakBase
                gap == 1 -> when {
                    last == syncKey -> streakBase + 1
                    !scheduled(syncDay) -> streakBase
                    else -> 0
                }
                else -> 0
            }
            list.add(
                HabitItem(
                    uid = o.optString("uid"),
                    label = o.optString("label"),
                    color = o.optInt("color", 0xFF10B981.toInt()),
                    checked = checked,
                    streak = base + if (checked) 1 else 0,
                )
            )
        }
        val done = list.count { it.checked }
        val todayComplete = list.isNotEmpty() && done == list.size
        val base = when {
            gap <= 0 -> overallBase
            gap == 1 -> if (syncDayExpected > 0 && syncDayChecked == syncDayExpected) overallBase + 1 else 0
            else -> 0
        }
        return HabitsToday(list, done, list.size, base + if (todayComplete) 1 else 0)
    }

    /**
     * Ticks or unticks a habit for today: shown at once, then written to the
     * app's database in the background (and on next launch if that fails).
     */
    fun toggleHabit(context: Context, uid: String) {
        val p = prefs(context)
        val todayKey = dayKey(today())
        val arr = try {
            JSONArray(p.getString("habits_json", "[]") ?: "[]")
        } catch (_: Exception) {
            return
        }
        var newValue = true
        for (i in 0 until arr.length()) {
            val o = arr.optJSONObject(i) ?: continue
            if (o.optString("uid") != uid) continue
            newValue = o.optString("lastChecked", "") != todayKey
            o.put("lastChecked", if (newValue) todayKey else "")
        }
        val pending = try {
            JSONArray(p.getString("pending_habit_toggles", "[]") ?: "[]")
        } catch (_: Exception) {
            JSONArray()
        }
        pending.put(JSONObject().put("uid", uid).put("day", todayKey).put("value", newValue))
        p.edit()
            .putString("habits_json", arr.toString())
            .putString("pending_habit_toggles", pending.toString())
            .commit()
        WidgetUpdater.updateAll(context)
        try {
            HomeWidgetBackgroundIntent.getBroadcast(
                context,
                Uri.parse("roadmapx://habit?uid=${Uri.encode(uid)}&day=$todayKey&value=$newValue")
            ).send()
        } catch (e: Exception) {
            e.printStackTrace()
        }
    }

    // ── Tasks ────────────────────────────────────────────

    data class TaskItem(
        val id: Long,
        val title: String,
        val goal: String,
        val badge: String,
        val overdue: Boolean,
        val dueToday: Boolean,
        val rank: Int,
        val dueMillis: Long,
    )

    fun tasks(context: Context): List<TaskItem> {
        val arr = try {
            JSONArray(prefs(context).getString("tasks_json", "[]") ?: "[]")
        } catch (_: Exception) {
            JSONArray()
        }
        val today = today()
        val horizon = (today.clone() as Calendar).apply { add(Calendar.DAY_OF_MONTH, 7) }
        val time = SimpleDateFormat("h:mm a", Locale.getDefault())
        val weekday = SimpleDateFormat("EEE", Locale.getDefault())
        val date = SimpleDateFormat("d MMM", Locale.getDefault())
        val out = mutableListOf<TaskItem>()
        for (i in 0 until arr.length()) {
            val o = arr.optJSONObject(i) ?: continue
            val dueMillis = o.optLong("dueMillis", -1L)
            var badge = ""
            var overdue = false
            var dueToday = false
            var rank = 4
            if (dueMillis > 0) {
                val due = Calendar.getInstance().apply { timeInMillis = dueMillis }
                val dueDay = (due.clone() as Calendar).apply {
                    set(Calendar.HOUR_OF_DAY, 0); set(Calendar.MINUTE, 0)
                    set(Calendar.SECOND, 0); set(Calendar.MILLISECOND, 0)
                }
                when {
                    dueDay.before(today) -> { overdue = true; badge = "Overdue"; rank = 0 }
                    dueDay == today || dayKey(dueDay) == dayKey(today) -> {
                        dueToday = true; rank = 1
                        badge = if (o.optBoolean("hasTime", false)) time.format(due.time) else "Today"
                    }
                    !dueDay.after(horizon) -> { badge = weekday.format(due.time); rank = 2 }
                    else -> { badge = date.format(due.time); rank = 3 }
                }
            }
            out.add(
                TaskItem(
                    id = o.optLong("id"),
                    title = o.optString("title"),
                    goal = o.optString("goalTitle"),
                    badge = badge,
                    overdue = overdue,
                    dueToday = dueToday,
                    rank = rank,
                    dueMillis = dueMillis,
                )
            )
        }
        return out.sortedWith(compareBy({ it.rank }, { if (it.dueMillis > 0) it.dueMillis else Long.MAX_VALUE }))
    }

    fun removeTask(context: Context, taskId: Long) {
        val p = prefs(context)
        val arr = try {
            JSONArray(p.getString("tasks_json", "[]") ?: "[]")
        } catch (_: Exception) {
            return
        }
        val kept = JSONArray()
        for (i in 0 until arr.length()) {
            val o = arr.optJSONObject(i) ?: continue
            if (o.optLong("id", -1L) != taskId) kept.put(o)
        }
        val pending = try {
            JSONArray(p.getString("pending_completed_task_ids", "[]") ?: "[]")
        } catch (_: Exception) {
            JSONArray()
        }
        pending.put(taskId)
        p.edit()
            .putString("tasks_json", kept.toString())
            .putString("pending_completed_task_ids", pending.toString())
            .commit()
    }
}

/** Redraws every RoadmapX widget and books the next automatic redraw. */
object WidgetUpdater {
    const val ACTION_TICK = "com.naviwix.roadmapx.WIDGET_TICK"

    fun updateAll(context: Context) {
        val mgr = AppWidgetManager.getInstance(context)
        fun ids(cls: Class<*>) = mgr.getAppWidgetIds(ComponentName(context, cls)) ?: IntArray(0)

        val taskIds = ids(TodayTasksWidgetProvider::class.java)
        for (id in taskIds) TodayTasksWidgetProvider.updateAppWidget(context, mgr, id)
        if (taskIds.isNotEmpty()) mgr.notifyAppWidgetViewDataChanged(taskIds, R.id.widget_task_list)

        for (id in ids(HabitsWidgetProvider::class.java)) HabitsWidgetProvider.update(context, mgr, id)
        for (id in ids(HabitsCompactWidgetProvider::class.java)) HabitsCompactWidgetProvider.update(context, mgr, id)
        for (id in ids(NextHabitWidgetProvider::class.java)) NextHabitWidgetProvider.update(context, mgr, id)

        scheduleMidnight(context)
    }

    /** Wakes the widgets just after midnight so the new day shows. */
    private fun scheduleMidnight(context: Context) {
        val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        val next = WidgetData.today().apply {
            add(Calendar.DAY_OF_MONTH, 1)
            add(Calendar.SECOND, 5)
        }
        val intent = Intent(context, WidgetTickReceiver::class.java).apply { action = ACTION_TICK }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
        val pi = PendingIntent.getBroadcast(context, 4242, intent, flags)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next.timeInMillis, pi)
            } else {
                am.set(AlarmManager.RTC_WAKEUP, next.timeInMillis, pi)
            }
        } catch (e: Exception) {
            e.printStackTrace()
        }
    }

    fun pendingBroadcast(context: Context, cls: Class<*>, action: String, code: Int, extra: String? = null): PendingIntent {
        val intent = Intent(context, cls).apply {
            this.action = action
            if (extra != null) {
                putExtra(EXTRA_HABIT_UID, extra)
                // Distinct data so each tile keeps its own PendingIntent.
                data = Uri.parse("roadmapx-widget://$action/$code/${Uri.encode(extra)}")
            }
        }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
        return PendingIntent.getBroadcast(context, code, intent, flags)
    }

    fun openApp(context: Context, path: String, code: Int): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            action = Intent.ACTION_VIEW
            data = Uri.parse("roadmapx://roadmapx/$path")
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
        return PendingIntent.getActivity(context, code, intent, flags)
    }

    const val ACTION_TOGGLE_HABIT = "com.naviwix.roadmapx.ACTION_TOGGLE_HABIT"
    const val EXTRA_HABIT_UID = "com.naviwix.roadmapx.EXTRA_HABIT_UID"
}

/** Midnight, a clock or timezone change, a reboot or an app update: redraw. */
class WidgetTickReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        WidgetUpdater.updateAll(context)
    }
}
