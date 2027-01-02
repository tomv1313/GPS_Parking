import 'package:material_ui/material_ui.dart';

import 'baquia_settings_theme.dart';

/// Diacritic-insensitive, lowercase search normalizer shared across all Baquía
/// settings screens so searching "vibracion" finds "Vibración", etc.
String normalizeBaquiaSearchQuery(String input) {
  return input
      .toLowerCase()
      .replaceAll('á', 'a')
      .replaceAll('à', 'a')
      .replaceAll('ã', 'a')
      .replaceAll('â', 'a')
      .replaceAll('é', 'e')
      .replaceAll('ê', 'e')
      .replaceAll('í', 'i')
      .replaceAll('ó', 'o')
      .replaceAll('ô', 'o')
      .replaceAll('õ', 'o')
      .replaceAll('ú', 'u')
      .replaceAll('ü', 'u')
      .replaceAll('ñ', 'n')
      .replaceAll('ç', 'c')
      .trim();
}

/// Entry shown in the Settings Hub category list.
class BaquiaSettingsCategoryItem {
  const BaquiaSettingsCategoryItem({
    required this.id,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.tileKey,
    this.badge,
  });

  final String id;
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Key? tileKey;
  final Widget? badge;
}

/// Searchable entry returned when the user types in the Settings Hub search bar.
class BaquiaSettingsSearchEntry {
  const BaquiaSettingsSearchEntry({
    required this.title,
    required this.categoryLabel,
    required this.icon,
    required this.keywords,
    required this.onTap,
  });

  final String title;
  final String categoryLabel;
  final IconData icon;
  final String keywords;
  final VoidCallback onTap;

  bool matches(String normalizedQuery) {
    if (normalizedQuery.isEmpty) return true;
    final hay = normalizeBaquiaSearchQuery(
      '$title $categoryLabel $keywords',
    );
    return hay.contains(normalizedQuery);
  }
}

/// Hub category card matching Baquía Alarma GPS `_SettingsMenuTile` 1:1.
class BaquiaSettingsHubTile extends StatelessWidget {
  const BaquiaSettingsHubTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.badge,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Widget? badge;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        leading: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: scheme.primaryContainer.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(
              BaquiaSettingsTheme.tileIconRadius,
            ),
          ),
          child: Icon(icon, color: scheme.onPrimaryContainer, size: 22),
        ),
        title: Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (badge != null) ...[
              const SizedBox(width: 6),
              badge!,
            ],
          ],
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(
            subtitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
        trailing: Icon(
          Icons.chevron_right_rounded,
          color: scheme.onSurfaceVariant,
        ),
        onTap: onTap,
      ),
    );
  }
}

/// Top-level Settings Hub screen with live search bar + category tiles,
/// matching Baquía Alarma GPS `SettingsScreen` 1:1.
class BaquiaSettingsHubScaffold extends StatefulWidget {
  const BaquiaSettingsHubScaffold({
    super.key,
    required this.title,
    required this.searchHint,
    required this.noResultsTextBuilder,
    required this.categories,
    this.searchEntries = const [],
    this.searchFieldKey,
    this.headerWidgets = const [],
    this.footerWidgets = const [],
    this.appBarActions,
  });

  final String title;
  final String searchHint;
  final String Function(String query) noResultsTextBuilder;
  final List<BaquiaSettingsCategoryItem> categories;
  final List<BaquiaSettingsSearchEntry> searchEntries;
  final Key? searchFieldKey;
  final List<Widget> headerWidgets;
  final List<Widget> footerWidgets;
  final List<Widget>? appBarActions;

  @override
  State<BaquiaSettingsHubScaffold> createState() =>
      _BaquiaSettingsHubScaffoldState();
}

class _BaquiaSettingsHubScaffoldState extends State<BaquiaSettingsHubScaffold> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final normalized = normalizeBaquiaSearchQuery(_query);
    final isSearching = normalized.isNotEmpty;

    final filteredEntries = isSearching
        ? widget.searchEntries
            .where((e) => e.matches(normalized))
            .toList(growable: false)
        : const <BaquiaSettingsSearchEntry>[];

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: widget.appBarActions,
      ),
      body: ListView(
        padding: BaquiaSettingsTheme.pagePadding,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: TextField(
              key: widget.searchFieldKey,
              controller: _searchController,
              textInputAction: TextInputAction.search,
              onChanged: (value) => setState(() => _query = value),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search_rounded),
                hintText: widget.searchHint,
                isDense: true,
                filled: true,
                fillColor: theme.colorScheme.surfaceContainerHighest
                    .withValues(alpha: 0.45),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(
                    BaquiaSettingsTheme.searchFieldRadius,
                  ),
                  borderSide: BorderSide(
                    color: theme.colorScheme.outlineVariant,
                  ),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(
                    BaquiaSettingsTheme.searchFieldRadius,
                  ),
                  borderSide: BorderSide(
                    color: theme.colorScheme.outlineVariant,
                  ),
                ),
                suffixIcon: _query.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _query = '');
                        },
                      )
                    : null,
              ),
            ),
          ),
          if (isSearching) ...[
            if (filteredEntries.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 28),
                child: Center(
                  child: Text(
                    widget.noResultsTextBuilder(_query.trim()),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              )
            else
              Card(
                margin: EdgeInsets.zero,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < filteredEntries.length; i++) ...[
                      if (i > 0) const Divider(height: 1),
                      ListTile(
                        leading: Icon(filteredEntries[i].icon),
                        title: Text(filteredEntries[i].title),
                        subtitle: Text(filteredEntries[i].categoryLabel),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: filteredEntries[i].onTap,
                      ),
                    ],
                  ],
                ),
              ),
          ] else ...[
            for (final w in widget.headerWidgets) ...[
              w,
              const SizedBox(height: 12),
            ],
            for (var i = 0; i < widget.categories.length; i++) ...[
              if (i > 0) const SizedBox(height: 10),
              BaquiaSettingsHubTile(
                key: widget.categories[i].tileKey,
                icon: widget.categories[i].icon,
                title: widget.categories[i].title,
                subtitle: widget.categories[i].subtitle,
                badge: widget.categories[i].badge,
                onTap: widget.categories[i].onTap,
              ),
            ],
            for (final w in widget.footerWidgets) ...[
              const SizedBox(height: 12),
              w,
            ],
          ],
        ],
      ),
    );
  }
}

/// Standard category sub-page scaffold matching Baquía Alarma GPS sub-screens
/// (`_SettingsCategoryPage`) 1:1.
class BaquiaSettingsCategoryScaffold extends StatelessWidget {
  const BaquiaSettingsCategoryScaffold({
    super.key,
    required this.title,
    required this.children,
    this.actions,
  });

  final String title;
  final List<Widget> children;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: actions,
      ),
      body: ListView(
        padding: BaquiaSettingsTheme.pagePadding,
        children: children,
      ),
    );
  }
}
