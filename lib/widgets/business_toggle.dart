import 'package:flutter/material.dart';
import '../theme.dart';

/// The one All / Retail / Wholesale switch used on every admin screen.
/// Leave [all] null on screens that show one business at a time.
class BusinessToggle<T> extends StatelessWidget {
  final T value;
  final T? all;
  final T retail;
  final T wholesale;
  final ValueChanged<T> onChanged;

  const BusinessToggle({
    super.key,
    required this.value,
    required this.retail,
    required this.wholesale,
    required this.onChanged,
    this.all,
  });

  @override
  Widget build(BuildContext context) {
    final options = <(T, String, IconData)>[
      if (all != null) (all as T, 'All', Icons.apps_rounded),
      (retail, 'Retail', Icons.storefront_rounded),
      (wholesale, 'Wholesale', Icons.local_shipping_rounded),
    ];
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          for (final (v, label, icon) in options)
            Expanded(child: _segment(v, label, icon)),
        ],
      ),
    );
  }

  Widget _segment(T v, String label, IconData icon) {
    final active = v == value;
    final color = active ? Colors.white : AppColors.textSecondary;
    return Semantics(
      button: true,
      selected: active,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onChanged(v),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          height: 40,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          decoration: BoxDecoration(
            color: active ? AppColors.primary : Colors.transparent,
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              children: [
                Icon(icon, size: 16, color: color),
                const SizedBox(width: 6),
                Text(label,
                    style: TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w700, color: color)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
