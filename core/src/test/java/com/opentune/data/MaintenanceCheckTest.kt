package com.opentune.data

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class MaintenanceCheckTest {
    @Test
    fun parsesEnabledStateWithExtraFields() {
        val parsed = MaintenanceCheck.parseJson(
            """
            {
              "enabled": true,
              "title": "Under Maintenance",
              "message": "Server upgrade in progress.",
              "reopenAt": "10:30 PM IST",
              "extraField": "ignored"
            }
            """.trimIndent()
        )
        assertTrue(parsed!!.enabled)
        assertEquals("Under Maintenance", parsed.title)
        assertEquals("Server upgrade in progress.", parsed.message)
        assertEquals("10:30 PM IST", parsed.reopenAt)
    }

    @Test
    fun parsesDisabledStateWithDefaults() {
        val parsed = MaintenanceCheck.parseJson("""{"enabled": false}""")
        assertFalse(parsed!!.enabled)
        assertEquals("Under Maintenance", parsed.title)
        assertEquals("", parsed.reopenAt)
    }

    @Test
    fun returnsNullOnMalformedJson() {
        assertNull(MaintenanceCheck.parseJson("not json"))
    }
}
