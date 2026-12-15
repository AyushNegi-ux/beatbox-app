package com.opentune.data

import java.util.concurrent.TimeUnit
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import okhttp3.CacheControl
import okhttp3.Request

@Serializable
data class MaintenanceState(
    val enabled: Boolean = false,
    val title: String = "Under Maintenance",
    val message: String = "BeatBox is currently undergoing maintenance. We will be back shortly.",
    val reopenAt: String = "",
)

/**
 * Checks [URL] to see whether the app is temporarily paused for maintenance.
 * Fails open (`enabled = false`) on any network, timeout, or parse error so
 * offline or poor-connection users are never accidentally locked out.
 */
object MaintenanceCheck {
    private const val URL = "https://ayushnegi-ux.github.io/beatbox-app/maintenance.json"
    private val json = Json { ignoreUnknownKeys = true }
    private val client by lazy {
        Http.client.newBuilder().callTimeout(4, TimeUnit.SECONDS).build()
    }

    private val mutable = MutableStateFlow(MaintenanceState())
    val state: StateFlow<MaintenanceState> = mutable.asStateFlow()

    suspend fun refresh(): MaintenanceState = withContext(Dispatchers.IO) {
        val fetched = runCatching {
            val req = Request.Builder()
                .url(URL)
                .cacheControl(CacheControl.FORCE_NETWORK)
                .build()
            client.newCall(req).execute().use { res ->
                if (!res.isSuccessful) return@use null
                val body = res.body?.string()?.takeIf { it.isNotBlank() } ?: return@use null
                json.decodeFromString<MaintenanceState>(body)
            }
        }.getOrNull()
        val next = fetched ?: MaintenanceState(enabled = false)
        mutable.value = next
        next
    }
}
