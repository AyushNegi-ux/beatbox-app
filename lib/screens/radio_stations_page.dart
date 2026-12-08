/*
 *     Copyright (C) 2026 Valeri Gokadze
 *
 *     Musify is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 *
 *     Musify is distributed in the hope that it will be useful,
 *     but WITHOUT ANY WARRANTY; without even the implied warranty of
 *     MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *     GNU General Public License for more details.
 *
 *     You should have received a copy of the GNU General Public License
 *     along with this program.  If not, see <https://www.gnu.org/licenses/>.
 *
 *
 *     For more information about Musify, including how to contribute,
 *     please visit: https://github.com/AyushNegi-ux/beatbox-app
 */
import 'package:beatbox/constants/app_constants.dart';
import 'package:beatbox/database/radio_stations.db.dart';
import 'package:beatbox/extensions/l10n.dart';
import 'package:beatbox/main.dart';
import 'package:beatbox/models/radio_model.dart';
import 'package:beatbox/services/common_services.dart';
import 'package:beatbox/utilities/flutter_toast.dart';
import 'package:beatbox/widgets/mini_player_bottom_space.dart';
import 'package:beatbox/widgets/radio_station_card.dart';
import 'package:material_ui/material_ui.dart';

class RadioStationsPage extends StatelessWidget {
  const RadioStationsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n!.radioStations)),
      body: ValueListenableBuilder(
        valueListenable: userLikedRadioStations,
        builder: (context, likedStations, _) {
          final stations = _sortWithLikedFirst(
            radioStationsDB,
            likedStations.toSet(),
          );

          if (stations.isEmpty) {
            return Center(child: Text(context.l10n!.noRadioStations));
          }

          return SingleChildScrollView(
            padding: commonSingleChildScrollViewPadding,
            child: Column(
              children: [
                ...List.generate(stations.length, (index) {
                  final station = stations[index];
                  return Padding(
                    key: ValueKey(station.id),
                    padding: const EdgeInsets.only(bottom: 8),
                    child: RadioStationCard(
                      station: station,
                      onPressed: () async {
                        final success = await audioHandler.playRadioStream(
                          id: station.id,
                          name: station.name,
                          streamUrl: station.streamUrl,
                          image: station.image,
                          genre: station.genre,
                        );

                        if (!success && context.mounted) {
                          showToast(context, context.l10n!.error);
                        }
                      },
                    ),
                  );
                }),
                const MiniPlayerBottomSpace(),
              ],
            ),
          );
        },
      ),
    );
  }
}

List<RadioStation> _sortWithLikedFirst(
  List<RadioStation> stations,
  Set<String> likedIds,
) {
  final liked = <RadioStation>[];
  final rest = <RadioStation>[];

  for (final station in stations) {
    if (likedIds.contains(station.id)) {
      liked.add(station);
    } else {
      rest.add(station);
    }
  }

  return [...liked, ...rest];
}
