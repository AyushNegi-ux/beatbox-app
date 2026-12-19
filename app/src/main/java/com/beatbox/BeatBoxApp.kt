package com.beatbox

import android.app.Application
import coil3.ImageLoader
import coil3.PlatformContext
import coil3.SingletonImageLoader
import coil3.disk.DiskCache
import coil3.memory.MemoryCache
import coil3.network.okhttp.OkHttpNetworkFetcherFactory
import coil3.request.crossfade
import com.beatbox.data.Http
import com.beatbox.data.MusicRepository
import com.beatbox.data.subsonic.Subsonic
import com.beatbox.ui.ScreenCache
import okio.Path.Companion.toOkioPath

class BeatBoxApp : Application(), SingletonImageLoader.Factory {
    /**
     * Artwork on the app's shared HTTP client (warm connections to Google's
     * image hosts), a fifth of memory for decoded images and 100 MB on disk,
     * with a short cross-fade as each one lands.
     */
    override fun newImageLoader(context: PlatformContext): ImageLoader =
        ImageLoader.Builder(context)
            .components {
                // The same picture asked for several times at once is downloaded once.
                add(com.beatbox.ui.components.OneFetchPerImage())
                add(OkHttpNetworkFetcherFactory(callFactory = { Http.client }))
                add(coil3.svg.SvgDecoder.Factory())
                add(coil3.map.Mapper<String, String> { data, _ -> com.beatbox.data.library.LibraryArtwork.local(data) })
                // A cover on your own server is stored without credentials; sign it here.
                add(coil3.map.Mapper<String, String> { data, _ -> if (Subsonic.isCoverRef(data)) Subsonic.resolveCover(data) else null })
            }
            .memoryCache { MemoryCache.Builder().maxSizePercent(context, 0.2).build() }
            .diskCache {
                DiskCache.Builder()
                    .directory(context.cacheDir.resolve("image_cache").toOkioPath())
                    .maxSizeBytes(100L * 1024 * 1024)
                    .build()
            }
            .crossfade(200)
            .build()

    override fun onCreate() {
        super.onCreate()
        // First, so a crash anywhere after this is kept for Export diagnostics.
        com.beatbox.data.CrashLog.install(this)
        // The listener's country for YouTube's suggestions, also when the app starts from
        // Android Auto or the widget and the activity (which sets it again) never opens.
        com.beatbox.data.innertube.Innertube.regionOverride = com.beatbox.data.UserCountry.quick(this)
        // The home-screen widget follows the shared player service.
        com.beatbox.data.AppHooks.onPlayerChanged = { context, player ->
            com.beatbox.widget.NowPlayingWidget.refresh(context, player)
            com.beatbox.lyrics.LyricsOutside.onPlayer(player)
        }
        // The notification's covers through the app's image cache, shared with the player's.
        com.beatbox.playback.PlaybackHooks.sessionArtwork = { SessionArtwork(it) }
        com.beatbox.data.AppHooks.onPlayerStopped = { context ->
            com.beatbox.widget.NowPlayingWidget.stopped(context)
            com.beatbox.lyrics.LyricsOutside.onPlayer(null)
        }
        java.util.Locale.setDefault(com.beatbox.ui.theme.AppLanguages.wrap(this).resources.configuration.locales[0])
        // The words on every screen, in the chosen language (the phone's own when none is chosen).
        com.beatbox.i18n.Tr.use(this, com.beatbox.ui.theme.AppLanguages.selected(this).tag)
        // Telegram as a music source runs on TDLib, which only the phone app carries, and only a
        // build with the library in it (see third_party/tdlib): without it Telegram shows as unavailable.
        if (com.beatbox.telegram.TdlibPresence.packaged(this)) {
            com.beatbox.data.telegram.Telegram.clientFactory = { com.beatbox.telegram.TdlTelegramClient() }
        }
        com.beatbox.data.Core.init(this)
        // Tips at first use: which were seen, and none while the welcome is up.
        com.beatbox.data.tips.Tips.init(this)
        com.beatbox.data.tips.Tips.welcoming = {
            com.beatbox.data.settings.AppSettings.ui.value.welcome == com.beatbox.data.settings.WelcomeState.DUE
        }
        // Settings › Equalizer › Each output its own: follows the output from now on.
        com.beatbox.playback.OutputEqualizer.start(this)
        // A launcher icon that's no longer offered (Kitty, Chef, Ember) becomes Classic.
        com.beatbox.ui.settings.retireAppIcons(this)
        // The icon's long-press shortcuts, published again only for a new version or language.
        com.beatbox.ui.LauncherShortcuts.update(this)
        // The "What's this song?" widget's tap: the card over other apps, or the app, as allowed now.
        com.beatbox.widget.RecognizeWidget.refresh(this)
        // Lyrics on widgets and floating over other apps; each does nothing until turned on.
        com.beatbox.lyrics.FloatingLyrics.install(this)
        com.beatbox.lyrics.LyricsOutside.install(this, com.beatbox.widget.WidgetLyrics, com.beatbox.lyrics.FloatingLyrics)
        // Spotify's personal song radio, when Spotify is connected; the cookie stays with the WebView.
        com.beatbox.data.spotify.SpotifyWebPlayer.account = {
            if (com.beatbox.ui.spotify.SpotifyConnection.connected.value) com.beatbox.ui.spotify.SpotifyConnection.cookie() else null
        }
        // Last session's Home, shown at once and refreshed in the background.
        // Kept under the country and language it was made for: opened somewhere else, Home is fetched afresh.
        MusicRepository.init(this)?.let { saved ->
            ScreenCache.put(com.beatbox.ui.home.homeCacheKey(locale = MusicRepository.savedHomeLocale ?: MusicRepository.homeLocale()), saved, at = MusicRepository.homeSavedAt)
        }
        // After history, library, downloads and account: they tell an existing user from a new one.
        com.beatbox.data.Welcome.settle(this)
    }

    override fun onConfigurationChanged(newConfig: android.content.res.Configuration) {
        super.onConfigurationChanged(newConfig)
        // The phone's language changed: follow it, when the app is set to.
        com.beatbox.i18n.Tr.use(this, com.beatbox.ui.theme.AppLanguages.selected(this).tag)
        com.beatbox.ui.LauncherShortcuts.update(this)
    }
}
