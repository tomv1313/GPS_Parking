import 'package:material_ui/material_ui.dart';

import '../../core/i18n/parking_strings.dart';
import '../../services/parking_cloud_service.dart';

/// Bottom sheet for optional Google Account 1-tap browser login
/// (`baquiaparking://auth?code=...`), manual 6-character code fallback,
/// cloud session/community sync controls, and sign-out — localized in ES/EN/PT.
class AccountCloudSheet extends StatefulWidget {
  const AccountCloudSheet({
    super.key,
    required this.session,
    required this.offlineMode,
    required this.onStartGoogleLogin,
    required this.onSubmitManualCode,
    required this.onSyncSessions,
    required this.onRefreshCommunity,
    required this.onSignOut,
    this.reasonMessage,
    this.onOpenPrivacyPolicy,
    this.onOpenTerms,
    this.lang = AppLang.es,
  });

  final ParkingAuthSession? session;
  final bool offlineMode;
  final String? reasonMessage;
  final Future<void> Function() onStartGoogleLogin;
  final Future<String?> Function(String code) onSubmitManualCode;
  final Future<void> Function() onSyncSessions;
  final Future<void> Function() onRefreshCommunity;
  final Future<void> Function() onSignOut;
  final VoidCallback? onOpenPrivacyPolicy;
  final VoidCallback? onOpenTerms;
  final AppLang lang;

  @override
  State<AccountCloudSheet> createState() => _AccountCloudSheetState();
}

class _AccountCloudSheetState extends State<AccountCloudSheet> {
  final TextEditingController _codeController = TextEditingController();
  bool _showManualCode = false;
  bool _busy = false;
  String? _errorText;

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _handleLaunchLogin() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _errorText = null;
    });
    try {
      await widget.onStartGoogleLogin();
      if (mounted) {
        setState(() => _showManualCode = true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handleManualSubmit(ParkingStrings tr) async {
    if (_busy) return;
    final raw = _codeController.text.trim();
    if (raw.isEmpty) {
      setState(() => _errorText = tr.s('pasteCodeError'));
      return;
    }
    setState(() {
      _busy = true;
      _errorText = null;
    });
    try {
      final err = await widget.onSubmitManualCode(raw);
      if (!mounted) return;
      if (err == null) {
        Navigator.of(context).pop();
      } else {
        setState(() => _errorText = err);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tr = ParkingStrings(widget.lang);
    final session = widget.session;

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
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.outlineVariant,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Row(
                children: [
                  Icon(
                    session != null
                        ? Icons.cloud_done_rounded
                        : Icons.account_circle_outlined,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          session != null
                              ? tr.s('accountConnectedTitle')
                              : tr.s('accountOptionalTitle'),
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          session != null
                              ? tr.s('accountConnectedSub')
                              : tr.s('accountOptionalSub'),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 20),
                    tooltip: tr.s('close'),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              if (widget.reasonMessage != null &&
                  widget.reasonMessage!.isNotEmpty &&
                  session == null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer.withValues(
                      alpha: 0.45,
                    ),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    widget.reasonMessage!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              if (session == null) ...[
                Text(
                  tr.s('accountBenefitsBullets'),
                  style: theme.textTheme.bodySmall?.copyWith(height: 1.45),
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  key: const ValueKey('google-1tap-login-btn'),
                  onPressed: (widget.offlineMode || _busy)
                      ? null
                      : _handleLaunchLogin,
                  icon: _busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.login_rounded, size: 18),
                  label: Text(
                    widget.offlineMode
                        ? tr.s('disableOfflineToSignIn')
                        : tr.s('googleSignIn1Tap'),
                  ),
                ),
                const SizedBox(height: 8),
                TextButton(
                  key: const ValueKey('toggle-manual-code-btn'),
                  onPressed: () =>
                      setState(() => _showManualCode = !_showManualCode),
                  child: Text(
                    _showManualCode
                        ? tr.s('hideManualCode')
                        : tr.s('enterManualCodePrompt'),
                  ),
                ),
                if (_showManualCode) ...[
                  const SizedBox(height: 6),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: TextField(
                          key: const ValueKey('manual-auth-code-input'),
                          controller: _codeController,
                          textCapitalization: TextCapitalization.characters,
                          maxLength: 6,
                          decoration: InputDecoration(
                            labelText: tr.s('backupCodeLabel'),
                            hintText: 'EJ: 4K9M2X',
                            border: const OutlineInputBorder(),
                            isDense: true,
                            counterText: '',
                            errorText: _errorText,
                          ),
                          onSubmitted: (_) => _handleManualSubmit(tr),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.tonal(
                        key: const ValueKey('manual-auth-code-submit'),
                        onPressed:
                            _busy ? null : () => _handleManualSubmit(tr),
                        child: Text(tr.s('linkBtn')),
                      ),
                    ],
                  ),
                ] else if (_errorText != null) ...[
                  Text(
                    _errorText!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ],
              ] else ...[
                Card(
                  margin: EdgeInsets.zero,
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: theme.colorScheme.primaryContainer,
                      child: Text(
                        session.bestDisplayName.isNotEmpty
                            ? session.bestDisplayName[0].toUpperCase()
                            : 'B',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: theme.colorScheme.onPrimaryContainer,
                        ),
                      ),
                    ),
                    title: Text(
                      session.bestDisplayName,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      session.email != null && session.email!.isNotEmpty
                          ? '${session.email!} · ${tr.s('publicAliasLabel', {'alias': session.safePublicAuthorName})}'
                          : tr.s('publicAliasLabel', {
                              'alias': session.safePublicAuthorName,
                            }),
                      style: theme.textTheme.labelSmall,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.tonalIcon(
                      key: const ValueKey('cloud-sync-sessions-btn'),
                      onPressed: (widget.offlineMode || _busy)
                          ? null
                          : () async {
                              setState(() => _busy = true);
                              try {
                                await widget.onSyncSessions();
                              } finally {
                                if (mounted) setState(() => _busy = false);
                              }
                            },
                      icon: const Icon(Icons.sync_rounded, size: 16),
                      label: Text(tr.s('syncMyCarBtn')),
                    ),
                    OutlinedButton.icon(
                      key: const ValueKey('cloud-refresh-community-btn'),
                      onPressed: (widget.offlineMode || _busy)
                          ? null
                          : () async {
                              setState(() => _busy = true);
                              try {
                                await widget.onRefreshCommunity();
                              } finally {
                                if (mounted) setState(() => _busy = false);
                              }
                            },
                      icon: const Icon(Icons.people_alt_outlined, size: 16),
                      label: Text(tr.s('refreshCommunityBtn')),
                    ),
                    OutlinedButton.icon(
                      key: const ValueKey('cloud-sign-out-btn'),
                      onPressed: _busy
                          ? null
                          : () async {
                              setState(() => _busy = true);
                              try {
                                await widget.onSignOut();
                                if (context.mounted) {
                                  Navigator.of(context).pop();
                                }
                              } finally {
                                if (mounted) setState(() => _busy = false);
                              }
                            },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: theme.colorScheme.error,
                      ),
                      icon: const Icon(Icons.logout_rounded, size: 16),
                      label: Text(tr.s('signOut')),
                    ),
                  ],
                ),
              ],
              if (widget.onOpenPrivacyPolicy != null ||
                  widget.onOpenTerms != null) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    if (widget.onOpenPrivacyPolicy != null)
                      TextButton.icon(
                        key: const ValueKey('account-privacy-btn'),
                        onPressed: widget.onOpenPrivacyPolicy,
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                        ),
                        icon: const Icon(Icons.privacy_tip_outlined, size: 15),
                        label: Text(tr.s('privacyPolicyBtn')),
                      ),
                    if (widget.onOpenTerms != null)
                      TextButton.icon(
                        key: const ValueKey('account-terms-btn'),
                        onPressed: widget.onOpenTerms,
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                        ),
                        icon: const Icon(Icons.gavel_rounded, size: 15),
                        label: Text(tr.s('termsBtn')),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
