import 'package:material_ui/material_ui.dart';

import 'baquia_settings_tiles.dart';

/// Identifies which app in the Baquía ecosystem is currently running.
enum BaquiaEcosystemAppId {
  alarm,
  parking,
  radar,
}

/// Top-of-page Alert Profiles card matching Baquía Alarma GPS's quick profile
/// selector (Suave / Medio / Intenso + optional customized badge + Test + Save
/// + Reset Profile + Reset All).
class BaquiaAlertProfilesCard<T> extends StatelessWidget {
  const BaquiaAlertProfilesCard({
    super.key,
    required this.title,
    required this.selectedProfile,
    required this.segments,
    required this.onSelectProfile,
    this.subtitle,
    this.customizedBadgeLabel,
    this.testButtonLabel,
    this.testButtonKey,
    this.onTestProfile,
    this.saveButtonLabel,
    this.saveButtonKey,
    this.onSaveProfile,
    this.resetButtonLabel,
    this.resetButtonKey,
    this.onResetProfile,
    this.resetAllButtonLabel,
    this.resetAllButtonKey,
    this.onResetAllProfiles,
    this.extraChild,
  });

  final String title;
  final String? subtitle;
  final T selectedProfile;
  final List<ButtonSegment<T>> segments;
  final ValueChanged<T> onSelectProfile;
  final String? customizedBadgeLabel;
  final String? testButtonLabel;
  final Key? testButtonKey;
  final VoidCallback? onTestProfile;
  final String? saveButtonLabel;
  final Key? saveButtonKey;
  final VoidCallback? onSaveProfile;
  final String? resetButtonLabel;
  final Key? resetButtonKey;
  final VoidCallback? onResetProfile;
  final String? resetAllButtonLabel;
  final Key? resetAllButtonKey;
  final VoidCallback? onResetAllProfiles;
  final Widget? extraChild;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.tune_rounded, color: scheme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (customizedBadgeLabel != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.secondaryContainer,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      customizedBadgeLabel!,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onSecondaryContainer,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
            ),
            if (subtitle != null && subtitle!.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                subtitle!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 12),
            SegmentedButton<T>(
              showSelectedIcon: false,
              segments: segments,
              selected: {selectedProfile},
              onSelectionChanged: (set) {
                if (set.isNotEmpty) onSelectProfile(set.first);
              },
            ),
            if (extraChild != null) ...[
              const SizedBox(height: 6),
              extraChild!,
            ],
            if (onTestProfile != null && testButtonLabel != null) ...[
              const SizedBox(height: 12),
              FilledButton.tonalIcon(
                key: testButtonKey,
                onPressed: onTestProfile,
                icon: const Icon(Icons.notifications_active_outlined),
                label: Text(testButtonLabel!),
              ),
            ],
            if (onSaveProfile != null ||
                onResetProfile != null ||
                onResetAllProfiles != null) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  if (onSaveProfile != null && saveButtonLabel != null)
                    FilledButton.tonalIcon(
                      key: saveButtonKey,
                      onPressed: onSaveProfile,
                      icon: const Icon(Icons.save_outlined, size: 17),
                      label: Text(saveButtonLabel!),
                    ),
                  if (onResetProfile != null && resetButtonLabel != null)
                    OutlinedButton.icon(
                      key: resetButtonKey,
                      onPressed: onResetProfile,
                      icon: const Icon(Icons.restore_rounded, size: 17),
                      label: Text(resetButtonLabel!),
                    ),
                  if (onResetAllProfiles != null && resetAllButtonLabel != null)
                    TextButton.icon(
                      key: resetAllButtonKey,
                      onPressed: onResetAllProfiles,
                      icon: const Icon(Icons.restart_alt_rounded, size: 17),
                      label: Text(resetAllButtonLabel!),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Cache manager card matching Baquía Alarma GPS `_CacheManagerCard` 1:1.
class BaquiaCacheManagerCard extends StatelessWidget {
  const BaquiaCacheManagerCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.clearButtonLabel,
    required this.onClearCache,
    this.maxCacheTitle,
    this.maxCacheMb,
    this.maxCacheOptionsMb = const [25, 50, 100, 200, 500],
    this.onMaxCacheChanged,
    this.clearButtonKey,
  });

  final String title;
  final String subtitle;
  final String clearButtonLabel;
  final VoidCallback onClearCache;
  final String? maxCacheTitle;
  final int? maxCacheMb;
  final List<int> maxCacheOptionsMb;
  final ValueChanged<int>? onMaxCacheChanged;
  final Key? clearButtonKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.storage_outlined,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            subtitle,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  key: clearButtonKey,
                  onPressed: onClearCache,
                  icon: const Icon(Icons.cleaning_services_outlined, size: 17),
                  label: Text(clearButtonLabel),
                ),
              ],
            ),
          ),
          if (maxCacheTitle != null &&
              maxCacheMb != null &&
              onMaxCacheChanged != null) ...[
            const Divider(height: 1),
            BaquiaSettingsDropdownTile<int>(
              icon: Icons.data_usage_rounded,
              title: maxCacheTitle!,
              value: maxCacheOptionsMb.contains(maxCacheMb)
                  ? maxCacheMb!
                  : maxCacheOptionsMb.first,
              items: [
                for (final mb in maxCacheOptionsMb)
                  DropdownMenuItem<int>(
                    value: mb,
                    child: Text('$mb MB'),
                  ),
              ],
              onChanged: (v) {
                if (v != null) onMaxCacheChanged!(v);
              },
            ),
          ],
        ],
      ),
    );
  }
}

/// Visual status tone for a single diagnostic indicator row.
enum BaquiaDiagnosticStatusTone {
  ok,
  warning,
  error,
  neutral,
}

/// Single diagnostic row displayed inside [BaquiaDiagnosticsCard].
class BaquiaDiagnosticRow {
  const BaquiaDiagnosticRow({
    required this.icon,
    required this.label,
    required this.statusText,
    this.tone = BaquiaDiagnosticStatusTone.neutral,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final String statusText;
  final BaquiaDiagnosticStatusTone tone;
  final VoidCallback? onTap;
}

/// System diagnostics card matching Baquía Alarma GPS `_QuickDiagnosticsCard`
/// 1:1 (vertical rows with icon, label, and right-aligned status indicator).
class BaquiaDiagnosticsCard extends StatelessWidget {
  const BaquiaDiagnosticsCard({
    super.key,
    required this.title,
    required this.rows,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final List<BaquiaDiagnosticRow> rows;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    Color toneColor(BaquiaDiagnosticStatusTone tone) {
      return switch (tone) {
        BaquiaDiagnosticStatusTone.ok =>
          isDark ? const Color(0xFF34D399) : const Color(0xFF059669),
        BaquiaDiagnosticStatusTone.warning =>
          isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706),
        BaquiaDiagnosticStatusTone.error => scheme.error,
        BaquiaDiagnosticStatusTone.neutral => scheme.onSurfaceVariant,
      };
    }

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.health_and_safety_outlined,
                  color: scheme.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (subtitle != null && subtitle!.isNotEmpty)
                        Text(
                          subtitle!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0) const Divider(height: 1),
              InkWell(
                onTap: rows[i].onTap,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  child: Row(
                    children: [
                      Icon(
                        rows[i].icon,
                        size: 18,
                        color: toneColor(rows[i].tone),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          rows[i].label,
                          style: theme.textTheme.bodyMedium,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          rows[i].statusText,
                          textAlign: TextAlign.end,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: toneColor(rows[i].tone),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (rows[i].onTap != null) ...[
                        const SizedBox(width: 4),
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 16,
                          color: scheme.onSurfaceVariant,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Voluntary Rate Us card matching Baquía Alarma GPS 1:1.
class BaquiaRateUsCard extends StatelessWidget {
  const BaquiaRateUsCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.buttonLabel,
    required this.onRate,
    this.buttonKey,
  });

  final String title;
  final String subtitle;
  final String buttonLabel;
  final VoidCallback onRate;
  final Key? buttonKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.star_rate_rounded,
                  color: theme.colorScheme.primary,
                  size: 26,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            FilledButton.tonalIcon(
              key: buttonKey,
              onPressed: onRate,
              icon: const Icon(Icons.rate_review_outlined, size: 18),
              label: Text(buttonLabel),
            ),
          ],
        ),
      ),
    );
  }
}

/// Descriptor for one sibling app displayed inside [BaquiaEcosystemAppsCard].
class BaquiaEcosystemAppEntry {
  const BaquiaEcosystemAppEntry({
    required this.id,
    required this.name,
    required this.description,
    required this.icon,
    this.onOpen,
  });

  final BaquiaEcosystemAppId id;
  final String name;
  final String description;
  final IconData icon;
  final VoidCallback? onOpen;
}

/// Ecosystem cross-promotion card matching Baquía Alarma GPS 1:1
/// (`CircleAvatar` leading icon + app title/description + `Chip` for current
/// app or `OutlinedButton` "Abrir" for sibling apps).
class BaquiaEcosystemAppsCard extends StatelessWidget {
  const BaquiaEcosystemAppsCard({
    super.key,
    required this.title,
    required this.currentApp,
    required this.currentBadgeLabel,
    required this.openButtonLabel,
    required this.apps,
  });

  final String title;
  final BaquiaEcosystemAppId currentApp;
  final String currentBadgeLabel;
  final String openButtonLabel;
  final List<BaquiaEcosystemAppEntry> apps;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
            child: Row(
              children: [
                Icon(Icons.apps_rounded, color: scheme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          for (var i = 0; i < apps.length; i++) ...[
            if (i > 0) const Divider(height: 1),
            ListTile(
              leading: CircleAvatar(
                backgroundColor: apps[i].id == currentApp
                    ? scheme.primaryContainer
                    : scheme.surfaceContainerHighest,
                foregroundColor: apps[i].id == currentApp
                    ? scheme.onPrimaryContainer
                    : scheme.onSurfaceVariant,
                child: Icon(apps[i].icon, size: 20),
              ),
              title: Text(
                apps[i].name,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(apps[i].description),
              trailing: apps[i].id == currentApp
                  ? Chip(
                      label: Text(currentBadgeLabel),
                      visualDensity: VisualDensity.compact,
                    )
                  : (apps[i].onOpen != null
                      ? OutlinedButton(
                          onPressed: apps[i].onOpen,
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                          ),
                          child: Text(openButtonLabel),
                        )
                      : null),
            ),
          ],
        ],
      ),
    );
  }
}

/// Reusable Cloud & Local Backup card shared across Baquía Alarma GPS,
/// Baquía Radar, and Baquía Estacionar.
class BaquiaCloudBackupCard extends StatelessWidget {
  const BaquiaCloudBackupCard({
    super.key,
    required this.title,
    required this.subtitle,
    this.statusLine,
    this.busy = false,
    this.signedIn = false,
    this.signInLabel,
    this.onSignIn,
    this.backupLabel,
    this.onBackup,
    this.restoreLabel,
    this.onRestore,
    this.exportLabel,
    this.onExport,
    this.importLabel,
    this.onImport,
    this.signOutLabel,
    this.onSignOut,
  });

  final String title;
  final String subtitle;
  final String? statusLine;
  final bool busy;
  final bool signedIn;
  final String? signInLabel;
  final VoidCallback? onSignIn;
  final String? backupLabel;
  final VoidCallback? onBackup;
  final String? restoreLabel;
  final VoidCallback? onRestore;
  final String? exportLabel;
  final VoidCallback? onExport;
  final String? importLabel;
  final VoidCallback? onImport;
  final String? signOutLabel;
  final VoidCallback? onSignOut;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  signedIn
                      ? Icons.cloud_done_outlined
                      : Icons.cloud_outlined,
                  color: scheme.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (busy)
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
              ],
            ),
            if (statusLine != null && statusLine!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                statusLine!,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: scheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (!signedIn && onSignIn != null && signInLabel != null)
                  FilledButton.icon(
                    onPressed: busy ? null : onSignIn,
                    icon: const Icon(Icons.login_rounded, size: 18),
                    label: Text(signInLabel!),
                  ),
                if (signedIn && onBackup != null && backupLabel != null)
                  FilledButton.tonalIcon(
                    onPressed: busy ? null : onBackup,
                    icon: const Icon(Icons.cloud_upload_outlined, size: 18),
                    label: Text(backupLabel!),
                  ),
                if (signedIn && onRestore != null && restoreLabel != null)
                  OutlinedButton.icon(
                    onPressed: busy ? null : onRestore,
                    icon: const Icon(Icons.cloud_download_outlined, size: 18),
                    label: Text(restoreLabel!),
                  ),
                if (onExport != null && exportLabel != null)
                  OutlinedButton.icon(
                    onPressed: busy ? null : onExport,
                    icon: const Icon(Icons.file_upload_outlined, size: 18),
                    label: Text(exportLabel!),
                  ),
                if (onImport != null && importLabel != null)
                  OutlinedButton.icon(
                    onPressed: busy ? null : onImport,
                    icon: const Icon(Icons.file_download_outlined, size: 18),
                    label: Text(importLabel!),
                  ),
                if (signedIn && onSignOut != null && signOutLabel != null)
                  TextButton.icon(
                    onPressed: busy ? null : onSignOut,
                    icon: const Icon(Icons.logout_rounded, size: 18),
                    label: Text(signOutLabel!),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
