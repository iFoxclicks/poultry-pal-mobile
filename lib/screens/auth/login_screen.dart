import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../config.dart';
import '../../services/auth_provider.dart';
import '../../services/api_client.dart';
import '../../services/push_notification_service.dart';
import '../../theme.dart';
import '../../widgets/login_animated_background.dart';
import '../attendance/self_attendance_screen.dart';
import '../dashboard/dashboard_screen.dart';
import '../driver/driver_home_screen.dart';
import '../orders/customer_home_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _usernameCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  // Customer first-time sign-up (name + new password) instead of sign in.
  bool _signup = false;
  String _role = 'admin';
  bool _loading = false;
  String? _error;
  bool _obscure = true;

  static const _roles = [
    {'value': 'admin', 'label': 'Admin', 'icon': Icons.shield_outlined},
    {'value': 'retail_cashier', 'label': 'Retail Cashier', 'icon': Icons.point_of_sale_outlined},
    {'value': 'wholesale_accountant', 'label': 'Wholesale Accountant', 'icon': Icons.receipt_long_outlined},
    {'value': 'customer', 'label': 'Customer', 'icon': Icons.person_outline},
    {'value': 'employee', 'label': 'Employee', 'icon': Icons.badge_outlined},
  ];

  Future<void> _login() async {
    final signup = _signup && _role == 'customer';
    if (signup) {
      if (_usernameCtrl.text.trim().isEmpty) {
        return setState(() => _error = 'Enter your name');
      }
      if (_passwordCtrl.text.length < 4) {
        return setState(() => _error = 'Choose a password with at least 4 characters');
      }
      if (_passwordCtrl.text != _confirmCtrl.text) {
        return setState(() => _error = 'Passwords do not match');
      }
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      if (signup) {
        await context.read<AuthProvider>().signupCustomer(
              _usernameCtrl.text.trim(),
              _passwordCtrl.text,
            );
      } else {
        await context.read<AuthProvider>().login(
              _usernameCtrl.text.trim(),
              _passwordCtrl.text,
              _role,
            );
      }
      // Fire-and-forget push registration; don't block navigation on it.
      // Employees only use selfie attendance, so skip the notification prompt for them.
      if (!(context.read<AuthProvider>().user?.isEmployee ?? false)) {
        PushNotificationService.initAndRegister();
      }

      if (mounted) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => (context.read<AuthProvider>().user?.isCustomer ?? false)
                ? const CustomerHomeScreen()
                : (context.read<AuthProvider>().user?.isEmployee ?? false)
                    ? ((context.read<AuthProvider>().user?.isDriver ?? false)
                        ? const DriverHomeScreen()
                        : const SelfAttendanceScreen())
                    : const DashboardScreen(),
          ),
        );
      }
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } catch (e) {
      setState(() => _error = 'Something went wrong. Please try again.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          const Positioned.fill(child: LoginAnimatedBackground()),
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
                child: Column(
                  // Required: SingleChildScrollView gives its child unbounded
                  // height along the scroll axis so the child can size itself
                  // naturally. A Column defaults to mainAxisSize.max, which
                  // means "fill all available height" — under an unbounded
                  // parent that's a contradiction, and Flutter throws exactly
                  // "BoxConstraints forces an infinite height" for it. This
                  // was firing on every layout pass of the login screen
                  // (including during route transition animations), which is
                  // what was flooding the console and compounding the freeze
                  // on logout. mainAxisSize.min makes the Column size itself
                  // to its children instead, which is what MainAxisAlignment
                  // .center further down was already assuming.
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 76,
                      height: 76,
                      decoration: BoxDecoration(
                        color: AppColors.primary,
                        borderRadius: BorderRadius.circular(AppRadius.lg),
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.primary.withValues(alpha: 0.30),
                            blurRadius: 20,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      ),
                      child: const Icon(Icons.storefront_rounded, color: Colors.white, size: 36),
                    ),
                    const SizedBox(height: 18),
                    const Text(
                      'Jegadeesh Poultry',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.4,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      (_signup && _role == 'customer') ? 'Create your customer account' : 'Sign in to continue',
                      style: const TextStyle(color: AppColors.textMuted, fontSize: 13.5),
                    ),
                    const SizedBox(height: 28),
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(AppRadius.lg),
                        border: Border.all(color: AppColors.border),
                        boxShadow: AppShadow.raised,
                      ),
                      padding: const EdgeInsets.all(22),
                      child: Column(
                        children: [
                          // ── Username & Password first ──────────────────────
                          TextField(
                            controller: _usernameCtrl,
                            textInputAction: TextInputAction.next,
                            decoration: InputDecoration(
                              labelText: (_signup && _role == 'customer')
                                  ? 'Your name (as given to the shop)'
                                  : 'Username',
                              prefixIcon: const Icon(Icons.person_outline),
                            ),
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            controller: _passwordCtrl,
                            obscureText: _obscure,
                            textInputAction: (_signup && _role == 'customer')
                                ? TextInputAction.next
                                : TextInputAction.done,
                            onSubmitted: (_) =>
                                (_loading || (_signup && _role == 'customer')) ? null : _login(),
                            decoration: InputDecoration(
                              labelText: (_signup && _role == 'customer') ? 'Create password' : 'Password',
                              prefixIcon: const Icon(Icons.lock_outline),
                              suffixIcon: IconButton(
                                icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                                onPressed: () => setState(() => _obscure = !_obscure),
                              ),
                            ),
                          ),
                          if (_signup && _role == 'customer') ...[
                            const SizedBox(height: 14),
                            TextField(
                              controller: _confirmCtrl,
                              obscureText: _obscure,
                              textInputAction: TextInputAction.done,
                              onSubmitted: (_) => _loading ? null : _login(),
                              decoration: const InputDecoration(
                                labelText: 'Confirm password',
                                prefixIcon: Icon(Icons.lock_outline),
                              ),
                            ),
                          ],
                          if (_error != null) ...[
                            const SizedBox(height: 12),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              decoration: BoxDecoration(
                                color: AppColors.dangerLight,
                                borderRadius: BorderRadius.circular(AppRadius.sm),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.error_outline, size: 16, color: AppColors.danger),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      _error!,
                                      style: const TextStyle(color: AppColors.danger, fontSize: 12.5),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: 20),
                          // ── Role selector at the bottom ─────────────────────
                          const Align(
                            alignment: Alignment.centerLeft,
                            child: Padding(
                              padding: EdgeInsets.only(bottom: 8, left: 2),
                              child: Text(
                                'SIGN IN AS',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textMuted,
                                  letterSpacing: 0.6,
                                ),
                              ),
                            ),
                          ),
                          LayoutBuilder(
                            builder: (context, c) {
                              final half = (c.maxWidth - 8) / 2;
                              return Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: List.generate(_roles.length, (i) {
                                  final r = _roles[i];
                                  final selected = _role == r['value'];
                                  // Odd one out (last tile) spans the full row.
                                  final isLastOdd = i == _roles.length - 1 && _roles.length.isOdd;
                                  return SizedBox(
                                    width: isLastOdd ? c.maxWidth : half,
                                    child: Material(
                                      color: Colors.transparent,
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(AppRadius.md),
                                        onTap: () => setState(() => _role = r['value'] as String),
                                        child: AnimatedContainer(
                                          duration: const Duration(milliseconds: 150),
                                          constraints: const BoxConstraints(minHeight: 54),
                                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                          decoration: BoxDecoration(
                                            color: selected ? AppColors.primaryLight : AppColors.bgPage,
                                            borderRadius: BorderRadius.circular(AppRadius.md),
                                            border: Border.all(
                                              color: selected ? AppColors.primary : AppColors.border,
                                              width: selected ? 1.4 : 1,
                                            ),
                                          ),
                                        child: Row(
                                          children: [
                                            Icon(
                                              r['icon'] as IconData,
                                              size: 18,
                                              color: selected ? AppColors.primaryDark : AppColors.textMuted,
                                            ),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: Text(
                                                r['label'] as String,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 12.5,
                                                  height: 1.2,
                                                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                                                  color: selected ? AppColors.primaryDark : AppColors.textSecondary,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                                }),
                              );
                            },
                          ),
                          const SizedBox(height: 18),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton(
                              onPressed: _loading ? null : _login,
                              child: _loading
                                  ? const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                    )
                                  : Text((_signup && _role == 'customer') ? 'Create Account' : 'Sign In'),
                            ),
                          ),
                          if (_role == 'customer')
                            TextButton(
                              onPressed: _loading
                                  ? null
                                  : () => setState(() {
                                        _signup = !_signup;
                                        _error = null;
                                        _passwordCtrl.clear();
                                        _confirmCtrl.clear();
                                      }),
                              child: Text(_signup
                                  ? 'Already have an account? Sign in'
                                  : 'First time? Create account'),
                            ),
                          TextButton(
                            onPressed: () => launchUrl(Uri.parse(AppConfig.privacyPolicyUrl),
                                mode: LaunchMode.externalApplication),
                            child: const Text('Privacy Policy', style: TextStyle(fontSize: 12)),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _usernameCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }
}