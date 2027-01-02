import 'package:material_ui/material_ui.dart';

/// Section header styled identically to Baquía Alarma GPS `_SectionHeader`.
class BaquiaSettingsSectionHeader extends StatelessWidget {
  const BaquiaSettingsSectionHeader(
    this.title, {
    super.key,
    this.topSpacing = 0,
  });

  final String title;
  final double topSpacing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(left: 4, top: topSpacing, bottom: 8),
      child: Text(
        title,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.primary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// Grouped settings card that filters out `null` optional feature slots and
/// inserts a clean `Divider(height: 1)` between visible rows.
///
/// Passing nullable widgets allows every Baquía app to omit features that do
/// not apply to it without broken spacing or stray dividers.
class BaquiaSettingsCard extends StatelessWidget {
  const BaquiaSettingsCard({
    super.key,
    required this.children,
    this.margin = EdgeInsets.zero,
    this.padding,
  });

  final List<Widget?> children;
  final EdgeInsetsGeometry margin;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final visible = children.whereType<Widget>().toList(growable: false);
    if (visible.isEmpty) return const SizedBox.shrink();

    final col = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < visible.length; i++) ...[
          if (i > 0) const Divider(height: 1),
          visible[i],
        ],
      ],
    );

    return Card(
      margin: margin,
      clipBehavior: Clip.antiAlias,
      child: padding != null ? Padding(padding: padding!, child: col) : col,
    );
  }
}

/// Unified `SwitchListTile` with a leading icon, matching Baquía Alarma GPS.
class BaquiaSettingsSwitchTile extends StatelessWidget {
  const BaquiaSettingsSwitchTile({
    super.key,
    required this.icon,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.iconColor,
    this.enabled = true,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final Color? iconColor;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return SwitchListTile.adaptive(
      secondary: Icon(icon, color: iconColor),
      title: Text(title),
      subtitle: subtitle != null ? Text(subtitle!) : null,
      value: value,
      onChanged: enabled ? onChanged : null,
    );
  }
}

/// Unified dropdown row matching Baquía Alarma GPS `_SettingsDropdownTile<T>`
/// (`ListTile` + leading `Icon` + borderless full-width `DropdownButton<T>`).
class BaquiaSettingsDropdownTile<T> extends StatelessWidget {
  const BaquiaSettingsDropdownTile({
    super.key,
    required this.icon,
    required this.title,
    required this.value,
    required this.items,
    required this.onChanged,
    this.helperText,
    this.dropdownKey,
    this.enabled = true,
  });

  final IconData icon;
  final String title;
  final T value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;
  final String? helperText;
  final Key? dropdownKey;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListTile(
      leading: Icon(icon),
      title: Text(title),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DropdownButton<T>(
              key: dropdownKey,
              value: value,
              isExpanded: true,
              isDense: true,
              underline: const SizedBox.shrink(),
              items: items,
              onChanged: enabled ? onChanged : null,
            ),
            if (helperText != null && helperText!.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                helperText!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Outlined dropdown field inside a settings card matching Baquía Alarma GPS's
/// Android Back-button selector (`DropdownButtonFormField` with
/// `OutlineInputBorder`).
class BaquiaSettingsOutlinedDropdownTile<T> extends StatelessWidget {
  const BaquiaSettingsOutlinedDropdownTile({
    super.key,
    required this.icon,
    required this.title,
    required this.value,
    required this.items,
    required this.onChanged,
    this.subtitle,
    this.dropdownKey,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final T value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;
  final Key? dropdownKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: theme.colorScheme.onSurfaceVariant),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.textTheme.bodyLarge),
                    if (subtitle != null && subtitle!.isNotEmpty)
                      Text(
                        subtitle!,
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
          DropdownButtonFormField<T>(
            key: dropdownKey,
            initialValue: value,
            isExpanded: true,
            decoration: InputDecoration(
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            items: items,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

/// Slider control inside a `ListTile` with leading icon, matching Baquía Alarma
/// GPS TTS speed and volume sliders 1:1.
class BaquiaSettingsSliderTile extends StatelessWidget {
  const BaquiaSettingsSliderTile({
    super.key,
    required this.icon,
    required this.title,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.divisions,
    this.label,
    this.valueLabel,
    this.subtitle,
    this.sliderKey,
    this.enabled = true,
  });

  final IconData icon;
  final String title;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final String? label;
  final String? valueLabel;
  final String? subtitle;
  final ValueChanged<double>? onChanged;
  final Key? sliderKey;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListTile(
      leading: Icon(icon),
      title: Row(
        children: [
          Expanded(child: Text(title)),
          if (valueLabel != null)
            Text(
              valueLabel!,
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
        ],
      ),
      subtitle: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (subtitle != null && subtitle!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(subtitle!),
            ),
          Slider(
            key: sliderKey,
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            label: label ?? valueLabel,
            onChanged: enabled ? onChanged : null,
          ),
        ],
      ),
    );
  }
}

/// Standard action/navigation row inside a settings card.
class BaquiaSettingsActionTile extends StatelessWidget {
  const BaquiaSettingsActionTile({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.iconColor,
    this.titleColor,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final Color? iconColor;
  final Color? titleColor;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(icon, color: iconColor),
      title: Text(
        title,
        style: titleColor != null ? TextStyle(color: titleColor) : null,
      ),
      subtitle: subtitle != null ? Text(subtitle!) : null,
      trailing: trailing ??
          (onTap != null ? const Icon(Icons.chevron_right_rounded) : null),
      onTap: onTap,
    );
  }
}

/// Segmented control row inside a settings card (for 2–4 concise choices like
/// Theme mode, Coordinate format, or Vehicle profile).
class BaquiaSettingsSegmentedTile<T> extends StatelessWidget {
  const BaquiaSettingsSegmentedTile({
    super.key,
    required this.icon,
    required this.title,
    required this.selected,
    required this.segments,
    required this.onSelectionChanged,
    this.subtitle,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final T selected;
  final List<ButtonSegment<T>> segments;
  final ValueChanged<T> onSelectionChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, color: theme.colorScheme.onSurfaceVariant),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.textTheme.bodyLarge),
                    if (subtitle != null && subtitle!.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          subtitle!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SegmentedButton<T>(
            showSelectedIcon: false,
            segments: segments,
            selected: {selected},
            onSelectionChanged: (set) {
              if (set.isNotEmpty) onSelectionChanged(set.first);
            },
          ),
        ],
      ),
    );
  }
}
