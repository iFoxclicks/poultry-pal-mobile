    import 'package:flutter/material.dart';
import '../theme.dart';
import 'common.dart';

/// Dropdown-looking field that opens a searchable list (bottom sheet).
/// Use it for long lists such as customers and suppliers.
/// [addLabel] adds a pinned action row (e.g. "+ Add new customer") that
/// reports [addValue] through [onChanged].
class SearchPickerField extends StatelessWidget {
  final String? label;
  final String hint;
  final String? value;
  final List<String> options;
  final ValueChanged<String> onChanged;
  final String? addLabel;
  final String addValue;

  const SearchPickerField({
    super.key,
    this.label,
    this.hint = 'Select',
    required this.value,
    required this.options,
    required this.onChanged,
    this.addLabel,
    this.addValue = '__new__',
  });

  Future<void> _open(BuildContext context) async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => _PickerSheet(
        title: label ?? hint,
        options: options,
        selected: value,
        addLabel: addLabel,
        addValue: addValue,
      ),
    );
    if (picked != null) onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    final has = value != null && value!.isNotEmpty;
    return InkWell(
      borderRadius: BorderRadius.circular(AppRadius.md),
      onTap: () => _open(context),
      child: InputDecorator(
        isEmpty: !has,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          suffixIcon: const Icon(Icons.arrow_drop_down_rounded),
        ),
        child: has
            ? Text(value!, overflow: TextOverflow.ellipsis)
            : const SizedBox.shrink(),
      ),
    );
  }
}

class _PickerSheet extends StatefulWidget {
  final String title;
  final List<String> options;
  final String? selected;
  final String? addLabel;
  final String addValue;
  const _PickerSheet({
    required this.title,
    required this.options,
    required this.selected,
    required this.addLabel,
    required this.addValue,
  });

  @override
  State<_PickerSheet> createState() => _PickerSheetState();
}

class _PickerSheetState extends State<_PickerSheet> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final q = _q.trim().toLowerCase();
    final list = widget.options
        .where((o) => q.isEmpty || o.toLowerCase().contains(q))
        .toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.75,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: SearchField(
              hint: 'Search ${widget.title.toLowerCase()}…',
              onChanged: (v) => setState(() => _q = v),
            ),
          ),
          if (widget.addLabel != null)
            ListTile(
              leading: const Icon(Icons.add_rounded, color: AppColors.primary),
              title: Text(widget.addLabel!,
                  style: const TextStyle(
                      color: AppColors.primary, fontWeight: FontWeight.w700)),
              onTap: () => Navigator.pop(context, widget.addValue),
            ),
          Expanded(
            child: list.isEmpty
                ? const Center(
                    child: Text('No matches',
                        style: TextStyle(color: AppColors.textMuted)))
                : ListView.builder(
                    itemCount: list.length,
                    itemBuilder: (_, i) {
                      final o = list[i];
                      final sel = o == widget.selected;
                      return ListTile(
                        title: Text(o,
                            style: TextStyle(
                                fontWeight: sel ? FontWeight.w800 : FontWeight.w500)),
                        trailing: sel
                            ? const Icon(Icons.check_rounded,
                                size: 18, color: AppColors.primary)
                            : null,
                        onTap: () => Navigator.pop(context, o),
                      );
                    },
                  ),
          ),
        ]),
      ),
    );
  }
}