import 'package:material_ui/material_ui.dart';

import '../../core/i18n/parking_strings.dart';
import '../../data/preferences_repository.dart';
import '../../domain/models/parking_models.dart';
import '../../services/geocode_service.dart';

/// Top CABA search bar with instant local `barrios_index.json` autocomplete,
/// persisted recent searches history, bounded Nominatim address submit, and
/// removable destination anchor chip (fully localized in ES / EN / PT).
class ParkingSearchBar extends StatefulWidget {
  const ParkingSearchBar({
    super.key,
    required this.barrios,
    required this.searching,
    required this.offlineMode,
    required this.darkMode,
    required this.onSelectBarrio,
    required this.onSubmitQuery,
    this.searchAnchor,
    this.onClearAnchor,
    this.onTapAnchor,
    this.searchHistory = const [],
    this.onSelectHistory,
    this.onClearHistory,
    this.lang = AppLang.es,
  });

  final List<BarrioIndexItem> barrios;
  final bool searching;
  final bool offlineMode;
  final bool darkMode;
  final ValueChanged<BarrioIndexItem> onSelectBarrio;
  final ValueChanged<String> onSubmitQuery;
  final ParkingSearchAnchor? searchAnchor;
  final VoidCallback? onClearAnchor;
  final VoidCallback? onTapAnchor;
  final List<SearchHistoryItem> searchHistory;
  final ValueChanged<SearchHistoryItem>? onSelectHistory;
  final VoidCallback? onClearHistory;
  final AppLang lang;

  @override
  State<ParkingSearchBar> createState() => _ParkingSearchBarState();
}

class _ParkingSearchBarState extends State<ParkingSearchBar> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  bool _showSuggestions = false;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_handleFocusChange);
  }

  @override
  void dispose() {
    _focusNode.removeListener(_handleFocusChange);
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _handleFocusChange() {
    if (!mounted) return;
    setState(() {
      _showSuggestions = _focusNode.hasFocus;
    });
  }

  void _submitCurrent() {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    _focusNode.unfocus();
    setState(() => _showSuggestions = false);
    widget.onSubmitQuery(text);
  }

  void _pickBarrio(BarrioIndexItem barrio) {
    _controller.text = barrio.name;
    _focusNode.unfocus();
    setState(() => _showSuggestions = false);
    widget.onSelectBarrio(barrio);
  }

  void _pickHistory(SearchHistoryItem item) {
    _controller.text = item.label;
    _focusNode.unfocus();
    setState(() => _showSuggestions = false);
    widget.onSelectHistory?.call(item);
  }

  void _clearInput() {
    _controller.clear();
    setState(() {});
    widget.onClearAnchor?.call();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tr = ParkingStrings(widget.lang);
    final query = _controller.text.trim();
    final suggestions = _showSuggestions
        ? filterBarrios(widget.barrios, query, limit: 6)
        : const <BarrioIndexItem>[];
    final showAddressRow =
        _showSuggestions && query.length >= 3 && !widget.searching;

    final filteredHistory = _showSuggestions && widget.searchHistory.isNotEmpty
        ? (query.isEmpty
            ? widget.searchHistory.take(5).toList(growable: false)
            : widget.searchHistory
                .where((h) => h.label.toLowerCase().contains(query.toLowerCase()))
                .take(3)
                .toList(growable: false))
        : const <SearchHistoryItem>[];

    final surfaceColor =
        widget.darkMode ? const Color(0xF00F172A) : const Color(0xF7FFFFFF);
    final borderColor =
        widget.darkMode ? const Color(0xFF334155) : const Color(0xFFCBD5E1);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          elevation: 2,
          color: surfaceColor,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
            side: BorderSide(color: borderColor),
          ),
          child: SizedBox(
            height: 40,
            child: Row(
              children: [
                const SizedBox(width: 12),
                Icon(
                  Icons.search_rounded,
                  size: 18,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    key: const ValueKey('parking-search-input'),
                    controller: _controller,
                    focusNode: _focusNode,
                    textInputAction: TextInputAction.search,
                    style: theme.textTheme.bodyMedium?.copyWith(fontSize: 13.5),
                    decoration: InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      hintText: widget.offlineMode
                          ? tr.s('searchHintOffline')
                          : tr.s('searchHintOnline'),
                      hintStyle: theme.textTheme.bodyMedium?.copyWith(
                        fontSize: 13,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    onChanged: (_) => setState(() => _showSuggestions = true),
                    onSubmitted: (_) => _submitCurrent(),
                  ),
                ),
                if (widget.searching)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 10),
                    child: SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                else if (_controller.text.isNotEmpty ||
                    widget.searchAnchor != null)
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 17),
                    tooltip: tr.s('clearSearchTooltip'),
                    visualDensity: VisualDensity.compact,
                    onPressed: _clearInput,
                  )
                else
                  IconButton(
                    icon: const Icon(Icons.arrow_forward_rounded, size: 17),
                    tooltip: tr.s('submitSearchTooltip'),
                    visualDensity: VisualDensity.compact,
                    onPressed: _submitCurrent,
                  ),
              ],
            ),
          ),
        ),
        if (!_showSuggestions && widget.searchAnchor != null)
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Material(
                elevation: 1,
                color: widget.darkMode
                    ? const Color(0xE61E293B)
                    : const Color(0xF5FFF7ED),
                shape: StadiumBorder(
                  side: BorderSide(
                    color: const Color(0xFFF97316).withValues(alpha: 0.65),
                  ),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: widget.onTapAnchor,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(9, 4, 6, 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.place_rounded,
                          size: 14,
                          color: Color(0xFFF97316),
                        ),
                        const SizedBox(width: 4),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 200),
                          child: Text(
                            widget.searchAnchor!.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        InkWell(
                          onTap: _clearInput,
                          borderRadius: BorderRadius.circular(10),
                          child: const Padding(
                            padding: EdgeInsets.all(2),
                            child: Icon(Icons.close_rounded, size: 13),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (_showSuggestions &&
            (filteredHistory.isNotEmpty ||
                suggestions.isNotEmpty ||
                showAddressRow))
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Material(
              elevation: 6,
              color: surfaceColor,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: borderColor),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 270),
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  children: [
                    if (showAddressRow)
                      ListTile(
                        dense: true,
                        visualDensity: VisualDensity.compact,
                        leading: Icon(
                          widget.offlineMode
                              ? Icons.wifi_off_rounded
                              : Icons.travel_explore_rounded,
                          size: 18,
                          color: const Color(0xFFF97316),
                        ),
                        title: Text(
                          tr.s('searchInCaba', {'query': query}),
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        subtitle: Text(
                          widget.offlineMode
                              ? tr.s('searchOfflineCacheNote')
                              : tr.s('searchOnlineOsmNote'),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        onTap: _submitCurrent,
                      ),
                    if (filteredHistory.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 4, 8, 2),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                tr.s('recentSearches'),
                                style: theme.textTheme.labelSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                            if (widget.onClearHistory != null)
                              TextButton(
                                onPressed: widget.onClearHistory,
                                style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 0,
                                  ),
                                  minimumSize: Size.zero,
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                                child: Text(
                                  tr.s('clearHistory'),
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: theme.colorScheme.primary,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      for (final h in filteredHistory)
                        ListTile(
                          dense: true,
                          visualDensity: VisualDensity.compact,
                          leading: Icon(
                            Icons.history_rounded,
                            size: 17,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          title: Text(
                            h.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: h.sub != null && h.sub!.isNotEmpty
                              ? Text(
                                  h.sub!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                )
                              : null,
                          onTap: () => _pickHistory(h),
                        ),
                      if (suggestions.isNotEmpty) const Divider(height: 6),
                    ],
                    for (final b in suggestions)
                      ListTile(
                        dense: true,
                        visualDensity: VisualDensity.compact,
                        leading: Icon(
                          Icons.location_city_rounded,
                          size: 17,
                          color: theme.colorScheme.primary,
                        ),
                        title: Text(
                          b.name,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        subtitle: Text(
                          b.medido > 0
                              ? tr.s('barrioSubtitleMetered', {
                                  'comuna': b.comuna,
                                  'blocks': b.veredas,
                                  'metered': b.medido,
                                })
                              : tr.s('barrioSubtitleSimple', {
                                  'comuna': b.comuna,
                                  'blocks': b.veredas,
                                }),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        onTap: () => _pickBarrio(b),
                      ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
