package com.lukacode.sosapp.location

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class LotPromptPolicyTest {
    private class MemStore : KeyValueStore {
        val map = HashMap<String, Any>()
        override fun getLong(key: String, def: Long): Long = map[key] as? Long ?: def
        override fun getString(key: String): String? = map[key] as? String
        override fun edit(block: KeyValueStore.Editor.() -> Unit) {
            object : KeyValueStore.Editor {
                override fun putLong(key: String, value: Long) {
                    map[key] = value
                }

                override fun putString(key: String, value: String) {
                    map[key] = value
                }

                override fun remove(key: String) {
                    map.remove(key)
                }
            }.block()
        }
    }

    private var now = 1_000_000L
    private val policy = LotPromptPolicy(MemStore()) { now }
    private val lat = TestGeo.at(0.0).first
    private val lng = TestGeo.at(0.0).second

    @Test
    fun `ignored prompt suppresses all lots for five minutes`() {
        policy.notePrompted(listOf("A1"), lat, lng)
        now += 4 * 60_000
        assertFalse(policy.canPrompt(listOf("B2")))
        now += 2 * 60_000
        assertTrue(policy.canPrompt(listOf("B2")))
    }

    @Test
    fun `decline suppresses for ten minutes`() {
        policy.decline(listOf("A1"), lat, lng)
        now += 9 * 60_000
        assertFalse(policy.canPrompt(listOf("B2")))
        now += 2 * 60_000
        assertTrue(policy.canPrompt(listOf("B2")))
    }

    @Test
    fun `ignored prompt does not shorten an active decline cooldown`() {
        policy.decline(listOf("A1"), lat, lng)
        policy.notePrompted(listOf("B2"), lat, lng)
        now += 7 * 60_000
        assertFalse(policy.canPrompt(listOf("C3")))
    }

    @Test
    fun `same lot stays silent until the user moves away`() {
        policy.notePrompted(listOf("A1"), lat, lng)
        now += 30 * 60_000
        policy.noteFix(listOf("A1"), lat, lng)
        assertFalse(policy.canPrompt(listOf("A1")))
        val (fLat, fLng) = TestGeo.at(80.0)
        policy.noteFix(emptyList(), fLat, fLng)
        assertTrue(policy.canPrompt(listOf("A1")))
    }
}
