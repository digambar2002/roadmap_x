package com.naviwix.roadmapx

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetBackgroundIntent

class TodayTasksWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        WidgetUpdater.updateAll(context)
    }

    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            ACTION_COMPLETE_TASK -> {
                val taskId = intent.getLongExtra(EXTRA_TASK_ID, -1L)
                if (taskId != -1L) completeTask(context, taskId)
            }
            ACTION_OPEN_TASK -> {
                val taskId = intent.getLongExtra(EXTRA_TASK_ID, -1L)
                context.startActivity(Intent(context, MainActivity::class.java).apply {
                    action = Intent.ACTION_VIEW
                    data = Uri.parse("roadmapx://roadmapx/today?taskId=$taskId")
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
                })
            }
            ACTION_REFRESH -> WidgetUpdater.updateAll(context)
            else -> super.onReceive(context, intent)
        }
    }

    private fun completeTask(context: Context, taskId: Long) {
        try {
            WidgetData.removeTask(context, taskId)
            WidgetUpdater.updateAll(context)
            HomeWidgetBackgroundIntent.getBroadcast(
                context, Uri.parse("roadmapx://complete?taskId=$taskId")
            ).send()
        } catch (e: Exception) {
            e.printStackTrace()
        }
    }

    companion object {
        const val ACTION_COMPLETE_TASK = "com.naviwix.roadmapx.ACTION_COMPLETE_TASK"
        const val ACTION_OPEN_TASK = "com.naviwix.roadmapx.ACTION_OPEN_TASK"
        const val ACTION_REFRESH = "com.naviwix.roadmapx.ACTION_REFRESH"
        const val EXTRA_TASK_ID = "com.naviwix.roadmapx.EXTRA_TASK_ID"

        fun updateAppWidget(context: Context, appWidgetManager: AppWidgetManager, appWidgetId: Int) {
            try {
                val views = RemoteViews(context.packageName, R.layout.widget_today_tasks)

                val tasks = WidgetData.tasks(context)
                val left = tasks.count { it.overdue || it.dueToday }
                val subtitle = when {
                    tasks.isEmpty() -> WidgetData.headerDate()
                    left == 0 -> "Nothing due today · ${tasks.size} upcoming"
                    else -> "$left left today"
                }
                views.setTextViewText(R.id.widget_subtitle, subtitle)

                val serviceIntent = Intent(context, TodayTasksWidgetService::class.java).apply {
                    putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId)
                    data = Uri.parse(toUri(Intent.URI_INTENT_SCHEME))
                }
                views.setRemoteAdapter(R.id.widget_task_list, serviceIntent)
                views.setEmptyView(R.id.widget_task_list, R.id.widget_empty_view)

                val today = WidgetUpdater.openApp(context, "today", 0)
                views.setOnClickPendingIntent(R.id.widget_header, today)
                views.setOnClickPendingIntent(R.id.widget_empty_view, today)
                views.setOnClickPendingIntent(R.id.widget_add_btn, WidgetUpdater.openApp(context, "add", 3))

                val templateFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
                } else {
                    PendingIntent.FLAG_UPDATE_CURRENT
                }
                views.setPendingIntentTemplate(
                    R.id.widget_task_list,
                    PendingIntent.getBroadcast(
                        context, 100, Intent(context, TodayTasksWidgetProvider::class.java), templateFlags
                    )
                )
                appWidgetManager.updateAppWidget(appWidgetId, views)
            } catch (e: Exception) {
                android.util.Log.e("TodayTasksWidget", "Error updating widget $appWidgetId", e)
            }
        }
    }
}
