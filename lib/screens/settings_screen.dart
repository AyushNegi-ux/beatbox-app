import 'package:flutter/material.dart';

class SettingsScreen extends StatefulWidget {
  final Color accentColor;
  final bool dynamicThemeFromArt;
  final bool amoledMode;
  final String playerBgStyle;
  final String playerLayoutStyle;
  final int crossfadeSeconds;
  final bool autoplayEnabled;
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
  final ValueChanged<int> onChangeCrossfade;
  final ValueChanged<bool> onToggleAutoplay;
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
    required this.autoplayEnabled,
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
    required this.onChangeCrossfade,
    required this.onToggleAutoplay,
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

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late Color _accent;
  late bool _dynamicArt;
  late bool _amoled;
  late String _playerBg;
  late String _playerLayout;
  late int _crossfade;
  late bool _autoplay;
  late String _eqPreset;
  late double _volumeBoost;
  late double _speed;
  late double _pitch;
  late bool _skipSilence;
  late bool _lowData;
  late List<String> _blocked;

  @override
  void initState() {
    super.initState();
    _accent = widget.accentColor;
    _dynamicArt = widget.dynamicThemeFromArt;
    _amoled = widget.amoledMode;
    _playerBg = widget.playerBgStyle;
    _playerLayout = widget.playerLayoutStyle;
    _crossfade = widget.crossfadeSeconds;
    _autoplay = widget.autoplayEnabled;
    _eqPreset = widget.eqPreset;
    _volumeBoost = widget.volumeBoostDb;
    _speed = widget.playbackSpeed;
    _pitch = widget.playbackPitch;
    _skipSilence = widget.skipSilence;
    _lowData = widget.lowDataMode;
    _blocked = List.from(widget.blockedArtists);
  }

  Widget _sectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
      child: Text(
        title.toUpperCase(),
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.3,
          color: _accent,
        ),
      ),
    );
  }

  Widget _cardGroup(List<Widget> children) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: _amoled ? const Color(0xFF101010) : const Color(0xFF1C1C1C),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white10),
      ),
      child: Column(children: children),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bgColor = _amoled ? Colors.black : const Color(0xFF121212);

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
              activeColor: _accent,
              secondary: Icon(Icons.palette_outlined, color: _accent),
              title: const Text('Dynamic Color from Album Art'),
              subtitle: const Text(
                'Tints navigation & player to the current song',
                style: TextStyle(fontSize: 12, color: Colors.white60),
              ),
              value: _dynamicArt,
              onChanged: (v) {
                setState(() => _dynamicArt = v);
                widget.onToggleDynamicTheme(v);
              },
            ),
            const Divider(height: 1, color: Colors.white10),
            SwitchListTile(
              activeColor: _accent,
              secondary: Icon(Icons.contrast_rounded, color: _accent),
              title: const Text('Pure Black AMOLED Mode'),
              subtitle: const Text(
                'True black background for OLED displays',
                style: TextStyle(fontSize: 12, color: Colors.white60),
              ),
              value: _amoled,
              onChanged: (v) {
                setState(() => _amoled = v);
                widget.onToggleAmoled(v);
              },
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
                      final sel = _playerLayout == e.$1;
                      return ChoiceChip(
                        label: Text(e.$2),
                        selected: sel,
                        selectedColor: _accent,
                        labelStyle: TextStyle(
                          color: sel ? Colors.black : Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                        onSelected: (_) {
                          setState(() => _playerLayout = e.$1);
                          widget.onSelectPlayerLayout(e.$1);
                        },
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
                      final sel = _playerBg == e.$1;
                      return ChoiceChip(
                        label: Text(e.$2),
                        selected: sel,
                        selectedColor: _accent,
                        labelStyle: TextStyle(
                          color: sel ? Colors.black : Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                        onSelected: (_) {
                          setState(() => _playerBg = e.$1);
                          widget.onSelectPlayerBg(e.$1);
                        },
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
                    children: widget.themeChoices.map((c) {
                      final isSel = c.toARGB32() == _accent.toARGB32();
                      return GestureDetector(
                        onTap: () {
                          setState(() => _accent = c);
                          widget.onSelectAccentColor(c);
                        },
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
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.graphic_eq, color: _accent, size: 20),
                          const SizedBox(width: 8),
                          const Text(
                            'Crossfade (Equal-Power)',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                      Text(
                        _crossfade == 0 ? 'Off' : '${_crossfade}s',
                        style: TextStyle(
                          color: _accent,
                          fontWeight: FontWeight.w800,
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    activeColor: _accent,
                    min: 0,
                    max: 12,
                    divisions: 12,
                    label: _crossfade == 0 ? 'Off' : '${_crossfade}s',
                    value: _crossfade.toDouble(),
                    onChanged: (val) {
                      final sec = val.round();
                      setState(() => _crossfade = sec);
                      widget.onChangeCrossfade(sec);
                    },
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: Colors.white10),
            SwitchListTile(
              activeColor: _accent,
              secondary: Icon(Icons.auto_awesome_rounded, color: _accent),
              title: const Text('Autoplay Similar Songs'),
              subtitle: const Text(
                'Play similar tracks when your queue ends',
                style: TextStyle(fontSize: 12, color: Colors.white60),
              ),
              value: _autoplay,
              onChanged: (v) {
                setState(() => _autoplay = v);
                widget.onToggleAutoplay(v);
              },
            ),
            const Divider(height: 1, color: Colors.white10),
            SwitchListTile(
              activeColor: _accent,
              secondary: Icon(Icons.fast_forward_rounded, color: _accent),
              title: const Text('Skip Silence'),
              value: _skipSilence,
              onChanged: (v) {
                setState(() => _skipSilence = v);
                widget.onToggleSkipSilence(v);
              },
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
                      final sel = _eqPreset == p;
                      return ChoiceChip(
                        label: Text(p),
                        selected: sel,
                        selectedColor: _accent,
                        labelStyle: TextStyle(
                          color: sel ? Colors.black : Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                        onSelected: (_) {
                          setState(() => _eqPreset = p);
                          widget.onSelectEqPreset(p);
                        },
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
                        '+${_volumeBoost.toInt()} dB',
                        style: TextStyle(
                          color: _accent,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    activeColor: _accent,
                    min: 0,
                    max: 10,
                    divisions: 5,
                    value: _volumeBoost,
                    onChanged: (v) {
                      setState(() => _volumeBoost = v);
                      widget.onChangeVolumeBoost(v);
                    },
                  ),
                  const Text(
                    'Playback Speed & Pitch',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [0.75, 1.0, 1.25, 1.5].map((s) {
                      final sel = _speed == s;
                      return ChoiceChip(
                        label: Text('${s}x'),
                        selected: sel,
                        selectedColor: _accent,
                        labelStyle: TextStyle(
                          color: sel ? Colors.black : Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                        onSelected: (_) {
                          setState(() => _speed = s);
                          widget.onSelectSpeed(s);
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [0.85, 1.0, 1.15].map((p) {
                      final sel = _pitch == p;
                      return ChoiceChip(
                        label: Text('Pitch ${p}x'),
                        selected: sel,
                        selectedColor: _accent,
                        labelStyle: TextStyle(
                          color: sel ? Colors.black : Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                        onSelected: (_) {
                          setState(() => _pitch = p);
                          widget.onSelectPitch(p);
                        },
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
              activeColor: _accent,
              secondary: Icon(Icons.data_saver_on_rounded, color: _accent),
              title: const Text('Low Data Mode'),
              subtitle: const Text(
                'Fewer background carousels on mobile data',
                style: TextStyle(fontSize: 12, color: Colors.white60),
              ),
              value: _lowData,
              onChanged: (v) {
                setState(() => _lowData = v);
                widget.onToggleLowData(v);
              },
            ),
            if (_blocked.isNotEmpty) ...[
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
                      children: _blocked
                          .map((a) => InputChip(
                                label: Text(a, style: const TextStyle(fontSize: 12)),
                                onDeleted: () {
                                  setState(() => _blocked.remove(a));
                                  widget.onUnblockArtist(a);
                                },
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
              leading: Icon(Icons.upload_rounded, color: _accent),
              title: const Text('Backup Library to Clipboard'),
              onTap: widget.onBackupLibrary,
            ),
            const Divider(height: 1, color: Colors.white10),
            ListTile(
              leading: Icon(Icons.download_rounded, color: _accent),
              title: const Text('Restore Library from Clipboard'),
              onTap: widget.onRestoreLibrary,
            ),
            const Divider(height: 1, color: Colors.white10),
            ListTile(
              leading: const Icon(Icons.restart_alt_rounded, color: Colors.redAccent),
              title: const Text('Reset Listening Stats'),
              subtitle: Text(
                '${widget.totalPlays} plays · ${widget.totalMinutes} mins listened',
                style: const TextStyle(fontSize: 12, color: Colors.white60),
              ),
              onTap: widget.onResetStats,
            ),
          ]),
        ],
      ),
    );
  }
}
