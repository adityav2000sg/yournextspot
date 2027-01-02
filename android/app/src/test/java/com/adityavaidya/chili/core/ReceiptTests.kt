package com.adityavaidya.chili.core

import org.junit.Assert.*
import org.junit.Test

/** The receipt rules, on bills as they're printed. */
class ReceiptTests {
    private fun read(vararg l: String) = ReceiptReader.parse(l.map { ReceiptLine(it) })
    private fun names(r: ReceiptRead) = r.items.map { "${it.qty} ${it.name} ${ReceiptReader.plain(it.price)}" }

    @Test fun chargesOnTop() {
        val r = read("Crab spaghettini  38.00", "Burrata  26.00", "Service charge 10%  6.40", "GST 9%  6.34", "TOTAL  S$76.74")
        assertEquals(listOf("1 Crab spaghettini 38.00", "1 Burrata 26.00"), names(r)); assertEquals(2, r.charges.size); assertEquals(76.74, r.total!!, 0.001); assertEquals("S$", r.currency)
    }
    @Test fun dubaiTaxIsInside() {
        val r = read("2 Flat iron steak  215.00  430.00", "Water  67.82", "Total excl. VAT  474.11", "VAT on 474.11: AED 23.71 = 497.82", "Total  AED 497.82")
        assertEquals(listOf("2 Flat iron steak 430.00", "1 Water 67.82"), names(r)); assertTrue(r.charges.isEmpty()); assertNull(r.subtotal); assertEquals(497.82, r.total!!, 0.001)
    }
    @Test fun howMany() {
        assertEquals(listOf("2 Flat iron steak 430.00"), names(read("Flat iron steak", "2 x 215.00  430.00", "Total 430.00")))
        assertEquals(listOf("2 Flat iron steak 430.00"), names(read("2 x 215.00 Flat iron steak  430.00", "Total 430.00")))
        assertEquals(listOf("1 7 Up 5.00", "1 3 Cheese Pizza 20.00"), names(read("7 Up  5.00", "3 Cheese Pizza  20.00", "Total 25.00")))
        assertEquals(listOf("3 Garlic Naan 270.00", "1 Dal 200.00"), names(read("Garlic Naan  3  270.00", "Dal  1  200.00", "Total 470.00")))
        assertEquals(listOf("1 Cuvée  12 40.00", "1 Bread 5.00", "1 Olives 6.00"), names(read("Cuvée  12  40.00", "Bread 5.00", "Olives 6.00", "Total 51.00")))
    }
    @Test fun americanDollars() { assertEquals("USD", read("Burger  20.00", "Total US$20.00").currency) }
    @Test fun sameTaxTwice() {
        val r = read("Ramen  20.00", "Tax  2.00", "Total  22.00", "VAT  2.00")
        assertEquals(1, r.charges.size); assertEquals(22.0, r.total!!, 0.001)
    }
    @Test fun heldCrooked() {
        // Climbing to the right by more than half a line: level, each price belongs to the dish above.
        fun p(x: Double, y: Double, t: String) = ReceiptReader.Piece(x, y + 0.05 * (x - 0.5), 0.02, 0.1, 0.0, t, 1f)
        val page = listOf(p(0.1, 0.80, "Burrata"), p(0.9, 0.80, "26.00"), p(0.1, 0.77, "Negroni"), p(0.9, 0.77, "24.00"), p(0.1, 0.70, "Total"), p(0.9, 0.70, "50.00"))
        assertEquals(listOf("1 Burrata 26.00", "1 Negroni 24.00"), names(ReceiptReader.parse(ReceiptReader.lined(listOf(page)))))
    }
    @Test fun aSecondPhoto() {
        val a = OrderItem("Burrata"); val b = OrderItem("Negroni"); val (all, new) = listOf(a, b).adding(listOf(OrderItem("burrata "), OrderItem("Dal")), listOf(b))
        assertEquals(listOf("Burrata", "Dal"), all.map { it.name }); assertEquals(1, new.size)
    }
}
