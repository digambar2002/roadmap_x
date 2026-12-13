package com.naviwix.roadmapx

import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.view.View
import android.widget.RemoteViews
import android.widget.RemoteViewsService

class TodayTasksWidgetService : RemoteViewsService() {
    override fun onGetViewFactory(intent: Intent): RemoteViewsFactory =
        TodayTasksRemoteViewsFactory(applicationContext)
}

class TodayTasksRemoteViewsFactory(private val context: Context) :
    RemoteViewsService.RemoteViewsFactory {

    private var tasks: List<WidgetData.TaskItem> = emptyList()

    override fun onCreate() { tasks = WidgetData.tasks(context) }
    override fun onDataSetChanged() { tasks = WidgetData.tasks(context) }
    override fun onDestroy() { tasks = emptyList() }
    override fun getCount(): Int = tasks.size

    override fun getViewAt(position: Int): RemoteViews? {
        val item = tasks.getOrNull(position) ?: return null
        return try {
            val views = RemoteViews(context.packageName, R.layout.widget_task_item)
            views.setTextViewText(R.id.task_item_title, item.title)
            if (item.goal.isNotEmpty()) {
                views.setTextViewText(R.id.task_item_goal, item.goal)
                views.setViewVisibility(R.id.task_item_goal, View.VISIBLE)
            } else {
                views.setViewVisibility(R.id.task_item_goal, View.GONE)
            }
            if (item.badge.isEmpty()) {
                views.setViewVisibility(R.id.task_item_badge, View.GONE)
            } else {
                val (bg, fg) = when {
                    item.overdue -> R.drawable.widget_badge_overdue to "#FCA5A5"
                    item.dueToday -> R.drawable.widget_badge_today to "#93C5FD"
                    else -> R.drawable.widget_badge_glass to "#C9CFDA"
                }
                views.setTextViewText(R.id.task_item_badge, item.badge)
                views.setInt(R.id.task_item_badge, "setBackgroundResource", bg)
                views.setTextColor(R.id.task_item_badge, Color.parseColor(fg))
                views.setViewVisibility(R.id.task_item_badge, View.VISIBLE)
            }
            views.setOnClickFillInIntent(R.id.task_item_check_btn, Intent().apply {
                action = TodayTasksWidgetProvider.ACTION_COMPLETE_TASK
                putExtra(TodayTasksWidgetProvider.EXTRA_TASK_ID, item.id)
            })
            views.setOnClickFillInIntent(R.id.task_item_content, Intent().apply {
                action = TodayTasksWidgetProvider.ACTION_OPEN_TASK
                putExtra(TodayTasksWidgetProvider.EXTRA_TASK_ID, item.id)
            })
            views
        } catch (e: Exception) {
            android.util.Log.e("TodayTasksWidget", "Error in getViewAt($position)", e)
            null
        }
    }

    override fun getLoadingView(): RemoteViews? = null
    override fun getViewTypeCount(): Int = 1
    override fun getItemId(position: Int): Long = tasks.getOrNull(position)?.id ?: position.toLong()
    override fun hasStableIds(): Boolean = true
}
