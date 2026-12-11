import '../../utils/table_excel.dart';
import 'package:flutter/material.dart';
import '../../services/api_client.dart';

class StockMovementScreen extends StatelessWidget {
  const StockMovementScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Stock Movement')),
      body: FutureBuilder(
        future: ApiClient.get('/stock?movement=1'),
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text('${snap.error}'));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final rows = (snap.data as Map)['rows'] as List;
          if (rows.isEmpty) return const Center(child: Text('No stock movement'));
          return withExcel(
            ListView.separated(
            itemCount: rows.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (_, i) {
              final r = rows[i] as Map;
              final isIn = r['type'] == 'Purchase';
              String t(String k) => '${r[k] ?? ''}';
              return ListTile(
                title: Text([t('type'), t('item'), t('party')].where((x) => x.isNotEmpty).join(' · ')),
                subtitle: Text('${t('date')} · Bill ${t('ref')}'),
                trailing: Text(
                  '${isIn ? '+' : '−'}${r['birds'] ?? 0} birds\n${isIn ? '+' : '−'}${r['kg'] ?? 0} kg',
                  textAlign: TextAlign.right,
                  style: TextStyle(color: isIn ? Colors.green : Colors.red),
                ),
              );
            },
          ),
            () => exportExcel('Stock Movement', const ['Date','Party','Type','Item','Bill No','Birds','Kg'],
                [for (final r in rows) [r['date'], r['party'], r['type'], r['item'], r['ref'], r['birds'], r['kg']]], totals: const <int>{}),
          );
        },
      ),
    );
  }
}
