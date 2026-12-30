import 'package:material_ui/material_ui.dart';

import '../../domain/models/parking_models.dart';
import '../../services/geocode_service.dart';

/// Top CABA search bar with instant local `barrios_index.json` autocomplete,
/// bounded Nominatim address submit, and removable destination anchor chip.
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

  void _clearInput() {
    _controller.clear();
    setState(() {});
    widget.onClearAnchor?.call();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final query = _controller.text.trim();
    final suggestions = _showSuggestions
        ? filterBarrios(widget.barrios, query, limit: 6)
        : const <BarrioIndexItem>[];
    final showAddressRow =
        _showSuggestions && query.length >= 3 && !widget.searching;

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
                          ? 'Buscar barrio CABA (offline)...'
                          : 'Calle, altura o barrio CABA...',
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
                    tooltip: 'Limpiar búsqueda',
                    visualDensity: VisualDensity.compact,
                    onPressed: _clearInput,
                  )
                else
                  IconButton(
                    icon: const Icon(Icons.arrow_forward_rounded, size: 17),
                    tooltip: 'Buscar dirección o barrio',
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
        if (_showSuggestions && (suggestions.isNotEmpty || showAddressRow))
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
                constraints: const BoxConstraints(maxHeight: 240),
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
                          'Buscar "$query" en CABA',
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        subtitle: Text(
                          widget.offlineMode
                              ? 'Usará caché local si existe (sin conexión)'
                              : 'Dirección / esquina vía OpenStreetMap',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        onTap: _submitCurrent,
                      ),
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
                          'Comuna ${b.comuna} · ${b.veredas} cuadras${b.medido > 0 ? ' · ${b.medido} medidas' : ''}',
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
