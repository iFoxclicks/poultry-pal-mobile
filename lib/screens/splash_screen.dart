import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/auth_provider.dart';
import '../services/push_notification_service.dart';
import '../theme.dart';
import 'auth/login_screen.dart';
import 'attendance/self_attendance_screen.dart';
import 'dashboard/dashboard_screen.dart';
import 'driver/driver_home_screen.dart';
import 'orders/customer_home_screen.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  Future<void> _check() async {
    final auth = context.read<AuthProvider>();
    await auth.restoreSession();
    if (!mounted) return;

    // Register this device for push on every launch with a saved session
    // (not only right after a fresh login), so token rotation is picked up.
    // Employees only use selfie attendance, so don't prompt them for notifications.
    if (auth.isLoggedIn && !(auth.user?.isEmployee ?? false)) {
      PushNotificationService.initAndRegister();
    }

    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) =>
            !auth.isLoggedIn
                ? const LoginScreen()
                : (auth.user?.isCustomer ?? false)
                    ? const CustomerHomeScreen()
                    : (auth.user?.isEmployee ?? false)
                        ? ((auth.user?.isDriver ?? false)
                            ? const DriverHomeScreen()
                            : const SelfAttendanceScreen())
                        : const DashboardScreen(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.primary,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(AppRadius.lg),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.15),
                    blurRadius: 24,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: const Icon(Icons.storefront_rounded, color: AppColors.primary, size: 42),
            ),
            const SizedBox(height: 20),
            const Text(
              'Jegadeesh Poultry',
              style: TextStyle(
                color: Colors.white,
                fontSize: 22,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.2,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Management ERP',
              style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 13),
            ),
            const SizedBox(height: 36),
            const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.4),
            ),
          ],
        ),
      ),
    );
  }
}