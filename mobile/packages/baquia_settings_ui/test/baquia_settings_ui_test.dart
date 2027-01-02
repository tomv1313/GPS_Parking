import 'package:baquia_settings_ui/baquia_settings_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('normalizeBaquiaSearchQuery strips accents and lowercases', () {
    expect(
      normalizeBaquiaSearchQuery('  Vibración & Señalización Ñ  '),
      'vibracion & senalizacion n',
    );
  });

  testWidgets(
      'BaquiaSettingsCard omits null optional slots and interleaves dividers',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          useMaterial3: true,
          cardTheme: BaquiaSettingsTheme.cardTheme(
            ColorScheme.fromSeed(seedColor: Colors.teal),
          ),
        ),
        home: Scaffold(
          body: BaquiaSettingsCard(
            children: [
              const BaquiaSettingsSwitchTile(
                icon: Icons.volume_up_outlined,
                title: 'Sound',
                value: true,
                onChanged: null,
              ),
              null,
              const BaquiaSettingsSwitchTile(
                icon: Icons.vibration_rounded,
                title: 'Vibration',
                value: false,
                onChanged: null,
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.text('Sound'), findsOneWidget);
    expect(find.text('Vibration'), findsOneWidget);
    expect(find.byType(Divider), findsOneWidget);
  });

  testWidgets(
      'BaquiaReorderableChecklistCard toggles items and supports Spotify-style drag handle',
      (tester) async {
    final order = <String>['a', 'b', 'c'];
    final checked = <String>{'a', 'c'};
    var resetTapped = false;

    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            return Scaffold(
              body: SingleChildScrollView(
                child: BaquiaReorderableChecklistCard<String>(
                  title: 'Layers',
                  subtitle: 'Press and hold or drag ≡',
                  items: order,
                  itemIdBuilder: (id) => id,
                  labelBuilder: (id) => 'Layer $id',
                  isChecked: checked.contains,
                  onToggle: (id, v) => setState(() {
                    if (v) {
                      checked.add(id);
                    } else {
                      checked.remove(id);
                    }
                  }),
                  onReorder: (oldIndex, newIndex) => setState(() {
                    final moved = order.removeAt(oldIndex);
                    order.insert(newIndex, moved);
                  }),
                  resetButtonLabel: 'Reset order',
                  onResetOrder: () => resetTapped = true,
                ),
              ),
            );
          },
        ),
      ),
    );

    expect(find.byIcon(Icons.drag_handle_rounded), findsNWidgets(3));
    expect(find.byType(ReorderableDragStartListener), findsNWidgets(3));
    expect(find.byType(ReorderableDelayedDragStartListener), findsNWidgets(3));

    // Toggle item 'b'
    await tester.tap(find.byKey(const ValueKey('reorderable-item-check-b')));
    await tester.pumpAndSettle();
    expect(checked.contains('b'), isTrue);

    // Drag item 'a' handle downward past item 'c'
    final firstHandle = find.byKey(const ValueKey('reorderable-item-drag-a'));
    await tester.drag(firstHandle, const Offset(0, 140));
    await tester.pumpAndSettle();
    expect(order.first, isNot('a'));

    // Reset button works
    await tester.tap(find.text('Reset order'));
    await tester.pumpAndSettle();
    expect(resetTapped, isTrue);
  });

  testWidgets('BaquiaEcosystemAppsCard highlights current app and opens siblings',
      (tester) async {
    var openedAlarm = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BaquiaEcosystemAppsCard(
            title: 'Baquía Ecosystem',
            currentApp: BaquiaEcosystemAppId.parking,
            currentBadgeLabel: 'Current',
            openButtonLabel: 'Open',
            apps: [
              BaquiaEcosystemAppEntry(
                id: BaquiaEcosystemAppId.alarm,
                name: 'Baquía Alarma GPS',
                description: 'Arrival GPS alarm',
                icon: Icons.alarm_on_rounded,
                onOpen: () => openedAlarm = true,
              ),
              const BaquiaEcosystemAppEntry(
                id: BaquiaEcosystemAppId.parking,
                name: 'Baquía Estacionar',
                description: 'CABA parking map',
                icon: Icons.local_parking_rounded,
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.text('Current'), findsOneWidget);
    await tester.tap(find.text('Open'));
    await tester.pump();
    expect(openedAlarm, isTrue);
  });

  testWidgets(
      'BaquiaTonePickerTile, BaquiaChipGroupTile, BaquiaDualDropdownTile and BaquiaCloudBackupCard cover Alarm & Radar widgets',
      (tester) async {
    var ringtonePicked = false;
    var audioPicked = false;
    var toneReset = false;
    var selectedChip = 10;
    var startHour = 23;
    var endHour = 7;
    var backedUp = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              BaquiaSettingsCard(
                children: [
                  BaquiaTonePickerTile<String>(
                    title: 'Tono de alarma',
                    activeToneLabel: 'Mi canción.mp3',
                    phoneTonesLabel: 'Tonos del teléfono',
                    audioFileLabel: 'Canción / audio',
                    defaultButtonLabel: 'Por defecto',
                    hasCustomTone: true,
                    onPickSystemRingtone: () => ringtonePicked = true,
                    onPickLocalAudioFile: () => audioPicked = true,
                    onResetDefaultTone: () => toneReset = true,
                  ),
                  BaquiaChipGroupTile<int>(
                    icon: Icons.snooze_rounded,
                    title: 'Posponer alarma',
                    selectedValue: selectedChip,
                    options: const [
                      BaquiaChipOption(value: 5, label: '5 min'),
                      BaquiaChipOption(value: 10, label: '10 min'),
                      BaquiaChipOption(value: 15, label: '15 min'),
                    ],
                    onSelected: (v) => selectedChip = v,
                  ),
                  BaquiaDualDropdownTile<int>(
                    icon: Icons.bedtime_outlined,
                    title: 'Horas silenciosas',
                    firstLabel: 'Desde',
                    firstValue: startHour,
                    firstItems: const [
                      DropdownMenuItem(value: 22, child: Text('22:00')),
                      DropdownMenuItem(value: 23, child: Text('23:00')),
                    ],
                    onFirstChanged: (v) {
                      if (v != null) startHour = v;
                    },
                    secondLabel: 'Hasta',
                    secondValue: endHour,
                    secondItems: const [
                      DropdownMenuItem(value: 6, child: Text('06:00')),
                      DropdownMenuItem(value: 7, child: Text('07:00')),
                    ],
                    onSecondChanged: (v) {
                      if (v != null) endHour = v;
                    },
                  ),
                ],
              ),
              BaquiaCloudBackupCard(
                title: 'Copia en la nube',
                subtitle: 'Sincronizá tus ajustes',
                signedIn: true,
                backupLabel: 'Guardar copia',
                onBackup: () => backedUp = true,
              ),
            ],
          ),
        ),
      ),
    );

    await tester.tap(find.text('Tonos del teléfono'));
    await tester.tap(find.text('Canción / audio'));
    await tester.tap(find.text('Por defecto'));
    await tester.tap(find.text('15 min'));
    await tester.tap(find.text('Guardar copia'));
    await tester.pump();

    expect(ringtonePicked, isTrue);
    expect(audioPicked, isTrue);
    expect(toneReset, isTrue);
    expect(selectedChip, 15);
    expect(startHour, 23);
    expect(endHour, 7);
    expect(backedUp, isTrue);
  });
}
