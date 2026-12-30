import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/preferences_repository.dart';
import '../../domain/models/parking_models.dart';
import '../../services/official_clock_service.dart';
import '../../services/parking_alarm_service.dart';
import '../../services/parking_cloud_service.dart';

/// Full-featured Settings screen mirroring Web `SettingsModal.tsx` plus
/// Android-specific alarm/notification permission controls and legal notices.
class ParkingSettingsScreen extends StatefulWidget {
  const ParkingSettingsScreen({
    super.key,
    required this.darkMode,
    required this.prefs,
    required this.hasGps,
    required this.hasSearchAnchor,
    required this.clockStatus,
    required this.alarmService,
    required this.onApplyPatch,
    required this.onImportAll,
    required this.onResetDefaults,
    required this.onSyncClock,
    this.authSession,
    this.onOpenAccount,
    this.isFullscreen = false,
    this.onToggleFullscreen,
    this.onOpenPrivacyPolicy,
  });

  final bool darkMode;
  final StoredPreferences prefs;
  final bool hasGps;
  final bool hasSearchAnchor;
  final ClockStatus clockStatus;
  final ParkingAlarmService alarmService;
  final ValueChanged<StoredPreferences> onApplyPatch;
  final ValueChanged<StoredPreferences> onImportAll;
  final Future<void> Function() onResetDefaults;
  final Future<ClockStatus> Function() onSyncClock;
  final ParkingAuthSession? authSession;
  final VoidCallback? onOpenAccount;
  final bool isFullscreen;
  final VoidCallback? onToggleFullscreen;
  final VoidCallback? onOpenPrivacyPolicy;

  @override
  State<ParkingSettingsScreen> createState() => _ParkingSettingsScreenState();
}

class _ParkingSettingsScreenState extends State<ParkingSettingsScreen> {
  static const List<int> _radiusPresets = [200, 400, 600, 1000, 1500, 2000];
  static const List<int> _leadPresets = [10, 15, 20, 30, 45, 60];
  static const List<int> _stayPresets = [1, 2, 3, 4, 6, 8, 12];

  late bool _darkMode;
  late int _stayHours;
  late bool _remEnabled;
  late int _remLeadMin;
  late bool _nearbyEnabled;
  late int _nearbyRadiusMeters;
  late NearbyAnchorMode _nearbyAnchor;
  late List<LayerChipKey> _visibleLayerChips;
  late bool _colorblindFriendly;
  late bool _highlightSelected;
  late bool _reducedMotion;
  late bool _hapticAlerts;
  late bool _soundAlerts;
  late bool _offlineMode;
  late ClockStatus _clockStatus;

  bool? _notifPermission;
  bool? _exactAlarmGranted;
  bool _syncingClock = false;

  @override
  void initState() {
    super.initState();
    _syncFromProps(widget.darkMode, widget.prefs);
    _clockStatus = widget.clockStatus;
    _refreshAndroidPermissions();
  }

  void _syncFromProps(bool darkMode, StoredPreferences p) {
    _darkMode = darkMode;
    _stayHours = p.stayHours ?? 3;
    _remEnabled = p.remEnabled ?? true;
    _remLeadMin = p.remLeadMin ?? 30;
    _nearbyEnabled = p.nearbyEnabled ?? false;
    _nearbyRadiusMeters = p.nearbyRadiusMeters ?? 500;
    _nearbyAnchor = p.nearbyAnchor ?? NearbyAnchorMode.auto;
    _visibleLayerChips = p.visibleLayerChips ?? List<LayerChipKey>.from(LayerChipKey.values);
    _colorblindFriendly = p.colorblindFriendly ?? false;
    _highlightSelected = p.highlightSelectedElement ?? true;
    _reducedMotion = p.reducedMotion ?? false;
    _hapticAlerts = p.hapticAlerts ?? true;
    _soundAlerts = p.soundAlerts ?? true;
    _offlineMode = p.offlineMode ?? false;
  }

  Future<void> _refreshAndroidPermissions() async {
    final notif = await widget.alarmService.hasNotificationPermission();
    final exact = await widget.alarmService.canScheduleExactAlarms();
    if (!mounted) return;
    setState(() {
      _notifPermission = notif;
      _exactAlarmGranted = exact;
    });
  }

  StoredPreferences _currentSnapshot() => StoredPreferences(
        darkMode: _darkMode,
        stayHours: _stayHours,
        remEnabled: _remEnabled,
        remLeadMin: _remLeadMin,
        nearbyEnabled: _nearbyEnabled,
        nearbyRadiusMeters: _nearbyRadiusMeters,
        nearbyAnchor: _nearbyAnchor,
        visibleLayerChips: _visibleLayerChips,
        colorblindFriendly: _colorblindFriendly,
        highlightSelectedElement: _highlightSelected,
        reducedMotion: _reducedMotion,
        hapticAlerts: _hapticAlerts,
        soundAlerts: _soundAlerts,
        offlineMode: _offlineMode,
      );

  void _patch(StoredPreferences patch) {
    widget.onApplyPatch(patch);
  }

  String _fmtRadius(int m) =>
      m >= 1000 ? '${(m / 1000).toStringAsFixed(m % 1000 == 0 ? 0 : 1)} km' : '$m m';

  void _toggleVisibleChip(LayerChipKey chip) {
    final exists = _visibleLayerChips.contains(chip);
    final next = exists
        ? _visibleLayerChips.where((c) => c != chip).toList(growable: false)
        : LayerChipKey.values
            .where((c) => c == chip || _visibleLayerChips.contains(c))
            .toList(growable: false);
    setState(() => _visibleLayerChips = next);
    _patch(StoredPreferences(visibleLayerChips: next));
  }

  Future<void> _handleExportJson() async {
    final json = exportPreferencesJson(_currentSnapshot());
    await Clipboard.setData(ClipboardData(text: json));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Configuración JSON copiada al portapapeles.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _handleImportJson() async {
    final controller = TextEditingController();
    final imported = await showDialog<StoredPreferences>(
      context: context,
      builder: (dialogCtx) {
        String? errorText;
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: const Text('Importar configuración JSON'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Pegá el JSON exportado desde Baquía Estacionar (Web o Android):',
                    style: TextStyle(fontSize: 12),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: controller,
                    maxLines: 6,
                    decoration: InputDecoration(
                      border: const OutlineInputBorder(),
                      hintText: '{"app": "baquia-estacionar", ...}',
                      errorText: errorText,
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogCtx).pop(),
                  child: const Text('Cancelar'),
                ),
                FilledButton(
                  onPressed: () {
                    try {
                      final parsed =
                          parseImportedPreferencesJson(controller.text);
                      Navigator.of(dialogCtx).pop(parsed);
                    } catch (err) {
                      setDialogState(
                        () => errorText = err.toString().replaceFirst(
                              'FormatException: ',
                              '',
                            ),
                      );
                    }
                  },
                  child: const Text('Importar'),
                ),
              ],
            );
          },
        );
      },
    );
    controller.dispose();
    if (imported == null || !mounted) return;
    widget.onImportAll(imported);
    setState(() {
      _syncFromProps(imported.darkMode ?? _darkMode, _currentSnapshot().merge(imported));
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Preferencias importadas correctamente.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _handleResetDefaults() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Restablecer ajustes'),
        content: const Text(
          'Se restaurarán el tema, radio cercano, recordatorios y chips visibles a sus valores por defecto.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Restablecer'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    await widget.onResetDefaults();
    setState(() {
      _syncFromProps(false, const StoredPreferences());
    });
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Ajustes restablecidos a valores por defecto.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Ajustes · Baquía Estacionar'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Alertas y Radio'),
              Tab(text: 'Mapa e Interfaz'),
              Tab(text: 'Offline y Legal'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _buildAlertsAndRadiusTab(theme),
            _buildMapAndInterfaceTab(theme),
            _buildOfflineAndLegalTab(theme),
          ],
        ),
      ),
    );
  }

  Widget _buildAlertsAndRadiusTab(ThemeData theme) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        _SettingsSectionHeader(
          icon: Icons.notifications_active_rounded,
          title: 'Estacionamiento y alarma nativa',
        ),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: const Text('Activar recordatorio al guardar "Estacioné acá"'),
          subtitle: const Text(
            'Programa una alarma nativa Android que avisa aun con pantalla apagada',
          ),
          value: _remEnabled,
          onChanged: (v) {
            setState(() => _remEnabled = v);
            _patch(StoredPreferences(remEnabled: v));
          },
        ),
        const SizedBox(height: 6),
        Text(
          'Duración por defecto de estadía: $_stayHours h',
          style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final h in _stayPresets)
              ChoiceChip(
                label: Text('$h h'),
                selected: _stayHours == h,
                visualDensity: VisualDensity.compact,
                onSelected: (_) {
                  setState(() => _stayHours = h);
                  _patch(StoredPreferences(stayHours: h));
                },
              ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          'Anticipación del aviso previo: $_remLeadMin min antes',
          style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final m in _leadPresets)
              ChoiceChip(
                label: Text('$m min'),
                selected: _remLeadMin == m,
                visualDensity: VisualDensity.compact,
                onSelected: (_) {
                  setState(() => _remLeadMin = m);
                  _patch(StoredPreferences(remLeadMin: m));
                },
              ),
          ],
        ),
        const SizedBox(height: 8),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: const Text('Sonido de alarma'),
          subtitle: const Text('Reproduce tono al disparar el aviso de vencimiento'),
          value: _soundAlerts,
          onChanged: (v) {
            setState(() => _soundAlerts = v);
            _patch(StoredPreferences(soundAlerts: v));
          },
        ),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: const Text('Vibración háptica'),
          subtitle: const Text('Vibra al disparar el recordatorio de estacionamiento'),
          value: _hapticAlerts,
          onChanged: (v) {
            setState(() => _hapticAlerts = v);
            _patch(StoredPreferences(hapticAlerts: v));
          },
        ),
        const SizedBox(height: 6),
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Permisos Android para recordatorios',
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Icon(
                      _notifPermission == true
                          ? Icons.check_circle_rounded
                          : Icons.warning_amber_rounded,
                      size: 16,
                      color: _notifPermission == true
                          ? const Color(0xFF10B981)
                          : const Color(0xFFF59E0B),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _notifPermission == true
                            ? 'Notificaciones habilitadas'
                            : 'Notificaciones sin permiso',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                    if (_notifPermission != true)
                      TextButton(
                        onPressed: () async {
                          await widget.alarmService
                              .requestNotificationPermission();
                          await _refreshAndroidPermissions();
                        },
                        child: const Text('Habilitar'),
                      ),
                  ],
                ),
                Row(
                  children: [
                    Icon(
                      _exactAlarmGranted == true
                          ? Icons.check_circle_rounded
                          : Icons.schedule_rounded,
                      size: 16,
                      color: _exactAlarmGranted == true
                          ? const Color(0xFF10B981)
                          : theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _exactAlarmGranted == true
                            ? 'Alarmas exactas habilitadas (precisión al minuto)'
                            : 'Alarma aproximada (podés habilitar exactas)',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                    if (_exactAlarmGranted != true)
                      TextButton(
                        onPressed: () async {
                          await widget.alarmService.openExactAlarmSettings();
                          await _refreshAndroidPermissions();
                        },
                        child: const Text('Configurar'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const Divider(height: 28),
        _SettingsSectionHeader(
          icon: Icons.radar_rounded,
          title: 'Radio de búsqueda cercana',
        ),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: const Text('Mostrar anillo de distancia en el mapa'),
          subtitle: Text(
            _nearbyEnabled
                ? 'Anillo celeste de ${_fmtRadius(_nearbyRadiusMeters)} alrededor del punto de referencia'
                : 'Todo CABA sin anillo de referencia',
          ),
          value: _nearbyEnabled,
          onChanged: (v) {
            setState(() => _nearbyEnabled = v);
            _patch(StoredPreferences(nearbyEnabled: v));
          },
        ),
        if (_nearbyEnabled) ...[
          Text(
            'Radio visible: ${_fmtRadius(_nearbyRadiusMeters)}',
            style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
          ),
          Slider(
            min: 100,
            max: 3000,
            divisions: 58,
            value: _nearbyRadiusMeters.toDouble().clamp(100, 3000),
            label: _fmtRadius(_nearbyRadiusMeters),
            onChanged: (val) {
              final snapped = ((val / 50).round() * 50).clamp(100, 3000);
              setState(() => _nearbyRadiusMeters = snapped);
            },
            onChangeEnd: (val) {
              final snapped = ((val / 50).round() * 50).clamp(100, 3000);
              _patch(StoredPreferences(nearbyRadiusMeters: snapped));
            },
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final r in _radiusPresets)
                ChoiceChip(
                  label: Text(_fmtRadius(r)),
                  selected: _nearbyRadiusMeters == r,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) {
                    setState(() => _nearbyRadiusMeters = r);
                    _patch(StoredPreferences(nearbyRadiusMeters: r));
                  },
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Punto de referencia del radio',
            style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              ChoiceChip(
                label: const Text('Automático'),
                selected: _nearbyAnchor == NearbyAnchorMode.auto,
                onSelected: (_) {
                  setState(() => _nearbyAnchor = NearbyAnchorMode.auto);
                  _patch(const StoredPreferences(nearbyAnchor: NearbyAnchorMode.auto));
                },
              ),
              ChoiceChip(
                label: Text(widget.hasGps ? 'Mi GPS (activo)' : 'Mi GPS'),
                selected: _nearbyAnchor == NearbyAnchorMode.gps,
                onSelected: (_) {
                  setState(() => _nearbyAnchor = NearbyAnchorMode.gps);
                  _patch(const StoredPreferences(nearbyAnchor: NearbyAnchorMode.gps));
                },
              ),
              ChoiceChip(
                label: Text(
                  widget.hasSearchAnchor ? 'Destino (fijado)' : 'Destino buscado',
                ),
                selected: _nearbyAnchor == NearbyAnchorMode.search,
                onSelected: (_) {
                  setState(() => _nearbyAnchor = NearbyAnchorMode.search);
                  _patch(
                    const StoredPreferences(nearbyAnchor: NearbyAnchorMode.search),
                  );
                },
              ),
              ChoiceChip(
                label: const Text('Centro del mapa'),
                selected: _nearbyAnchor == NearbyAnchorMode.center,
                onSelected: (_) {
                  setState(() => _nearbyAnchor = NearbyAnchorMode.center);
                  _patch(
                    const StoredPreferences(nearbyAnchor: NearbyAnchorMode.center),
                  );
                },
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildMapAndInterfaceTab(ThemeData theme) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        _SettingsSectionHeader(
          icon: Icons.palette_rounded,
          title: 'Tema y accesibilidad',
        ),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: const Text('Mapa y tema oscuro'),
          subtitle: const Text('Usa OpenFreeMap Dark y tarjetas oscuras'),
          value: _darkMode,
          onChanged: (v) {
            setState(() => _darkMode = v);
            _patch(StoredPreferences(darkMode: v));
          },
        ),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: const Text('Resaltar elemento seleccionado'),
          subtitle: const Text(
            'Reborde oscuro (tema claro) o blanco (tema oscuro) alrededor del elemento en la ficha',
          ),
          value: _highlightSelected,
          onChanged: (v) {
            setState(() => _highlightSelected = v);
            _patch(StoredPreferences(highlightSelectedElement: v));
          },
        ),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: const Text('Paleta apta daltonismo (Okabe-Ito)'),
          subtitle: const Text(
            'Reemplaza verde/rojo por azul/bermellón en las veredas para evitar confusiones',
          ),
          value: _colorblindFriendly,
          onChanged: (v) {
            setState(() => _colorblindFriendly = v);
            _patch(StoredPreferences(colorblindFriendly: v));
          },
        ),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: const Text('Reducir animaciones'),
          subtitle: const Text('Mueve la cámara al instante sin vuelos animados'),
          value: _reducedMotion,
          onChanged: (v) {
            setState(() => _reducedMotion = v);
            _patch(StoredPreferences(reducedMotion: v));
          },
        ),
        if (widget.onToggleFullscreen != null)
          ListTile(
            key: const ValueKey('settings-fullscreen-tile'),
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              widget.isFullscreen
                  ? Icons.fullscreen_exit_rounded
                  : Icons.fullscreen_rounded,
              color: theme.colorScheme.primary,
            ),
            title: Text(
              widget.isFullscreen
                  ? 'Salir de pantalla completa'
                  : 'Pantalla completa del mapa',
            ),
            subtitle: const Text(
              'Oculta barras del sistema y controles superiores para despejar el mapa',
            ),
            trailing: OutlinedButton(
              onPressed: () {
                Navigator.of(context).maybePop();
                widget.onToggleFullscreen?.call();
              },
              child: Text(widget.isFullscreen ? 'Salir' : 'Activar'),
            ),
          ),
        const Divider(height: 24),
        Row(
          children: [
            Expanded(
              child: Text(
                'Chips visibles en el mapa (${_visibleLayerChips.length}/${LayerChipKey.values.length})',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            TextButton.icon(
              onPressed: () {
                final all = List<LayerChipKey>.from(LayerChipKey.values);
                setState(() => _visibleLayerChips = all);
                _patch(StoredPreferences(visibleLayerChips: all));
              },
              icon: const Icon(Icons.restart_alt_rounded, size: 16),
              label: const Text('Todos'),
            ),
          ],
        ),
        Text(
          'Ocultá chips que no usás para despejar la barra superior.',
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 8),
        for (final chip in LayerChipKey.values)
          CheckboxListTile(
            dense: true,
            visualDensity: VisualDensity.compact,
            contentPadding: EdgeInsets.zero,
            title: Text(chip.label, style: theme.textTheme.bodyMedium),
            value: _visibleLayerChips.contains(chip),
            onChanged: (_) => _toggleVisibleChip(chip),
          ),
      ],
    );
  }

  Widget _buildOfflineAndLegalTab(ThemeData theme) {
    final skewMin = (_clockStatus.skewMs.abs() / 60000).round();
    final session = widget.authSession;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
        if (widget.onOpenAccount != null) ...[
          _SettingsSectionHeader(
            icon: Icons.cloud_outlined,
            title: 'Cuenta Google y Nube (opcional)',
          ),
          Card(
            margin: const EdgeInsets.only(bottom: 12),
            child: ListTile(
              leading: Icon(
                session != null
                    ? Icons.cloud_done_rounded
                    : Icons.account_circle_outlined,
                color: session != null
                    ? const Color(0xFF10B981)
                    : theme.colorScheme.primary,
              ),
              title: Text(
                session != null
                    ? session.bestDisplayName
                    : 'Uso anónimo (sin cuenta)',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                session != null
                    ? '${session.email ?? 'Google vinculado'} · Comunidad y sincronización activas'
                    : 'Iniciá sesión en 1 toque para Comunidad, reportes, votos y sync en nube.',
                style: theme.textTheme.bodySmall,
              ),
              trailing: TextButton(
                onPressed: () {
                  Navigator.of(context).pop();
                  widget.onOpenAccount?.call();
                },
                child: Text(session != null ? 'Gestionar' : 'Ingresar'),
              ),
            ),
          ),
        ],
        _SettingsSectionHeader(
          icon: Icons.wifi_off_rounded,
          title: 'Conectividad y reloj oficial',
        ),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: const Text('Modo sin conexión'),
          subtitle: const Text(
            'Pausa búsquedas online (Nominatim) y sync de reloj; usa solo el mapa vectorial offline y los barrios locales.',
          ),
          value: _offlineMode,
          onChanged: (v) {
            setState(() => _offlineMode = v);
            _patch(StoredPreferences(offlineMode: v));
          },
        ),
        Card(
          margin: const EdgeInsets.symmetric(vertical: 8),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Reloj oficial Buenos Aires (ART · UTC-3)',
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  switch (_clockStatus.source) {
                    ClockSource.server => 'Fuente: servidor oficial (/api/time)',
                    ClockSource.gps => 'Fuente: timestamp de señal GPS',
                    ClockSource.device => 'Fuente: reloj local proyectado a ART',
                  },
                  style: theme.textTheme.bodySmall,
                ),
                if (_clockStatus.hasSignificantSkew) ...[
                  const SizedBox(height: 4),
                  Text(
                    '⚠ El reloj de tu dispositivo difiere ~$skewMin min de la hora oficial de Buenos Aires. Las reglas y alarmas se calculan con hora oficial ART.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: (_offlineMode || _syncingClock)
                      ? null
                      : () async {
                          setState(() => _syncingClock = true);
                          try {
                            final st = await widget.onSyncClock();
                            if (mounted) {
                              setState(() => _clockStatus = st);
                            }
                          } finally {
                            if (mounted) {
                              setState(() => _syncingClock = false);
                            }
                          }
                        },
                  icon: _syncingClock
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.sync_rounded, size: 16),
                  label: const Text('Sincronizar reloj ahora'),
                ),
              ],
            ),
          ),
        ),
        const Divider(height: 24),
        _SettingsSectionHeader(
          icon: Icons.backup_rounded,
          title: 'Respaldo y restablecimiento',
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: _handleExportJson,
              icon: const Icon(Icons.content_copy_rounded, size: 16),
              label: const Text('Exportar JSON'),
            ),
            OutlinedButton.icon(
              onPressed: _handleImportJson,
              icon: const Icon(Icons.file_upload_outlined, size: 16),
              label: const Text('Importar JSON'),
            ),
            OutlinedButton.icon(
              onPressed: _handleResetDefaults,
              icon: const Icon(Icons.restart_alt_rounded, size: 16),
              label: const Text('Restablecer'),
            ),
          ],
        ),
        const Divider(height: 28),
        _SettingsSectionHeader(
          icon: Icons.privacy_tip_outlined,
          title: 'Privacidad y cumplimiento Google Play',
        ),
        Card(
          margin: const EdgeInsets.only(bottom: 12),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '• Ubicación GPS solo en primer plano cuando la solicitás (nunca rastreo en segundo plano).\n'
                  '• Cuenta Google 100 % opcional; el mapa offline y las alarmas locales funcionan sin iniciar sesión.\n'
                  '• Sin permisos invasivos ni exenciones de optimización de batería.',
                  style: theme.textTheme.bodySmall?.copyWith(height: 1.4),
                ),
                if (widget.onOpenPrivacyPolicy != null) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    key: const ValueKey('settings-privacy-policy-btn'),
                    onPressed: widget.onOpenPrivacyPolicy,
                    icon: const Icon(Icons.open_in_new_rounded, size: 15),
                    label: const Text('Ver Política de Privacidad (/privacy)'),
                  ),
                ],
              ],
            ),
          ),
        ),
        _SettingsSectionHeader(
          icon: Icons.gavel_rounded,
          title: 'Fuentes y atribución legal',
        ),
        Text(
          '• Datos oficiales de estacionamiento, paradas, ferias FIAB, entornos, mapa del delito, riesgo hídrico, contenedores, cámaras y playas: Gobierno de la Ciudad Autónoma de Buenos Aires (GCBA Datos Abiertos · Ley 2.148).\n'
          '• Cartografía base, ciclovías, obras viales y garajes: colaboradores de OpenStreetMap (ODbL) y OpenFreeMap.\n'
          '• Señales viales relevadas en calle: Mapillary (CC BY-SA 4.0).\n'
          '• Residentes registrados (CABA): en zona tarifada, los residentes empadronados vía MiBA estacionan gratis en un radio de 300 m sin reservar lugar exclusivo.\n'
          '• Aviso legal: verificá siempre en el lugar cartelería vigente, ochavas, sendas peatonales, rampas de discapacidad, entradas de garaje (+1 m en calles angostas), reservas domiciliarias y operativos temporales.',
          style: theme.textTheme.bodySmall?.copyWith(height: 1.45),
        ),
      ],
      ),
    );
  }
}

class _SettingsSectionHeader extends StatelessWidget {
  const _SettingsSectionHeader({required this.icon, required this.title});

  final IconData icon;
  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Icon(icon, size: 18, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          Text(
            title,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
              color: theme.colorScheme.primary,
            ),
          ),
        ],
      ),
    );
  }
}
