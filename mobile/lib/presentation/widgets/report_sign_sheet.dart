import 'package:material_ui/material_ui.dart';

import '../../domain/models/parking_models.dart';
import '../../services/parking_cloud_service.dart';

class ReportSignDraft {
  const ReportSignDraft({
    required this.lat,
    required this.lng,
    this.street = '',
    this.altura = '',
    this.lado = '',
    this.barrio = '',
  });

  final double lat;
  final double lng;
  final String street;
  final String altura;
  final String lado;
  final String barrio;
}

class ReportSignSubmission {
  const ReportSignSubmission({
    required this.lat,
    required this.lng,
    required this.street,
    required this.altura,
    required this.lado,
    required this.barrio,
    required this.category,
    required this.schedule,
    required this.note,
  });

  final double lat;
  final double lng;
  final String street;
  final String altura;
  final String lado;
  final String barrio;
  final SignReportCategory category;
  final SignReportSchedule schedule;
  final String note;
}

/// Bottom sheet to create a community SignReport mirroring Web `ReportModal.tsx`.
class ReportSignSheet extends StatefulWidget {
  const ReportSignSheet({
    super.key,
    required this.draft,
    required this.onSubmit,
  });

  final ReportSignDraft draft;
  final Future<String?> Function(ReportSignSubmission submission) onSubmit;

  @override
  State<ReportSignSheet> createState() => _ReportSignSheetState();
}

class _ReportSignSheetState extends State<ReportSignSheet> {
  late final TextEditingController _streetCtrl;
  late final TextEditingController _alturaCtrl;
  late final TextEditingController _barrioCtrl;
  late final TextEditingController _noteCtrl;

  SignReportCategory _category = SignReportCategory.noParking;
  SignReportSchedule _schedule = SignReportSchedule.always24h;
  late String _lado;
  bool _submitting = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _streetCtrl = TextEditingController(text: widget.draft.street);
    _alturaCtrl = TextEditingController(text: widget.draft.altura);
    _barrioCtrl = TextEditingController(text: widget.draft.barrio);
    _noteCtrl = TextEditingController();
    _lado =
        (widget.draft.lado == 'I' || widget.draft.lado == 'D') ? widget.draft.lado : '';
  }

  @override
  void dispose() {
    _streetCtrl.dispose();
    _alturaCtrl.dispose();
    _barrioCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  static String _scheduleLabel(SignReportSchedule s) {
    switch (s) {
      case SignReportSchedule.always24h:
        return '24 horas';
      case SignReportSchedule.weekdays7to21:
        return 'Hábiles 7–21 h';
      case SignReportSchedule.metered:
        return 'Medido (8–20 / Sáb 8–13)';
      case SignReportSchedule.other:
        return 'Otro horario';
    }
  }

  Future<void> _handleSubmit() async {
    if (_submitting) return;
    final street = _streetCtrl.text.trim();
    if (street.isEmpty) {
      setState(() => _errorText = 'Indicá al menos el nombre de la calle.');
      return;
    }
    if (!isWithinCabaFirestoreBounds(widget.draft.lat, widget.draft.lng)) {
      setState(
        () => _errorText = 'El punto elegido está fuera del límite de CABA.',
      );
      return;
    }

    setState(() {
      _submitting = true;
      _errorText = null;
    });

    try {
      final err = await widget.onSubmit(
        ReportSignSubmission(
          lat: widget.draft.lat,
          lng: widget.draft.lng,
          street: street,
          altura: _alturaCtrl.text.trim(),
          lado: _lado,
          barrio: _barrioCtrl.text.trim(),
          category: _category,
          schedule: _schedule,
          note: _noteCtrl.text.trim(),
        ),
      );
      if (!mounted) return;
      if (err == null) {
        Navigator.of(context).pop(true);
      } else {
        setState(() => _errorText = err);
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 10),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.outlineVariant,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Row(
                children: [
                  const Icon(Icons.flag_rounded, color: Color(0xFFE11D48)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Reportar cartel o novedad',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          'Visible para toda la comunidad · ${widget.draft.lat.toStringAsFixed(5)}, ${widget.draft.lng.toStringAsFixed(5)}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 20),
                    onPressed: _submitting
                        ? null
                        : () => Navigator.of(context).pop(false),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<SignReportCategory>(
                key: const ValueKey('report-category-field'),
                initialValue: _category,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Tipo de señal / novedad',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: [
                  for (final cat in SignReportCategory.values)
                    DropdownMenuItem(
                      value: cat,
                      child: Text(cat.label, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: _submitting
                    ? null
                    : (v) {
                        if (v != null) setState(() => _category = v);
                      },
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: TextField(
                      key: const ValueKey('report-street-field'),
                      controller: _streetCtrl,
                      maxLength: 120,
                      decoration: const InputDecoration(
                        labelText: 'Calle *',
                        hintText: 'Ej: Agüero',
                        border: OutlineInputBorder(),
                        isDense: true,
                        counterText: '',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      key: const ValueKey('report-altura-field'),
                      controller: _alturaCtrl,
                      maxLength: 40,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Altura',
                        hintText: '1600',
                        border: OutlineInputBorder(),
                        isDense: true,
                        counterText: '',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _lado,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Mano / Vereda',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: const [
                        DropdownMenuItem(value: '', child: Text('Sin especificar')),
                        DropdownMenuItem(value: 'I', child: Text('Izquierda')),
                        DropdownMenuItem(value: 'D', child: Text('Derecha')),
                      ],
                      onChanged: _submitting
                          ? null
                          : (v) => setState(() => _lado = v ?? ''),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _barrioCtrl,
                      maxLength: 60,
                      decoration: const InputDecoration(
                        labelText: 'Barrio',
                        hintText: 'Palermo',
                        border: OutlineInputBorder(),
                        isDense: true,
                        counterText: '',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<SignReportSchedule>(
                initialValue: _schedule,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Horario',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: [
                  for (final s in SignReportSchedule.values)
                    DropdownMenuItem(
                      value: s,
                      child: Text(_scheduleLabel(s)),
                    ),
                ],
                onChanged: _submitting
                    ? null
                    : (v) {
                        if (v != null) setState(() => _schedule = v);
                      },
              ),
              const SizedBox(height: 10),
              TextField(
                key: const ValueKey('report-note-field'),
                controller: _noteCtrl,
                maxLength: 280,
                maxLines: 3,
                minLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Detalle breve (opcional)',
                  hintText: 'Ej: Cartel nuevo en poste a mitad de cuadra, frente al 2542.',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              if (_errorText != null) ...[
                const SizedBox(height: 6),
                Text(
                  _errorText!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: _submitting
                        ? null
                        : () => Navigator.of(context).pop(false),
                    child: const Text('Cancelar'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    key: const ValueKey('report-submit-btn'),
                    onPressed: _submitting ? null : _handleSubmit,
                    icon: _submitting
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.send_rounded, size: 16),
                    label: Text(
                      _submitting ? 'Publicando…' : 'Publicar reporte',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
