package com.opentune.data

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.SharedPreferences
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.edit
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.NetworkType
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import com.opentune.data.DebugLog as Log
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonObject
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
 * Checks [SITE_URL] (with [RAW_URL] and [API_URL] fallbacks) to see whether the app is
 * temporarily paused for maintenance. Uses cache-busting query parameters so toggles take
 * effect right away, remembers active maintenance locks across offline restarts, and posts
 * a system notification while maintenance mode is on.
 */
object MaintenanceCheck {
    private const val TAG = "MaintenanceCheck"
    private const val SITE_URL = "https://ayushnegi-ux.github.io/beatbox-app/maintenance.json"
    private const val RAW_URL = "https://raw.githubusercontent.com/AyushNegi-ux/beatbox-app/main/site/maintenance.json"
    private const val API_URL = "https://api.github.com/repos/AyushNegi-ux/beatbox-app/contents/site/maintenance.json?ref=main"
    private const val PREFS = "maintenance"
    private const val K_ENABLED = "enabled"
    private const val K_TITLE = "title"
    private const val K_MESSAGE = "message"
    private const val K_REOPEN_AT = "reopenAt"
    private const val K_NOTIFIED_SIG = "notifiedSig"
    private const val WORK = "maintenance-check"
    private const val CHANNEL = "maintenance"
    private const val NOTIFICATION_ID = 7_165

    private val refreshMutex = Mutex()
    private val client by lazy {
        Http.client.newBuilder().callTimeout(12, TimeUnit.SECONDS).build()
    }

    @Volatile
    private var appContext: Context? = null

    @Volatile
    var isConfigured: Boolean = false
        private set

    private val mutable = MutableStateFlow(MaintenanceState())
    val state: StateFlow<MaintenanceState> = mutable.asStateFlow()

    private val _lastError = MutableStateFlow<String?>(null)
    val lastError: StateFlow<String?> = _lastError.asStateFlow()

    internal sealed interface FetchOutcome {
        data class Loaded(val state: MaintenanceState) : FetchOutcome
        data object Missing : FetchOutcome
        data object Failed : FetchOutcome
    }

    internal fun parseJson(body: String): MaintenanceState? =
        runCatching {
            val obj = Json.parseToJsonElement(body).jsonObject
            val enabled = (obj["enabled"] as? JsonPrimitive)?.contentOrNull?.toBooleanStrictOrNull()
                ?: return@runCatching null
            val title = (obj["title"] as? JsonPrimitive)?.contentOrNull?.takeIf { it.isNotBlank() }
                ?: "Under Maintenance"
            val message = (obj["message"] as? JsonPrimitive)?.contentOrNull?.takeIf { it.isNotBlank() }
                ?: "BeatBox is currently undergoing maintenance. We will be back shortly."
            val reopenAt = (obj["reopenAt"] as? JsonPrimitive)?.contentOrNull.orEmpty()
            MaintenanceState(enabled = enabled, title = title, message = message, reopenAt = reopenAt)
        }.getOrNull()

    fun init(context: Context) {
        val ctx = context.applicationContext
        appContext = ctx
        isConfigured = true
        val restored = readPrefs(ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE))
        mutable.value = restored
    }

    fun schedule(context: Context) {
        val ctx = context.applicationContext
        appContext = ctx
        val work = runCatching { WorkManager.getInstance(ctx) }.getOrNull() ?: return
        val request = PeriodicWorkRequestBuilder<Worker>(15, TimeUnit.MINUTES)
            .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
            .build()
        work.enqueueUniquePeriodicWork(WORK, ExistingPeriodicWorkPolicy.KEEP, request)
    }

    suspend fun refresh(context: Context? = appContext): MaintenanceState = withContext(Dispatchers.IO) {
        val ctx = context?.applicationContext ?: appContext
        if (ctx != null) appContext = ctx
        refreshMutex.withLock {
            val stamp = System.currentTimeMillis()
            val primary = fetchUrl("$SITE_URL?t=$stamp")
            val outcome = if (primary is FetchOutcome.Loaded) {
                primary
            } else {
                val raw = fetchUrl("$RAW_URL?t=$stamp")
                if (raw is FetchOutcome.Loaded) {
                    raw
                } else {
                    val api = fetchUrl(API_URL, acceptRawGitHub = true)
                    when {
                        api is FetchOutcome.Loaded -> api
                        primary == FetchOutcome.Missing && raw == FetchOutcome.Missing -> FetchOutcome.Missing
                        else -> FetchOutcome.Failed
                    }
                }
            }
            when (outcome) {
                is FetchOutcome.Loaded -> {
                    _lastError.value = null
                    val next = outcome.state
                    Log.i(TAG, "Maintenance state loaded: enabled=${next.enabled}")
                    mutable.value = next
                    if (ctx != null) {
                        val prefs = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                        savePrefs(prefs, next)
                        if (next.enabled) {
                            notifyIfNeeded(ctx, prefs, next)
                        } else {
                            prefs.edit { remove(K_NOTIFIED_SIG) }
                            cancelNotification(ctx)
                        }
                    }
                    next
                }
                FetchOutcome.Missing -> {
                    _lastError.value = null
                    Log.i(TAG, "Maintenance config absent (404); unlocking")
                    val next = MaintenanceState(enabled = false)
                    mutable.value = next
                    if (ctx != null) {
                        val prefs = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                        savePrefs(prefs, next)
                        prefs.edit { remove(K_NOTIFIED_SIG) }
                        cancelNotification(ctx)
                    }
                    next
                }
                FetchOutcome.Failed -> {
                    if (mutable.value.enabled) {
                        _lastError.value = "Couldn't reach server. Check your connection and try again."
                    } else {
                        _lastError.value = null
                    }
                    mutable.value
                }
            }
        }
    }

    private fun fetchUrl(url: String, acceptRawGitHub: Boolean = false): FetchOutcome {
        return try {
            val req = Request.Builder()
                .url(url)
                .cacheControl(CacheControl.FORCE_NETWORK)
                .header("Cache-Control", "no-cache, no-store, must-revalidate")
                .header("Pragma", "no-cache")
                .apply {
                    if (acceptRawGitHub) header("Accept", "application/vnd.github.raw+json")
                }
                .build()
            client.newCall(req).execute().use { res ->
                when {
                    res.code == 404 || res.code == 410 -> FetchOutcome.Missing
                    !res.isSuccessful -> {
                        Log.w(TAG, "Maintenance check HTTP ${res.code} from $url")
                        FetchOutcome.Failed
                    }
                    else -> {
                        val body = res.body?.string()?.takeIf { it.isNotBlank() } ?: return@use FetchOutcome.Failed
                        val parsed = parseJson(body) ?: run {
                            Log.w(TAG, "Malformed maintenance JSON from $url")
                            return@use FetchOutcome.Failed
                        }
                        FetchOutcome.Loaded(parsed)
                    }
                }
            }
        } catch (e: Exception) {
            Log.w(TAG, "Maintenance check failed for $url: ${e.message}")
            FetchOutcome.Failed
        }
    }

    private fun readPrefs(prefs: SharedPreferences): MaintenanceState {
        val enabled = prefs.getBoolean(K_ENABLED, false)
        if (!enabled) return MaintenanceState(enabled = false)
        return MaintenanceState(
            enabled = true,
            title = prefs.getString(K_TITLE, null)?.takeIf { it.isNotBlank() } ?: "Under Maintenance",
            message = prefs.getString(K_MESSAGE, null)?.takeIf { it.isNotBlank() }
                ?: "BeatBox is currently undergoing maintenance. We will be back shortly.",
            reopenAt = prefs.getString(K_REOPEN_AT, null).orEmpty(),
        )
    }

    private fun savePrefs(prefs: SharedPreferences, state: MaintenanceState) {
        prefs.edit {
            putBoolean(K_ENABLED, state.enabled)
            if (state.enabled) {
                putString(K_TITLE, state.title)
                putString(K_MESSAGE, state.message)
                putString(K_REOPEN_AT, state.reopenAt)
            } else {
                remove(K_TITLE)
                remove(K_MESSAGE)
                remove(K_REOPEN_AT)
            }
        }
    }

    private fun notifyIfNeeded(context: Context, prefs: SharedPreferences, state: MaintenanceState) {
        if (!com.opentune.data.releases.NewReleases.canNotify(context)) return
        val signature = "${state.title}|${state.message}|${state.reopenAt}"
        if (prefs.getString(K_NOTIFIED_SIG, null) == signature) return
        val nm = context.getSystemService(NotificationManager::class.java) ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && nm.getNotificationChannel(CHANNEL) == null) {
            nm.createNotificationChannel(
                NotificationChannel(
                    CHANNEL,
                    com.opentune.i18n.Tr.t("Maintenance notices"),
                    NotificationManager.IMPORTANCE_HIGH,
                )
            )
        }
        val title = state.title.ifBlank { "Under Maintenance" }
        val baseMessage = state.message.ifBlank { "BeatBox is currently undergoing maintenance. We will be back shortly." }
        val fullMessage = if (state.reopenAt.isNotBlank()) {
            "$baseMessage Expected back: ${state.reopenAt}"
        } else {
            baseMessage
        }
        val open = PendingIntent.getActivity(
            context,
            CHANNEL.hashCode(),
            AppHooks.openApp(context),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val notification = NotificationCompat.Builder(context, CHANNEL)
            .setSmallIcon(com.opentune.core.R.drawable.ic_stat_opentune)
            .setContentTitle(title)
            .setContentText(fullMessage)
            .setStyle(NotificationCompat.BigTextStyle().bigText(fullMessage))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setContentIntent(open)
            .setOngoing(true)
            .setAutoCancel(false)
            .build()
        try {
            NotificationManagerCompat.from(context).notify(NOTIFICATION_ID, notification)
            prefs.edit { putString(K_NOTIFIED_SIG, signature) }
        } catch (e: SecurityException) {
            Log.w(TAG, "Not allowed to post maintenance notification", e)
        }
    }

    private fun cancelNotification(context: Context) {
        runCatching { NotificationManagerCompat.from(context).cancel(NOTIFICATION_ID) }
    }

    class Worker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
        override suspend fun doWork(): androidx.work.ListenableWorker.Result {
            refresh(applicationContext)
            return androidx.work.ListenableWorker.Result.success()
        }
    }
}
