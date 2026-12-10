package com.towercollect.remote

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** What the widgets and the run's notification go by, where no phone is needed to tell. */
class WidgetsTest {
    private val now = 1_800_000_000_000L
    private val minute = 60_000L

    private fun summary(at: Long = now, run: String? = """{"state":"capturing","tier":7,"wave":2331,"battle":1}""") =
        JSONObject("""{"at":$at${if (run == null) "" else ""","run":$run"""}}""")

    @Test fun `a push that comes late does not take the place of a newer one`() {
        val kept = summary(now)
        assertTrue(WidgetStore.isNewer(kept, summary(now + minute)))
        assertTrue(WidgetStore.isNewer(kept, summary(now)))
        assertFalse(WidgetStore.isNewer(kept, summary(now - minute)))
        // Anything is newer than nothing, and signing out empties what there is.
        assertTrue(WidgetStore.isNewer(null, summary(now - minute)))
        assertTrue(WidgetStore.isNewer(JSONObject(), summary(now - minute)))
        assertTrue(WidgetStore.isNewer(kept, JSONObject()))
    }

    @Test fun `figures are old after a quarter of an hour`() {
        assertFalse(WidgetStore.isOld(summary(now - 15 * minute), now))
        assertTrue(WidgetStore.isOld(summary(now - 15 * minute - 1), now))
        assertTrue(WidgetStore.isOld(null, now))
        assertTrue(WidgetStore.isOld(JSONObject(), now))
    }

    @Test fun `a run stands as the app says it does`() {
        fun standing(run: String?, at: Long = now) = Standing.of(summary(at, run), now)
        assertEquals(Standing.LIVE, standing("""{"state":"capturing"}"""))
        assertEquals(Standing.PAUSED, standing("""{"state":"paused"}"""))
        assertEquals(Standing.TROUBLE, standing("""{"state":"capturing","trouble":"stalled"}"""))
        assertEquals(Standing.TROUBLE, standing("""{"state":"paused","trouble":"reader"}"""))
        // A word from a newer agent that this app does not know is no trouble.
        assertEquals(Standing.LIVE, standing("""{"state":"capturing","trouble":"something new"}"""))
        assertEquals(Standing.IDLE, standing("""{"state":"starting"}"""))
        // Whatever it said last, a Mac not heard of says nothing of now.
        assertEquals(Standing.IDLE, standing("""{"state":"capturing","trouble":"stalled"}""", now - 20 * minute))
        assertEquals(Standing.IDLE, standing(null))
        assertEquals(Standing.IDLE, Standing.of(null, now))
    }

    @Test fun `the gauge fills toward the best wave, and no further`() {
        assertEquals(0.5f, Standing.gauge(1800.0, 3600.0)!!, 0.001f)
        assertEquals(1f, Standing.gauge(3600.0, 3600.0)!!, 0f)
        assertEquals(1f, Standing.gauge(4000.0, 3600.0)!!, 0f)
        assertNull(Standing.gauge(1800.0, null))
        assertNull(Standing.gauge(null, 3600.0))
        assertNull(Standing.gauge(5.0, 0.0))
    }

    @Test fun `a notification swiped away comes back for the next battle and not before`() {
        val first = JSONObject("""{"wave":20,"battle":1,"key":"2026-12-10#1"}""")
        val next = JSONObject("""{"wave":1,"battle":2,"key":"2026-12-10#2"}""")
        assertTrue(RunNotification.isWanted(first, null))
        assertFalse(RunNotification.isWanted(first, RunNotification.battle(first)))
        assertTrue(RunNotification.isWanted(next, RunNotification.battle(first)))
        // The first battle of another run is another battle, though its number is the same.
        assertTrue(RunNotification.isWanted(JSONObject("""{"wave":3,"battle":1,"key":"2026-12-11#1"}"""), RunNotification.battle(first)))
        // An older agent says only the number.
        val old = JSONObject("""{"wave":20,"battle":3}""")
        assertFalse(RunNotification.isWanted(old, RunNotification.battle(old)))
        // No battle yet, and no run.
        assertFalse(RunNotification.isWanted(JSONObject("""{"wave":null,"battle":1}"""), null))
        assertFalse(RunNotification.isWanted(null, null))
    }

    @Test fun `an amount is said in three figures where there is no room for more`() {
        assertEquals("545M", WidgetStore.brief("544.82M"))
        assertEquals("10.8B", WidgetStore.brief("10.75B"))
        assertEquals("5.53B", WidgetStore.brief("5.53B"))
        assertEquals("313", WidgetStore.brief("313"))
        assertEquals("12,483", WidgetStore.brief("12,483"))
        assertEquals("999.99K", WidgetStore.brief("999.99K"))
    }

    @Test fun `a day is named while it is near, and dated after`() {
        val noon = java.util.Calendar.getInstance().apply { timeInMillis = now; set(java.util.Calendar.HOUR_OF_DAY, 12); set(java.util.Calendar.MINUTE, 0) }.timeInMillis
        val hour = 60 * minute
        java.util.Locale.setDefault(java.util.Locale.US)
        assertEquals("09:00", WidgetStore.moment(noon - 3 * hour, noon))
        assertTrue(Regex("[A-Z][a-z]{2} 20:00").matches(WidgetStore.moment(noon - 16 * hour, noon)))
        assertTrue(Regex("[A-Z][a-z]{2}").matches(WidgetStore.moment(noon - 16 * hour, noon, brief = true)))
        assertTrue(Regex("[A-Z][a-z]{2} \\d{1,2}").matches(WidgetStore.moment(noon - 8 * 24 * hour, noon)))
    }
}
