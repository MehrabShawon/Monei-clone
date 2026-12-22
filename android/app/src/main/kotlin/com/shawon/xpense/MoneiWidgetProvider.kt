package com.shawon.xpense

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews

class MoneiWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, mgr: AppWidgetManager, ids: IntArray) {
        updateAll(context, mgr, ids)
    }
    companion object {
        fun updateAll(context: Context, mgr: AppWidgetManager, ids: IntArray) {
            // No balance on the widget (v1.0.18): functional buttons only.
            val buttons = listOf(
                R.id.widget_mic to "voice",
                R.id.widget_add_expense to "expense",
                R.id.widget_add_income to "income",
                R.id.widget_food to "food",
                R.id.widget_rickshaw to "rickshaw",
            )
            for (id in ids) {
                val views = RemoteViews(context.packageName, R.layout.widget_monei)
                for ((index, pair) in buttons.withIndex()) {
                    val intent = Intent(context, MainActivity::class.java).apply {
                        putExtra("widget_action", pair.second)
                        flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                            Intent.FLAG_ACTIVITY_CLEAR_TOP or
                            Intent.FLAG_ACTIVITY_SINGLE_TOP
                    }
                    val pi = PendingIntent.getActivity(
                        context, id * 10 + index, intent,
                        PendingIntent.FLAG_UPDATE_CURRENT or
                            PendingIntent.FLAG_IMMUTABLE)
                    views.setOnClickPendingIntent(pair.first, pi)
                }
                mgr.updateAppWidget(id, views)
            }
        }
    }
}
