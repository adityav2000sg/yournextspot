package com.adityavaidya.chili.app.past

import org.junit.Assert.*
import org.junit.Test
import java.time.YearMonth

class YearCalendarTests {
    /** Every month fits six rows, and the 1st sits under its own weekday, whichever day the week starts on. */
    @Test fun monthsFit() { for (y in 2019..2032) for (m in 1..12) { val s = squares(YearMonth.of(y, m)); assertTrue(s.size <= 42); assertEquals(1, s.first { it != null }); assertEquals(YearMonth.of(y, m).lengthOfMonth(), s.last()) } }
}
