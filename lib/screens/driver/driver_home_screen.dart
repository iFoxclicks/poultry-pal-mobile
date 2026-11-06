import 'package:flutter/material.dart';
import 'driver_dashboard_screen.dart';
import '../../widgets/offline_sync_banner.dart';
import 'driver_cash_screen.dart';
import 'driver_expense_screen.dart';
import 'driver_purchase_screen.dart';
import 'driver_sale_screen.dart';

/// Home for employees whose designation is "Driver": a Dashboard (selfie
/// attendance + today's sales with mortality entry), a Purchase tab to report what was loaded at the farm, and a
/// Sales tab to report wholesale deliveries to customers, and a separate
/// Expenses tab to report trip expenses (diesel, toll ...) to the accountant.
class DriverHomeScreen extends StatefulWidget {
  const DriverHomeScreen({super.key});

  @override
  State<DriverHomeScreen> createState() => _DriverHomeScreenState();
}

class _DriverHomeScreenState extends State<DriverHomeScreen> {
  int _index = 0;
  final _dashRefresh = ValueNotifier<int>(0);

  @override
  void dispose() {
    _dashRefresh.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(children: [
        const OfflineSyncBanner(),
        Expanded(
          child: IndexedStack(
        index: _index,
        children: [
          DriverDashboardScreen(refresh: _dashRefresh),
          const DriverPurchaseScreen(),
          const DriverSaleScreen(),
          const DriverExpenseScreen(),
          const DriverCashScreen(),
        ],
          ),
        ),
      ]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) {
          // Coming back to the Dashboard: reload so new sales / mortality show up.
          if (i == 0 && _index != 0) _dashRefresh.value++;
          setState(() => _index = i);
        },
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.dashboard_outlined),
              selectedIcon: Icon(Icons.dashboard_rounded),
              label: 'Dashboard'),
          NavigationDestination(
              icon: Icon(Icons.local_shipping_outlined),
              selectedIcon: Icon(Icons.local_shipping_rounded),
              label: 'Purchase'),
          NavigationDestination(
              icon: Icon(Icons.storefront_outlined),
              selectedIcon: Icon(Icons.storefront_rounded),
              label: 'Sales'),
          NavigationDestination(
              icon: Icon(Icons.local_gas_station_outlined),
              selectedIcon: Icon(Icons.local_gas_station_rounded),
              label: 'Expenses'),
          NavigationDestination(
              icon: Icon(Icons.payments_outlined),
              selectedIcon: Icon(Icons.payments_rounded),
              label: 'Cash'),
        ],
      ),
    );
  }
}