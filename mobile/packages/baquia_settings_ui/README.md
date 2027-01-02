# baquia_settings_ui

Kit modular de UI para pantallas de **Ajustes** compartido entre todas las apps del ecosistema **Baquía**:
- **Baquía Alarma GPS** (`GPS_Alarm`) — fuente de diseño de referencia
- **Baquía Estacionar** (`GPS_Parking`)
- **Baquía Radar** (`GPS_Radar`)

## Principios de diseño
- **100 % paridad visual con Baquía Alarma GPS**:
  - `Card` con `elevation: 0`, radio `16`, borde `outlineVariant` (y superficie `#0E0E0E` en AMOLED puro).
  - `AppBar` alineado a la izquierda (`centerTitle: false`, `elevation: 0`).
  - Encabezados de sección (`BaquiaSettingsSectionHeader`) con `titleSmall`, `colorScheme.primary` y peso `w600`.
  - Tarjetas agrupadas (`BaquiaSettingsCard`) que intercalan `Divider(height: 1)` automáticamente y toleran ítems `null` para features opcionales presentes solo en algunas apps del ecosistema.
  - Controles unificados: `BaquiaSettingsSwitchTile`, `BaquiaSettingsDropdownTile`, `BaquiaSettingsOutlinedDropdownTile`, `BaquiaSettingsSliderTile` (con `onChangeEnd`), `BaquiaSettingsActionTile`, `BaquiaSettingsSegmentedTile`, `BaquiaTonePickerTile` (tonos del teléfono + canción/audio local + presets), `BaquiaChipGroupTile` (`ChoiceChip` / `FilterChip`), `BaquiaDualDropdownTile` (rangos horarios Desde/Hasta).
  - Bloques de ecosistema reutilizables: `BaquiaAlertProfilesCard`, `BaquiaCloudBackupCard`, `BaquiaCacheManagerCard`, `BaquiaDiagnosticsCard`, `BaquiaRateUsCard`, `BaquiaEcosystemAppsCard`, y `BaquiaReorderableChecklistCard` (reordenamiento táctil por arrastre estilo Spotify).

## Cómo adoptarlo en otra app del ecosistema
1. Referenciar el paquete como path dependency (o repositorio Git compartido):
   ```yaml
   dependencies:
     baquia_settings_ui:
       path: packages/baquia_settings_ui
   ```
2. Aplicar `BaquiaSettingsTheme.apply(...)` en el `ThemeData` de `MaterialApp`.
3. Importar `package:baquia_settings_ui/baquia_settings_ui.dart` en la pantalla de ajustes.
