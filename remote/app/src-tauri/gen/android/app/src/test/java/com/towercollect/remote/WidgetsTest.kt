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

    @Test fun `a push is taken only while somebody is signed in`() {
        val push = mapOf("widget" to summary().toString(), "title" to "Battle ended", "body" to "Wave 2,331")
        fun heard(account: String?): List<String> = mutableListOf<String>().also { heard ->
            RemoteMessagingService.receive(push, account, save = { heard += "save" }, alert = { title, _ -> heard += title })
        }
        assertEquals(listOf("save", "Battle ended"), heard("uid1"))
        // Signed out: a push still on its way, or a Mac nobody told, fills nothing and says nothing.
        assertEquals(emptyList<String>(), heard(null))
        assertEquals(emptyList<String>(), heard(""))
    }

    @Test fun `the same summary again is not drawn again`() {
        assertTrue(WidgetStore.isSame(summary(now), summary(now)))
        assertFalse(WidgetStore.isSame(summary(now), summary(now + minute)))
        assertFalse(WidgetStore.isSame(null, summary(now)))
        // Signing out is always told.
        assertFalse(WidgetStore.isSame(JSONObject(), JSONObject()))
        assertFalse(WidgetStore.isSame(summary(now), JSONObject()))
    }

    @Test fun `figures are old after a quarter of an hour`() {
        assertFalse(WidgetStore.isOld(summary(now - 15 * minute), now))
        assertTrue(WidgetStore.isOld(summary(now - 15 * minute - 1), now))
        assertTrue(WidgetStore.isOld(null, now))
        assertTrue(WidgetStore.isOld(JSONObject(), now))
    }

    @Test fun `the run's notification can be swiped away once its figures are old`() {
        assertTrue(RunNotification.isOngoing(summary(now - 15 * minute), now))
        // A Mac that died mid-run sends nothing more: the notification is not to stay for ever.
        assertFalse(RunNotification.isOngoing(summary(now - 15 * minute - 1), now))
        assertFalse(RunNotification.isOngoing(null, now))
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

    @Test fun `an amount carries to the next letter where it would be written as a thousand`() {
        assertEquals("999", WidgetStore.amount(999.0))
        assertEquals("1.00K", WidgetStore.amount(1000.0))
        assertEquals("999.99K", WidgetStore.amount(999_990.0))
        assertEquals("1.00M", WidgetStore.amount(999_999.0))
        assertEquals("-1.00M", WidgetStore.amount(-999_999.0))
        // Brief, it is a whole number past a hundred: 999.5K is no "1000K".
        assertEquals("999K", WidgetStore.amount(999_400.0, brief = true))
        assertEquals("1.00M", WidgetStore.amount(999_500.0, brief = true))
        assertEquals("1.00M", WidgetStore.amount(999_990.0, brief = true))
        assertEquals("99.9K", WidgetStore.amount(99_940.0, brief = true))
        assertEquals("100K", WidgetStore.amount(99_950.0, brief = true))
        assertEquals("+1.00B", WidgetStore.gained(999_700_000.0, brief = true))
    }

    @Test fun `a day is named while it is near, and dated after`() {
        val noon = java.util.Calendar.getInstance().apply { timeInMillis = now; set(java.util.Calendar.HOUR_OF_DAY, 12); set(java.util.Calendar.MINUTE, 0) }.timeInMillis
        val hour = 60 * minute
        java.util.Locale.setDefault(java.util.Locale.US)
        assertEquals("09:00", WidgetStore.moment(noon - 3 * hour, noon))
        assertTrue(Regex("[A-Z][a-z]{2} 20:00").matches(WidgetStore.moment(noon - 16 * hour, noon)))
        assertTrue(Regex("[A-Z][a-z]{2}").matches(WidgetStore.moment(noon - 16 * hour, noon, brief = true)))
        assertTrue(Regex("[A-Z][a-z]{2} \\d{1,2}").matches(WidgetStore.moment(noon - 8 * 24 * hour, noon)))
        // On a phone that tells the time on twelve hours, so do the widgets.
        WidgetStore.twelveHour = true
        try {
            assertTrue(Regex("9:00.AM").matches(WidgetStore.moment(noon - 3 * hour, noon)))
            assertTrue(Regex("[A-Z][a-z]{2} 8:00.PM").matches(WidgetStore.moment(noon - 16 * hour, noon)))
        } finally {
            WidgetStore.twelveHour = false
        }
    }

    // The game speed, from the widget.

    private fun at(speed: Double, asked: String? = null, at: Long = now, run: String = "x#1", more: String = "\"state\":\"capturing\",\"driving\":true") =
        JSONObject("""{"at":$at,"run":{$more,"key":"$run","speed":$speed}${asked?.let { ",\"asked\":$it" } ?: ""}}""")

    private fun picked(speed: Double) = SpeedAsk(speed, SpeedAsk.Step.PICKED, now, "x#1")

    @Test fun `only a run that takes a speed has one to change`() {
        assertEquals(5.0, SpeedAsk.changeable(at(5.0), now)!!, 0.0)
        assertEquals(5.0, SpeedAsk.changeable(at(5.0, more = """"state":"paused","driving":true"""), now)!!, 0.0)
        assertNull(SpeedAsk.changeable(at(5.0, more = """"state":"capturing""""), now))
        assertNull(SpeedAsk.changeable(at(5.0, more = """"state":"stopping","driving":true"""), now))
        assertNull(SpeedAsk.changeable(at(5.0, at = now - 16 * minute), now))
        assertNull(SpeedAsk.changeable(summary(run = null), now))
        assertNull(SpeedAsk.changeable(null, now))
    }

    @Test fun `less and more step by halves and come back to nothing asked`() {
        val up = SpeedAsk.pressed(null, up = true, at(5.0), now)!!
        assertEquals(picked(5.5), up)
        assertEquals(6.0, SpeedAsk.pressed(up, up = true, at(5.0), now + 1000)!!.speed, 0.0)
        assertNull(SpeedAsk.pressed(up, up = false, at(5.0), now + 1000))
        // Past the last there is, nothing; and one that is being sent is left to be sent.
        assertNull(SpeedAsk.pressed(null, up = false, at(0.5), now))
        assertEquals(picked(6.5), SpeedAsk.pressed(picked(6.5), up = true, at(5.0), now))
        // The top with the speed perk is no half: the half under it is next down, and nothing is over it.
        assertEquals(6.0, SpeedAsk.next(6.1, up = false)!!, 0.0)
        assertNull(SpeedAsk.next(6.1, up = true))
        assertNull(SpeedAsk.pressed(null, up = true, at(6.1), now))
        // From x6.0 the next up asks for the top, and is said as that.
        assertEquals(6.5, SpeedAsk.next(6.0, up = true)!!, 0.0)
        assert(SpeedAsk.isTop(6.5) && !SpeedAsk.isTop(6.1) && !SpeedAsk.isTop(6.0))
        assertEquals(5.5, SpeedAsk.next(6.0, up = false)!!, 0.0)
        assertEquals(picked(6.0), SpeedAsk.pressed(null, up = false, at(6.1), now))
        val sending = picked(6.0).copy(step = SpeedAsk.Step.SENDING)
        assertEquals(sending, SpeedAsk.pressed(sending, up = true, at(5.0), now))
        assertNull(SpeedAsk.pressed(null, up = true, null, now))
    }

    @Test fun `set sends what was picked within the minute, on the run it was picked for`() {
        assertTrue(SpeedAsk.maySend(picked(6.0), at(5.0), now + 60_000))
        assertFalse(SpeedAsk.maySend(picked(6.0), at(5.0), now + 60_001))
        assertFalse(SpeedAsk.maySend(picked(6.0), at(6.0), now))
        assertFalse(SpeedAsk.maySend(picked(6.0), at(5.0, run = "x#2"), now))
        assertFalse(SpeedAsk.maySend(picked(6.0), at(5.0, at = now - 16 * minute), now))
        assertFalse(SpeedAsk.maySend(picked(6.0), summary(run = null), now))
        assertFalse(SpeedAsk.maySend(null, at(5.0), now))
        // A clock put back does not make an old one new.
        assertFalse(SpeedAsk.maySend(picked(6.0), at(5.0), now - 1))
        // Tapped twice, it is sent once.
        for (step in SpeedAsk.Step.entries) assertEquals(step == SpeedAsk.Step.PICKED, SpeedAsk.maySend(picked(6.0).copy(step = step), at(5.0), now))
    }

    @Test fun `a speed sent is asked for until the Mac says what became of it`() {
        val sent = picked(6.0).copy(step = SpeedAsk.Step.SENT, id = "c2")
        assertEquals(sent, SpeedAsk.settled(sent, at(5.0), now + minute))
        assertEquals(sent, SpeedAsk.settled(sent, at(5.0, asked = """{"id":"c1","done":true}"""), now))
        assertNull(SpeedAsk.settled(sent, at(6.0), now))
        assertNull(SpeedAsk.settled(sent, at(5.5, asked = """{"id":"c2","done":true}"""), now))
        assertEquals(SpeedAsk.Step.REFUSED, SpeedAsk.settled(sent, at(5.0, asked = """{"id":"c2","done":false}"""), now)!!.step)
        // One the database never answered for is not taken for another's.
        val unanswered = sent.copy(id = null)
        assertEquals(unanswered, SpeedAsk.settled(unanswered, at(5.0, asked = """{"done":false}"""), now))
        assertNull(SpeedAsk.settled(unanswered, at(6.0), now))
        // Nothing said for a minute and a half is no; and that is said for a minute.
        val late = now + 90_001
        val refused = SpeedAsk.settled(sent, at(5.0), late)!!
        assertEquals(SpeedAsk.Step.REFUSED, refused.step)
        assertEquals(refused, SpeedAsk.settled(refused, at(5.0), late + minute))
        assertNull(SpeedAsk.settled(refused, at(5.0), late + minute + 1))
        // One whose sending was cut short was not sent.
        assertEquals(SpeedAsk.Step.UNSENT, SpeedAsk.settled(picked(6.0).copy(step = SpeedAsk.Step.SENDING), at(5.0), now + 20_001)!!.step)
    }

    @Test fun `a command is as the database takes one`() {
        val said = JSONObject(SpeedLink.command(5.5, "d1", now).toString())
        assertEquals("setSpeed", said.getString("type"))
        assertEquals("pending", said.getString("state"))
        assertEquals("d1", said.getString("device"))
        assertEquals(5.5, said.getJSONObject("args").getDouble("speed"), 0.0)
        // (The server's own time: the rules take no other.)
        assertEquals("timestamp", said.getJSONObject("createdAt").getString(".sv"))
        assertEquals(now, said.getLong("askedAt"))
        assertEquals(6, said.length())
    }
}
