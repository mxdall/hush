package com.mxdall.hush.core

import android.text.format.DateFormat
import android.text.format.DateUtils
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.OffsetDateTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

/** Timestamp handling for the ISO strings Postgres sends. */
object HushDate {

    fun parse(raw: String?): Instant? {
        if (raw.isNullOrBlank()) return null
        runCatching { return OffsetDateTime.parse(raw).toInstant() }
        runCatching { return Instant.parse(raw) }
        runCatching { return LocalDateTime.parse(raw).atZone(ZoneId.systemDefault()).toInstant() }
        // 2026-12-15 10:43:00+00
        runCatching {
            val fixed = raw.replace(" ", "T")
            return OffsetDateTime.parse(fixed).toInstant()
        }
        return null
    }

    fun clock(raw: String?, twelveHour: Boolean = false): String {
        val instant = parse(raw) ?: return ""
        val local = instant.atZone(ZoneId.systemDefault())
        val pattern = if (twelveHour) "h:mm a" else "HH:mm"
        return local.format(DateTimeFormatter.ofPattern(pattern, Locale.getDefault()))
    }

    fun short(raw: String?, twelveHour: Boolean = false): String {
        val instant = parse(raw) ?: return ""
        val local = instant.atZone(ZoneId.systemDefault()).toLocalDate()
        val today = LocalDate.now()
        return when {
            local == today -> clock(raw, twelveHour)
            local == today.minusDays(1) -> "Yesterday"
            else -> instant.atZone(ZoneId.systemDefault())
                .format(DateTimeFormatter.ofPattern("d MMM", Locale.getDefault()))
        }
    }

    fun dayLabel(raw: String?): String {
        val instant = parse(raw) ?: return ""
        val local = instant.atZone(ZoneId.systemDefault()).toLocalDate()
        val today = LocalDate.now()
        return when {
            local == today -> "TODAY"
            local == today.minusDays(1) -> "YESTERDAY"
            else -> instant.atZone(ZoneId.systemDefault())
                .format(DateTimeFormatter.ofPattern("d MMMM", Locale.getDefault()))
                .uppercase(Locale.getDefault())
        }
    }

    fun dayKey(raw: String?): String {
        val instant = parse(raw) ?: return ""
        return instant.atZone(ZoneId.systemDefault()).toLocalDate().toString()
    }

    fun sameDay(a: String?, b: String?): Boolean =
        a != null && b != null && dayKey(a) == dayKey(b)

    fun minutesAgo(raw: String?): Long? {
        val instant = parse(raw) ?: return null
        return (System.currentTimeMillis() - instant.toEpochMilli()) / 60_000
    }

    fun lastSeenLine(raw: String?, visible: Boolean): String {
        if (!visible) return ""
        val minutes = minutesAgo(raw) ?: return ""
        if (minutes < 1) return "Last seen just now"
        if (minutes < 60) return "Last seen ${minutes}m ago"
        val hours = minutes / 60
        if (hours < 24) return "Last seen ${hours}h ago"
        val days = hours / 24
        return if (days == 1L) "Last seen yesterday" else "Last seen ${days}d ago"
    }

    /** Set once from the app's Context: follows the system 12/24 hour setting. */
    var twelveHour: Boolean = false
}
