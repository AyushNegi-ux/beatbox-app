import 'package:flutter/material.dart';

class SettingsScreen extends StatelessWidget {
  final Color accentColor;
  final bool dynamicThemeFromArt;
  final bool amoledMode;
  final String playerBgStyle;
  final String playerLayoutStyle;
  final int crossfadeSeconds;
  final String eqPreset;
  final double volumeBoostDb;
  final double playbackSpeed;
  final double playbackPitch;
  final bool skipSilence;
  final bool lowDataMode;
  final List<String> blockedArtists;
  final int totalPlays;
  final int totalMinutes;
  final List<Color> themeChoices;
  final ValueChanged<Color> onSelectAccentColor;
  final ValueChanged<bool> onToggleDynamicTheme;
  final ValueChanged<bool> onToggleAmoled;
  final ValueChanged<String> onSelectPlayerBg;
  final ValueChanged<String> onSelectPlayerLayout;
  final VoidCallback onOpenCrossfade;
  final ValueChanged<String> onSelectEqPreset;
  final ValueChanged<double> onChangeVolumeBoost;
  final ValueChanged<double> onSelectSpeed;
  final ValueChanged<double> onSelectPitch;
  final ValueChanged<bool> onToggleSkipSilence;
  final ValueChanged<bool> onToggleLowData;
  final ValueChanged<String> onUnblockArtist;
  final VoidCallback onBackupLibrary;
  final VoidCallback onRestoreLibrary;
  final VoidCallback onResetStats;

  const SettingsScreen({
    super.key,
    required this.accentColor,
    required this.dynamicThemeFromArt,
    required this.amoledMode,
    required this.playerBgStyle,
    required this.playerLayoutStyle,
    required this.crossfadeSeconds,
    required this.eqPreset,
    required this.volumeBoostDb,
    required this.playbackSpeed,
    required this.playbackPitch,
    required this.skipSilence,
    required this.lowDataMode,
    required this.blockedArtists,
    required this.totalPlays,
    required this.totalMinutes,
    required this.themeChoices,
    required this.onSelectAccentColor,
    required this.onToggleDynamicTheme,
    required this.onToggleAmoled,
    required this.onSelectPlayerBg,
    required this.onSelectPlayerLayout,
    required this.onOpenCrossfade,
    required this.onSelectEqPreset,
    required this.onChangeVolumeBoost,
    required this.onSelectSpeed,
    required this.onSelectPitch,
    required this.onToggleSkipSilence,
    required this.onToggleLowData,
    required this.onUnblockArtist,
    required this.onBackupLibrary,
    required this.onRestoreLibrary,
    required this.onResetStats,
  });

  Widget _sectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
      child: Text(
        title.toUpperCase(),
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.3,
          color: accentColor,
        ),
      ),
    );
  }

  Widget _cardGroup(List<Widget> children) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: amoledMode ? const Color(0xFF101010) : const Color(0xFF1C1C1C),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white10),
      ),
      child: Column(children: children),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bgColor = amoledMode ? Colors.black : const Color(0xFF121212);

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        title: const Text(
          'Settings',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          _sectionHeader('Appearance & Player UI'),
          _cardGroup([
            SwitchListTile(
              activeColor: accentColor,
              secondary: Icon(Icons.palette_outlined, color: accentColor),
              title: const Text('Dynamic Color from Album Art'),
              subtitle: const Text(
                'Tints navigation & player to the current song',
                style: TextStyle(fontSize: 12, color: Colors.white60),
              ),
              value: dynamicThemeFromArt,
              onChanged: onToggleDynamicTheme,
            ),
            const Divider(height: 1, color: Colors.white10),
            SwitchListTile(
              activeColor: accentColor,
              secondary: Icon(Icons.contrast_rounded, color: accentColor),
              title: const Text('Pure Black AMOLED Mode'),
              subtitle: const Text(
                'True black background for OLED displays',
                style: TextStyle(fontSize: 12, color: Colors.white60),
              ),
              value: amoledMode,
              onChanged: onToggleAmoled,
            ),
            const Divider(height: 1, color: Colors.white10),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Player Layout Style',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      ('expressive', 'Expressive'),
                      ('poster', 'Poster'),
                      ('vinyl', 'Vinyl Disc'),
                      ('minimal', 'Minimal'),
                    ].map((e) {
                      final sel = playerLayoutStyle == e.$1;
                      return ChoiceChip(
                        label: Text(e.$2),
                        selected: sel,
                        selectedColor: accentColor,
                        labelStyle: TextStyle(
                          color: sel ? Colors.black : Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                        onSelected: (_) => onSelectPlayerLayout(e.$1),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Player Background Style',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      ('transparent', 'Transparent Glass'),
                      ('dynamic', 'Dynamic'),
                      ('amoled', 'AMOLED'),
                      ('midnight', 'Midnight'),
                    ].map((e) {
                      final sel = playerBgStyle == e.$1;
                      return ChoiceChip(
                        label: Text(e.$2),
                        selected: sel,
                        selectedColor: accentColor,
                        labelStyle: TextStyle(
                          color: sel ? Colors.black : Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                        onSelected: (_) => onSelectPlayerBg(e.$1),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Accent Color',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: themeChoices.map((c) {
                      final isSel = c.toARGB32() == accentColor.toARGB32();
                      return GestureDetector(
                        onTap: () => onSelectAccentColor(c),
                        child: Container(
                          margin: const EdgeInsets.only(right: 12),
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: c,
                            shape: BoxShape.circle,
                            border: isSel
                                ? Border.all(color: Colors.white, width: 3)
                                : null,
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          ]),

          _sectionHeader('Audio & Playback'),
          _cardGroup([
            ListTile(
              leading: Icon(Icons.graphic_eq, color: accentColor),
              title: const Text('Crossfade Duration'),
              subtitle: Text(
                crossfadeSeconds > 0 ? '${crossfadeSeconds}s smooth fade' : 'Off',
                style: const TextStyle(fontSize: 12, color: Colors.white60),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: onOpenCrossfade,
            ),
            const Divider(height: 1, color: Colors.white10),
            SwitchListTile(
              activeColor: accentColor,
              secondary: Icon(Icons.fast_forward_rounded, color: accentColor),
              title: const Text('Skip Silence'),
              value: skipSilence,
              onChanged: onToggleSkipSilence,
            ),
            const Divider(height: 1, color: Colors.white10),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Equalizer Preset',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: ['Flat', 'Bass Boost', 'Pop', 'Rock', 'Vocal']
                        .map((p) {
                      final sel = eqPreset == p;
                      return ChoiceChip(
                        label: Text(p),
                        selected: sel,
                        selectedColor: accentColor,
                        labelStyle: TextStyle(
                          color: sel ? Colors.black : Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                        onSelected: (_) => onSelectEqPreset(p),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Volume Boost',
                        style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                      ),
                      Text(
                        '+${volumeBoostDb.toInt()} dB',
                        style: TextStyle(
                          color: accentColor,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    activeColor: accentColor,
                    min: 0,
                    max: 10,
                    divisions: 5,
                    value: volumeBoostDb,
                    onChanged: onChangeVolumeBoost,
                  ),
                  const Text(
                    'Playback Speed & Pitch',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [0.75, 1.0, 1.25, 1.5].map((s) {
                      final sel = playbackSpeed == s;
                      return ChoiceChip(
                        label: Text('${s}x'),
                        selected: sel,
                        selectedColor: accentColor,
                        labelStyle: TextStyle(
                          color: sel ? Colors.black : Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                        onSelected: (_) => onSelectSpeed(s),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [0.85, 1.0, 1.15].map((p) {
                      final sel = playbackPitch == p;
                      return ChoiceChip(
                        label: Text('Pitch ${p}x'),
                        selected: sel,
                        selectedColor: accentColor,
                        labelStyle: TextStyle(
                          color: sel ? Colors.black : Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                        onSelected: (_) => onSelectPitch(p),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          ]),

          _sectionHeader('Content & Privacy'),
          _cardGroup([
            SwitchListTile(
              activeColor: accentColor,
              secondary: Icon(Icons.data_saver_on_rounded, color: accentColor),
              title: const Text('Low Data Mode'),
              subtitle: const Text(
                'Fewer background carousels on mobile data',
                style: TextStyle(fontSize: 12, color: Colors.white60),
              ),
              value: lowDataMode,
              onChanged: onToggleLowData,
            ),
            if (blockedArtists.isNotEmpty) ...[
              const Divider(height: 1, color: Colors.white10),
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Blocked Artists (Tap to Unblock)',
                      style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: blockedArtists
                          .map((a) => InputChip(
                                label: Text(a, style: const TextStyle(fontSize: 12)),
                                onDeleted: () => onUnblockArtist(a),
                              ))
                          .toList(),
                    ),
                  ],
                ),
              ),
            ],
          ]),

          _sectionHeader('Backup & Statistics'),
          _cardGroup([
            ListTile(
              leading: Icon(Icons.upload_rounded, color: accentColor),
              title: const Text('Backup Library to Clipboard'),
              onTap: onBackupLibrary,
            ),
            const Divider(height: 1, color: Colors.white10),
            ListTile(
              leading: Icon(Icons.download_rounded, color: accentColor),
              title: const Text('Restore Library from Clipboard'),
              onTap: onRestoreLibrary,
            ),
            const Divider(height: 1, color: Colors.white10),
            ListTile(
              leading: const Icon(Icons.restart_alt_rounded, color: Colors.redAccent),
              title: const Text('Reset Listening Stats'),
              subtitle: Text(
                '$totalPlays plays · $totalMinutes mins listened',
                style: const TextStyle(fontSize: 12, color: Colors.white60),
              ),
              onTap: onResetStats,
            ),
          ]),
        ],
      ),
    );
  }
}
