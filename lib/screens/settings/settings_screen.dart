import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config.dart';
import '../../models/models.dart';
import '../../services/auth_provider.dart';
import '../../services/push_notification_service.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import '../auth/login_screen.dart';

/// Small account screen: who is logged in, push-notification status,
/// app info and log out. Opened from the gear icon in the dashboard header.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  // Keep in sync with `version:` in pubspec.yaml.
  static const _appVersion = '1.0.0';

  AuthorizationStatus? _pushStatus;
  bool _pushLoading = true;
  bool _enabling = false;

  @override
  void initState() {
    super.initState();
    _loadPushStatus();
  }

  Future<void> _loadPushStatus() async {
    try {
      final s = await FirebaseMessaging.instance.getNotificationSettings();
      if (mounted) setState(() => _pushStatus = s.authorizationStatus);
    } catch (_) {
      if (mounted) setState(() => _pushStatus = null);
    } finally {
      if (mounted) setState(() => _pushLoading = false);
    }
  }

  Future<void> _enablePush() async {
    setState(() => _enabling = true);
    try {
      await PushNotificationService.initAndRegister();
    } catch (_) {}
    if (mounted) setState(() => _enabling = false);
    await _loadPushStatus();
  }

  String _roleLabel(String role) {
    switch (role) {
      case 'admin':
        return 'Admin';
      case 'retail_cashier':
        return 'Retail Cashier';
      case 'wholesale_accountant':
        return 'Wholesale Accountant';
      default:
        return role;
    }
  }

  Future<void> _confirmLogout() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Log out'),
        content: const Text('Do you want to log out of this device?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Log out'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    final auth = context.read<AuthProvider>();
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
    unawaited(auth.logout().catchError((_) {}));
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          if (user != null) _profileCard(user),
          const SizedBox(height: 20),
          _sectionLabel('Notifications'),
          _notificationsCard(),
          const SizedBox(height: 20),
          _sectionLabel('About'),
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                _infoRow(Icons.info_outline_rounded, 'App', AppConfig.appName),
                const Divider(height: 1, color: AppColors.border),
                _infoRow(Icons.tag_rounded, 'Version', _appVersion),
              ],
            ),
          ),
          const SizedBox(height: 28),
          OutlinedButton.icon(
            onPressed: _confirmLogout,
            icon: const Icon(Icons.logout_rounded, size: 18),
            label: const Text('Log out'),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.danger,
              side: const BorderSide(color: AppColors.danger),
              minimumSize: const Size.fromHeight(48),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionLabel(String text) => Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 8),
        child: Text(text.toUpperCase(), style: AppText.sectionLabel),
      );

  Widget _profileCard(AppUser user) {
    final initial = (user.name.isNotEmpty ? user.name : user.username);
    return AppCard(
      child: Row(
        children: [
          Container(
            width: 56,
            height: 56,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: AppColors.primaryLight,
              shape: BoxShape.circle,
            ),
            child: Text(
              initial.isNotEmpty ? initial[0].toUpperCase() : '?',
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: AppColors.primary,
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  user.name.isNotEmpty ? user.name : user.username,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(
                  '@${user.username}',
                  style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted),
                ),
                if ((user.phone ?? '').isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    user.phone!,
                    style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted),
                  ),
                ],
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppColors.primaryLight,
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                  ),
                  child: Text(
                    _roleLabel(user.role),
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _notificationsCard() {
    final s = _pushStatus;
    final on = s == AuthorizationStatus.authorized ||
        s == AuthorizationStatus.provisional;

    String title;
    String? hint;
    Color color;
    IconData icon;

    if (_pushLoading) {
      title = 'Checking…';
      color = AppColors.textMuted;
      icon = Icons.notifications_none_rounded;
    } else if (on) {
      title = 'Push notifications are on';
      hint = 'You will get low-stock and due alerts on this device.';
      color = AppColors.primary;
      icon = Icons.notifications_active_rounded;
    } else if (s == AuthorizationStatus.denied) {
      title = 'Push notifications are blocked';
      hint = 'Turn them on from your phone\'s app settings.';
      color = AppColors.danger;
      icon = Icons.notifications_off_rounded;
    } else {
      title = 'Push notifications are off';
      hint = 'Turn them on to get low-stock and due alerts.';
      color = AppColors.textMuted;
      icon = Icons.notifications_none_rounded;
    }

    return AppCard(
      child: Row(
        children: [
          Icon(icon, color: color, size: 26),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                if (hint != null) ...[
                  const SizedBox(height: 2),
                  Text(hint,
                      style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
                ],
              ],
            ),
          ),
          if (!_pushLoading && !on && s != AuthorizationStatus.denied)
            FilledButton(
              onPressed: _enabling ? null : _enablePush,
              child: _enabling
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Text('Turn on'),
            ),
        ],
      ),
    );
  }

  Widget _infoRow(IconData icon, String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Icon(icon, size: 18, color: AppColors.textMuted),
            const SizedBox(width: 12),
            Text(label, style: const TextStyle(fontSize: 13.5)),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.right,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      );
}