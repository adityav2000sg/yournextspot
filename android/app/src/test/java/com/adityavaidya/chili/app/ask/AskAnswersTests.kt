package com.adityavaidya.chili.app.ask

import com.adityavaidya.chili.app.ask.AskFilters.Intent
import com.adityavaidya.chili.app.ask.AskFilters.Measure
import kotlin.test.*

/** Ask's answers from your own visits, and questions read without Claude: the iPhone's cases (ask-answers-test.swift, AskGuessTests.swift). */
class AskAnswersTests {
    private var n = 0
    private fun v(name: String, kind: String, day: String, rating: Int, dishes: List<AskVisit.Dish> = emptyList(), cuisine: String = "", city: String = "Singapore", country: String = "SG", area: String = "", note: String = "", with: List<String> = emptyList(), vibes: List<String> = emptyList(), photo: Boolean = true, paid: AskVisit.Paid? = null) =
        AskVisit("v${++n}", AskDiary.fold(name + city), name, kind, cuisine, area, city, country, day, rating, dishes, emptySet(), note, with, vibes, "", photo, paid)
    private fun d(s: String, c: Int = 1, star: Boolean = false) = AskVisit.Dish(s, c, star)
    private fun l(vararg s: String) = s.toList()
    private val diary = AskDiary(listOf(
        v("Bait Maryam", "restaurant", "2025-03-14", 5, cuisine = "Lebanese", city = "Dubai", country = "AE", note = "Hummus with the lamb. Get extra bread.", with = l("Sam")),
        v("Al Safadi", "restaurant", "2025-07-02", 4, listOf(d("Mixed shawarma plate")), "Lebanese", "Dubai", "AE"),
        v("Cicheti", "restaurant", "2026-05-03", 5, listOf(d("Tiramisù", 1, true), d("Margherita")), "Italian", with = l("Priya Nair")),
        v("Cicheti", "restaurant", "2026-08-09", 4, listOf(d("Tiramisu"), d("Crab linguine", 1, true)), "Italian", paid = AskVisit.Paid("S$", 120.0)),
        v("Amò", "restaurant", "2026-02-01", 4, listOf(d("Tiramisu")), "Italian", paid = AskVisit.Paid("S$", 80.0)),
        v("Nylon Coffee", "cafe", "2026-05-05", 5, listOf(d("Flat white", 2)), area = "Everton Park"), v("Nylon Coffee", "cafe", "2026-06-05", 5, listOf(d("Flat white")), area = "Everton Park"),
        v("Apartment", "cafe", "2026-06-07", 3, listOf(d("Matcha latte"), d("Croissant"))), v("Tanamera", "cafe", "2026-06-09", 3, photo = false),
        v("Native", "bar", "2026-06-12", 4, listOf(d("Negroni", 2)), with = l("Sam"), paid = AskVisit.Paid("S$", 60.0)), v("Atlas", "bar", "2026-10-03", 5, listOf(d("Dry martini")), with = l("sam lee"), vibes = l("Date night")),
        v("Café Zoë", "cafe", "2024-06-01", 2, listOf(d("Espresso")), city = "Lisboa", country = "PT"), v("Nakiryu", "restaurant", "2024-11-02", 1, listOf(d("Tantanmen")), "Japanese", "東京都", "JP", paid = AskVisit.Paid("¥", 1400.0)),
    ))
    private fun ask(f: AskFilters) = diary.answer(f)
    private fun names(f: AskFound) = when (f) { is AskFound.One -> l(f.visit.name); is AskFound.Several -> f.visits.map { it.name }; is AskFound.Likely -> f.visits.map { it.name }; else -> emptyList() }

    @Test fun remembering() {
        var r = ask(AskFilters(dishes = l("hummus"), from = "2025-01-01", to = "2025-12-31")); assertEquals(l("Bait Maryam"), names(r)); assertTrue((r as AskFound.One).photoMayDiffer)
        r = ask(AskFilters(dishes = l("shawarma"))); assertEquals("Al Safadi", (r as AskFound.One).visit.name); assertFalse(r.photoMayDiffer)
        r = ask(AskFilters(dishes = l("falafel"))); assertIs<AskFound.Likely>(r); assertEquals(l("Al Safadi", "Bait Maryam"), names(r))
        r = ask(AskFilters(dishes = l("tiramisu"))); assertEquals(l("Cicheti", "Amò"), names(r)); assertEquals(2, (r as AskFound.Several).total)
        assertEquals(5, (ask(AskFilters(dishes = l("tiramisu"), verdict = "loved")) as AskFound.Several).visits[0].rating)
        assertEquals(l("Atlas", "Native"), names(ask(AskFilters(kind = "bar", people = l("Sam"))))); assertEquals(AskFound.Missing, ask(AskFilters(people = l("Leo"))))
        assertEquals(l("Café Zoë"), names(ask(AskFilters(where = "Lisbon")))); assertEquals(l("Café Zoë"), names(ask(AskFilters(where = "Portugal")))); assertEquals(l("Nakiryu"), names(ask(AskFilters(where = "Tokyo")))); assertEquals(l("Nylon Coffee"), names(ask(AskFilters(where = "Everton Park"))))
        assertEquals(l("Native"), names(ask(AskFilters(month = 6, kind = "bar")))); assertEquals(l("Nakiryu", "Café Zoë"), names(ask(AskFilters(verdict = "disliked"))))
        assertEquals(l("Nakiryu"), names(assertIs<AskFound.Likely>(ask(AskFilters(dishes = l("sushi")))))); assertEquals(AskFound.Missing, ask(AskFilters(dishes = l("goulash")))); assertEquals(3, assertIs<AskFound.Likely>(ask(AskFilters(dishes = l("goulash"), people = l("Sam")))).visits.size)
        assertEquals(l("Nylon Coffee"), names(ask(AskFilters(dishes = l("coffee"), from = "2026-05-01", to = "2026-05-31")))); assertEquals(AskFound.Missing, ask(AskFilters(vibes = l("birthday")))); assertEquals(l("Atlas"), names(ask(AskFilters(vibes = l("date")))))
        assertEquals(AskFound.NothingLogged, AskDiary(emptyList()).answer(AskFilters())); val all = ask(AskFilters(where = "Singapore")) as AskFound.Several; assertEquals(7, all.total); assertEquals(7, all.visits.size)
    }
    @Test fun counting() {
        fun count(f: AskFilters) = (ask(f.copy(intent = Intent.count)) as AskFound.Count).count
        var c = count(AskFilters(dishes = l("coffee"), measure = Measure.visits, from = "2026-01-01", to = "2026-12-29"))
        assertEquals(4, c.number); assertEquals(1, c.unsaid); assertEquals(l("Nylon Coffee", "Apartment"), c.list.map { it.visit.name }); assertEquals(listOf(3, 1), c.list.map { it.count }); assertEquals(2, c.places); assertEquals("Nylon Coffee" to 3, c.top to c.topCount)
        c = count(AskFilters(dishes = l("cocktail"), measure = Measure.visits)); assertEquals(3 to 0, c.number to c.unsaid)
        c = count(AskFilters(measure = Measure.cities)); assertEquals(4, c.number); assertEquals(4, c.list.size); assertEquals(9, c.list[0].count)
        assertEquals(4, count(AskFilters(measure = Measure.countries)).number); assertEquals(7, count(AskFilters(measure = Measure.places, where = "Singapore")).number)
        c = count(AskFilters(measure = Measure.money)); assertEquals(listOf(AskVisit.Paid("S$", 260.0), AskVisit.Paid("¥", 1400.0)), c.money); assertEquals(4 to 13, c.priced to c.visits); assertEquals(listOf(120.0, 80.0, 60.0), c.list.map { it.paid?.amount })
        c = count(AskFilters(dishes = l("goulash"), measure = Measure.visits)); assertEquals(0, c.number); assertNull(c.top)
    }
    @Test fun ordering() {
        val o = ask(AskFilters(intent = Intent.order, place = "cicheti")) as AskFound.Order; assertEquals(setOf("tiramisu", "crab linguine"), o.best.map(AskDiary::fold).toSet()); assertTrue(o.skip.isEmpty()); assertEquals("2026-08-09", o.visit.day)
        assertEquals(AskFound.NeverBeen, ask(AskFilters(intent = Intent.order, place = "Odette")))
    }
    @Test fun words() {
        assertFalse(AskDiary.has("Rhubarb tart", "bar")); assertFalse(AskDiary.has("Barcelona", "bar")); assertFalse(AskDiary.has("Lost my phone", "pho")); assertTrue(AskDiary.has("Taco al pastor", "tacos")); assertTrue(AskDiary.has("Tomato salad", "tomatoes"))
        assertTrue(AskDiary.sameName("Odette Restaurant", "odette")); assertFalse(AskDiary.sameName("Ramen Nagi", "ramen")); assertTrue(AskDiary.sameName("The Naked Finn", "Naked Finn")); assertEquals("lodz", AskDiary.fold("Łódź"))
    }
    @Test fun `what an outing suits`() {
        fun outing(o: String, kind: String = "any", dishes: List<String> = emptyList()) = l("restaurant", "coffee", "bar").filter(AskFilters(occasion = o, kind = kind, dishes = dishes)::suits)
        assertEquals(l("restaurant"), outing("New Year's Eve dinner")); assertEquals(l("restaurant"), outing("birthday")); assertEquals(l("restaurant"), outing("", "restaurant")); assertEquals(l("restaurant", "coffee"), outing("coffee with a client")); assertEquals(l("restaurant", "bar"), outing("birthday drinks")); assertEquals(3, outing("birthday", "any", l("cake")).size); assertEquals(3, outing("").size)
    }
    @Test fun `read without Claude`() {
        val want = mapOf("Hi" to Intent.chat, "Thanks!" to Intent.chat, "hi where should I eat" to Intent.places, "I need a place to go for New Years dinner" to Intent.places, "I want sushi" to Intent.places, "Necesito un sitio para cenar en Nochevieja" to Intent.places, "Preciso de um lugar para o ano novo" to Intent.places, "Szukam miejsca na sylwestra" to Intent.places,
            "Is there anything safe for a nut allergy here?" to Intent.safety, "how many coffees this year" to Intent.count, "that hummus I had last year" to Intent.memory, "best ramen near me" to Intent.places, "who knows ramen in Tokyo" to Intent.friends, "¿dónde como hoy?" to Intent.places, "ile kaw w tym roku" to Intent.count, "Cicheti" to Intent.memory, "where did we go in Rome" to Intent.memory, "the dinner I had last week" to Intent.memory, "Somewhere good on my own tonight" to Intent.places)
        for ((q, i) in want) assertEquals(i, AskGuess.intent(q), q)
        val eve = AskGuess.places("I need a place to go for New Years dinner with my wife"); assertEquals("New Year's Eve dinner", eve.occasion); assertEquals(2, eve.party); assertFalse(eve.suits("coffee")); assertTrue(eve.suits("restaurant"))
        assertTrue(AskGuess.isOuting("dinner with Priya")); assertFalse(AskGuess.isOuting("that dinner with Priya")); assertFalse(AskGuess.isOuting("Odette")); assertTrue(AskGuess.isCompany("with my wife")); assertFalse(AskGuess.isCompany("where did I go with Sam"))
    }
    @Test fun `the city they named`() {
        for ((q, c) in mapOf("Where should I eat in Rome" to "Rome", "where should i eat in rome tonight" to "Rome", "Where to eat in Nice" to "Nice", "Where can I eat in Hallstatt" to "Hallstatt", "Where should I eat in Italy" to "Italy", "Where should we eat on Friday in Singapore" to "Singapore", "¿Dónde como en Roma?" to "Rome", "Onde comer em Lisboa" to "Lisbon", "Gdzie zjeść w Rzymie" to "Rome")) assertEquals(c, AskGuess.places(q).where, q)
        for (q in l("Where should I eat now?", "Somewhere nice for dinner", "Best coffee near me", "Best Hong Kong milk tea near me", "Where should I eat in May", "Best turkey sandwich", "Best place in town")) assertEquals("", AskGuess.places(q).where, q)
        assertEquals(l("ramen"), AskGuess.places("Best ramen in Tokyo").dishes); assertEquals("bar", AskGuess.places("Best bar in New York").kind); assertEquals("cafe", AskGuess.places("Best coffee near me").kind)
    }
    @Test fun `on their own`() {
        for (q in l("Somewhere good on my own tonight", "dinner alone in Dubai", "a table for one", "solo dinner", "cenar solo", "cenar solo en Madrid", "Solo lunch near me", "quiero comer sola esta noche", "un sitio para ir por mi cuenta", "jantar sozinha hoje", "mesa para um", "zjeść sam", "kolacja w pojedynkę", "Where should I eat solo?")) assertTrue(AskSolo.asks(q), q)
        for (q in l("solo quiero tacos", "Solo cafés cerca", "Solo restaurantes italianos", "a solomillo place", "dinner with Sam", "Solomon's Deli", "where should I eat now", "best ramen near me", "drinks with Priya")) assertFalse(AskSolo.asks(q), q)
        val m = AskDiary(listOf(v("Koba", "restaurant", "2026-10-01", 4, listOf(d("Ramen")), "Japanese", vibes = l("Solo")), v("Koba", "restaurant", "2026-11-01", 5, vibes = l("Solo", "Quiet")), v("Marlow", "restaurant", "2026-12-01", 5, vibes = l("With friends")), v("Fallen", "restaurant", "2026-06-01", 5, vibes = l("Solo")), v("Fallen", "restaurant", "2026-12-02", 2),
            v("Dim", "bar", "2026-12-03", 4), v("Meh Place", "restaurant", "2026-12-04", 3, vibes = l("Solo")), v("Bait", "restaurant", "2026-12-05", 5, city = "Dubai", country = "AE")))
        fun mine(f: AskFilters) = AskSolo.mine(m, f.copy(intent = Intent.places), "")
        mine(AskFilters())!!.let { assertEquals("Koba", it.visit.name); assertEquals(2, it.times); assertTrue(it.allLoved) }; assertEquals("Koba", mine(AskFilters(where = "Singapore"))?.visit?.name)
        mine(AskFilters(where = "Dubai"))!!.let { assertEquals("Bait", it.visit.name); assertEquals(0, it.times) }; assertEquals("Dim", mine(AskFilters(kind = "bar"))?.visit?.name); assertEquals("Koba", mine(AskFilters(dishes = l("ramen")))?.visit?.name)
        assertNull(mine(AskFilters(dishes = l("sushi")))); assertNull(mine(AskFilters(isNew = true))); assertNull(mine(AskFilters(diets = l("vegan")))); assertEquals("Koba", mine(AskFilters(vibes = l("quiet", "alone")))?.visit?.name)
        (m.answer(AskFilters(vibes = l("alone"))) as AskFound.Several).let { assertEquals(3, it.total); assertEquals("Meh Place", it.visits[0].name) }
    }
    @Test fun `two friends called Priya`() {
        val vs = listOf(v("One", "bar", "2026-10-01", 5, with = l("Priya")).copy(peopleIds = setOf("a")), v("Two", "bar", "2026-10-02", 5, with = l("Priya")).copy(peopleIds = setOf("b")), v("Three", "bar", "2026-10-03", 5, with = l("Priyanka")).copy(peopleIds = setOf("c")))
        assertEquals(l("Two"), names(AskDiary(vs, listOf(AskDiary.Someone("b", "Priya"))).answer(AskFilters(people = l("Priya"))))); assertEquals(3, names(AskDiary(vs).answer(AskFilters(people = l("Priya")))).size)
    }
}
