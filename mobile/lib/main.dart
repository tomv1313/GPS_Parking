import 'package:baquia_settings_ui/baquia_settings_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'data/preferences_repository.dart';
import 'presentation/parking_home_screen.dart';
import 'presentation/providers/parking_providers.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: BaquiaParkingApp()));
}

class BaquiaParkingApp extends ConsumerWidget {
  const BaquiaParkingApp({super.key, this.mapBuilder});

  final ParkingMapBuilder? mapBuilder;

  ThemeData _buildLightTheme({required bool highContrast}) {
    final baseScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF0EA5E9),
      brightness: Brightness.light,
    );
    final scheme = highContrast
        ? baseScheme.copyWith(
            primary: const Color(0xFF0369A1),
            onPrimary: Colors.white,
            surface: Colors.white,
            onSurface: Colors.black,
            outline: Colors.black,
          )
        : baseScheme;
    return ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      scaffoldBackgroundColor: highContrast ? Colors.white : scheme.surface,
      appBarTheme: BaquiaSettingsTheme.appBarTheme(scheme),
      cardTheme: BaquiaSettingsTheme.cardTheme(
        scheme,
        highContrast: highContrast,
      ),
      dividerTheme: highContrast
          ? const DividerThemeData(color: Colors.black87, thickness: 1.4)
          : null,
    );
  }

  ThemeData _buildDarkTheme({
    required bool amoledBlack,
    required bool highContrast,
  }) {
    final baseScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF0EA5E9),
      brightness: Brightness.dark,
    );
    final scheme = baseScheme.copyWith(
      surface: amoledBlack ? Colors.black : baseScheme.surface,
      surfaceContainerLowest:
          amoledBlack ? Colors.black : baseScheme.surfaceContainerLowest,
      surfaceContainerLow:
          amoledBlack ? const Color(0xFF0A0A0A) : baseScheme.surfaceContainerLow,
      surfaceContainer:
          amoledBlack ? const Color(0xFF121212) : baseScheme.surfaceContainer,
      surfaceContainerHigh:
          amoledBlack ? const Color(0xFF161616) : baseScheme.surfaceContainerHigh,
      onSurface: highContrast ? Colors.white : baseScheme.onSurface,
      primary: highContrast ? const Color(0xFF38BDF8) : baseScheme.primary,
      outline: highContrast ? Colors.white : baseScheme.outline,
    );
    return ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      scaffoldBackgroundColor: amoledBlack ? Colors.black : scheme.surface,
      canvasColor: amoledBlack ? Colors.black : null,
      appBarTheme: BaquiaSettingsTheme.appBarTheme(
        scheme,
        amoledBlack: amoledBlack,
      ),
      cardTheme: BaquiaSettingsTheme.cardTheme(
        scheme,
        amoledBlack: amoledBlack,
        highContrast: highContrast,
      ),
      dialogTheme: amoledBlack
          ? const DialogThemeData(backgroundColor: Color(0xFF0E0E0E))
          : null,
      bottomSheetTheme: amoledBlack
          ? const BottomSheetThemeData(backgroundColor: Color(0xFF0E0E0E))
          : null,
      dividerTheme: highContrast
          ? const DividerThemeData(color: Colors.white70, thickness: 1.4)
          : null,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themePref = ref.watch(themeModePrefProvider);
    final amoledBlack = ref.watch(amoledBlackProvider);
    final uiScale = ref.watch(uiScaleProvider);
    final highContrast = ref.watch(highContrastProvider);

    final themeMode = switch (themePref) {
      ThemeModePref.system => ThemeMode.system,
      ThemeModePref.light => ThemeMode.light,
      ThemeModePref.dark => ThemeMode.dark,
    };

    return MaterialApp(
      title: 'Baquía Estacionar',
      debugShowCheckedModeBanner: false,
      themeMode: themeMode,
      theme: _buildLightTheme(highContrast: highContrast),
      darkTheme: _buildDarkTheme(
        amoledBlack: amoledBlack,
        highContrast: highContrast,
      ),
      builder: (context, child) {
        if (child == null) return const SizedBox.shrink();
        final mq = MediaQuery.of(context);
        final scaledFactor =
            (mq.textScaler.scale(1.0) * uiScale.textScaleFactor).clamp(0.85, 1.85);
        return MediaQuery(
          data: mq.copyWith(
            textScaler: TextScaler.linear(scaledFactor),
            highContrast: mq.highContrast || highContrast,
          ),
          child: child,
        );
      },
      home: ParkingHomeScreen(mapBuilder: mapBuilder),
    );
  }
}
