package com.adityavaidya.chili.core

/*
 * The friend you're part-way through naming while you type (FriendTyping.swift): "the bar with K" offers everyone whose
 * name has a word starting with K.
 */
object FriendTyping {
    data class Name(
        val id: String, val name: String, val username: String? = null,
        /** How often you've been out together: who you go out with most comes first. */
        val together: Int = 0,
    )

    fun fold(s: String): String = FirstName.fold(java.text.Normalizer.normalize(s, java.text.Normalizer.Form.NFKC)).replace("ł", "l")

    /** Where the name being typed starts, and who it could be. Nothing after a space, or once the whole name is there. */
    private fun reading(text: String, people: List<Name>): Pair<Int, List<String>>? {
        if (text.isEmpty() || text.last().isWhitespace()) return null
        // Longest first, so "Kai T" is one name and not somebody with a T.
        for (start in starts(text).takeLast(3)) {
            var typed = fold(text.substring(start))
            if (typed.startsWith("@")) typed = typed.drop(1)
            if (typed.isEmpty()) continue
            val several = " " in typed
            val found = people.mapNotNull { p ->
                val name = fold(p.name)
                when {
                    name == typed -> p to -1
                    name.startsWith(typed) -> p to 0
                    !several && name.split(" ").any { it.isNotEmpty() && it.startsWith(typed) } -> p to 1
                    !several && p.username != null && fold(p.username).startsWith(typed) -> p to 2
                    else -> null
                }
            }
            if (found.isEmpty()) continue
            if (found.size == 1 && found[0].second == -1) return null
            val sorted = found.sortedWith(compareBy<Pair<Name, Int>> { it.second }.thenByDescending { it.first.together }.thenBy { fold(it.first.name) }.thenBy { it.first.id })
            return start to sorted.map { it.first.id }
        }
        return null
    }

    /** Where each word starts, first to last. An opening quote or bracket isn't part of a word. */
    private fun starts(text: String): List<Int> {
        val out = mutableListOf<Int>(); var between = true
        text.forEachIndexed { i, c ->
            if (c.isWhitespace()) between = true
            else if (between && (c.isLetterOrDigit() || c == '@')) { out.add(i); between = false }
        }
        return out
    }

    fun matches(text: String, people: List<Name>): List<String> = reading(text, people)?.second ?: emptyList()

    /** The text with the half-typed name finished, and a space to carry on from. */
    fun finish(text: String, id: String, people: List<Name>): String {
        val r = reading(text, people) ?: return text
        val p = people.firstOrNull { it.id == id } ?: return text
        return text.substring(0, r.first) + p.name + " "
    }

    /** Friends who fit what's typed so far. `beenOutWith`: only people you've been out with. */
    fun fitting(text: String, beenOutWith: Boolean = false): List<Friend> {
        if (text.isEmpty() || text.last().isWhitespace()) return emptyList()
        val byId = Store.friends.associateBy { it.id }
        return matches(text, names(beenOutWith)).mapNotNull { byId[it] }
    }
    fun names(beenOutWith: Boolean): List<Name> {
        // Tagged as friends, or by a name typed before they were one. Nobody's in particular when two share it.
        val n = HashMap<String, Int>()
        val byName = Store.friends.groupBy { fold(it.name) }.filter { it.value.size == 1 }.mapValues { it.value[0].id }
        for (v in Store.visits) for (id in (v.withIds + v.with.mapNotNull { byName[fold(it)] }).toSet()) n[id] = (n[id] ?: 0) + 1
        return Store.friends.filter { !beenOutWith || n[it.id] != null }.map { Name(it.id, it.name, it.username, n[it.id] ?: 0) }
    }
}
