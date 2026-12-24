import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../models/models.dart';
import '../../services/api_client.dart';
import '../../services/auth_provider.dart';
import '../../services/data_services.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import '../auth/login_screen.dart';
import 'cashier_orders_screen.dart' show orderStatusStyle;

// ── helpers ───────────────────────────────────────────────────────
String _fmtKg(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

String _itemTitle(OrderItem i) =>
    '${i.itemName != null ? '${i.itemName} · ' : ''}${i.birdType}${i.size != null ? ' ${i.size}' : ''}';

/// Quantity line for an item: birds / kg / boxes, whichever were entered.
String _itemQty(OrderItem i) => i.qtyText;

/// "SKIN · 5 kg" for retail, "40 birds · 60 kg · 2 box" for wholesale.
String _itemDetail(OrderItem i) =>
    [if (i.cut.isNotEmpty) i.cut, _itemQty(i)].where((s) => s.isNotEmpty).join(' · ');

bool _isActive(String s) => s == 'pending' || s == 'accepted' || s == 'ready';

String _count(int n, String word) => '$n $word${n == 1 ? '' : 's'}';

String _greeting() {
  final h = DateTime.now().hour;
  if (h < 12) return 'Good morning';
  if (h < 17) return 'Good afternoon';
  return 'Good evening';
}

/// One grid layout shared by the real cards and the loading skeleton.
/// Fixed card height so cards stay compact on phones and on wide screens.
const _birdGridDelegate = SliverGridDelegateWithMaxCrossAxisExtent(
  maxCrossAxisExtent: 240,
  mainAxisExtent: 196,
  mainAxisSpacing: 12,
  crossAxisSpacing: 12,
);

// ══════════════════════════════════════════════════════════════════
// Bird icon (chicken PNG, tinted with `color`)
// ══════════════════════════════════════════════════════════════════
class _BirdIcon extends StatelessWidget {
  final double size;
  final Color color;
  const _BirdIcon({required this.size, required this.color});

  @override
  Widget build(BuildContext context) => Image.asset(
        'assets/icons/chicken.png',
        width: size,
        height: size,
        color: color,
        colorBlendMode: BlendMode.srcIn,
        cacheWidth: (size * 3).round(),
      );
}

/// Staff-uploaded photo of a bird type, or null when none was set.
Uint8List? _decodeBirdPhoto(String? b64) {
  if (b64 == null || b64.isEmpty) return null;
  try {
    return base64Decode(b64);
  } catch (_) {
    return null;
  }
}

// ══════════════════════════════════════════════════════════════════
// UX memory — remembers last size/cut per bird and recent items
// so repeat orders take fewer taps.
// ══════════════════════════════════════════════════════════════════
class _Prefs {
  static final Map<String, ({String? size, String? cut})> last = {};
  static final List<OrderItem> recent = [];
  static const maxRecent = 8;

  static void rememberLast(String bird, {String? size, String? cut}) {
    last[bird] = (size: size, cut: cut);
  }

  static void rememberRecent(List<OrderItem> items) {
    for (final it in items.reversed) {
      recent.removeWhere((r) =>
          r.birdType == it.birdType && r.size == it.size && r.cut == it.cut);
      recent.insert(0, it);
    }
    while (recent.length > maxRecent) {
      recent.removeLast();
    }
  }
}

// ══════════════════════════════════════════════════════════════════
// HOME
// ══════════════════════════════════════════════════════════════════
class CustomerHomeScreen extends StatefulWidget {
  const CustomerHomeScreen({super.key});
  @override
  State<CustomerHomeScreen> createState() => _CustomerHomeScreenState();
}

class _CustomerHomeScreenState extends State<CustomerHomeScreen> {
  OrderOptions? _options;
  String? _optionsError;
  bool _loadingOptions = true;

  final List<OrderItem> _cart = [];
  final _noteCtrl = TextEditingController();
  final _searchCtrl = TextEditingController();
  final _searchFocus = FocusNode();
  String _query = '';

  int _activeCount = 0;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _loadOptions();
    _refreshActiveCount();
    _searchCtrl.addListener(() {
      final q = _searchCtrl.text.trim();
      if (q != _query) setState(() => _query = q);
    });
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  Future<void> _loadOptions() async {
    setState(() {
      _loadingOptions = true;
      _optionsError = null;
    });
    try {
      final o = await OrderService.getOptions();
      if (mounted) setState(() => _options = o);
    } catch (_) {
      if (mounted) setState(() => _optionsError = 'Could not load menu');
    } finally {
      if (mounted) setState(() => _loadingOptions = false);
    }
  }

  Future<void> _refreshActiveCount() async {
    try {
      final list = await OrderService.getOrders();
      final n = list.where((o) => _isActive(o.status)).length;
      if (mounted) setState(() => _activeCount = n);
    } catch (_) {/* silent */}
  }

  Future<void> _logout() async {
    final ok = await _confirm(
      title: 'Log out?',
      message: 'You can sign back in anytime.',
      confirmLabel: 'Log out',
      destructive: true,
    );
    if (ok != true || !mounted) return;
    final nav = Navigator.of(context);
    await context.read<AuthProvider>().logout();
    nav.pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (_) => false,
    );
  }

  Future<bool?> _confirm({
    required String title,
    required String message,
    required String confirmLabel,
    bool destructive = false,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: destructive
                ? TextButton.styleFrom(foregroundColor: AppColors.danger)
                : null,
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
  }

  // ── cart ops ───────────────────────────────────────────────────
  void _addToCart(OrderItem item) {
    HapticFeedback.mediumImpact();
    if (mounted) setState(() => _cart.add(item));
    _snack(
      'Added · ${_itemTitle(item)} · ${_itemQty(item)}',
      icon: Icons.check_circle_rounded,
    );
  }

  void _removeAt(int index) {
    final removed = _cart[index];
    HapticFeedback.lightImpact();
    setState(() => _cart.removeAt(index));
    _snack(
      'Removed ${_itemTitle(removed)}',
      actionLabel: 'Undo',
      onAction: () => setState(() => _cart.insert(index, removed)),
    );
  }

  void _clearCart() {
    if (_cart.isEmpty) return;
    final backup = List.of(_cart);
    final backupNote = _noteCtrl.text;
    HapticFeedback.mediumImpact();
    setState(() {
      _cart.clear();
      _noteCtrl.clear();
    });
    _snack(
      'Cart cleared',
      actionLabel: 'Undo',
      onAction: () => setState(() {
        _cart.addAll(backup);
        _noteCtrl.text = backupNote;
      }),
    );
  }

  void _snack(
    String message, {
    IconData? icon,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    final s = ScaffoldMessenger.of(context);
    s.hideCurrentSnackBar();
    s.showSnackBar(
      SnackBar(
        content: Row(
          children: [
            if (icon != null) ...[
              Icon(icon, size: 18, color: Colors.white),
              const SizedBox(width: 10),
            ],
            Expanded(child: Text(message)),
          ],
        ),
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        action: actionLabel != null
            ? SnackBarAction(label: actionLabel, onPressed: onAction ?? () {})
            : null,
      ),
    );
  }

  // ── flow ───────────────────────────────────────────────────────
  Future<void> _pickBird(BirdTypeOption b) async {
    final o = _options;
    if (o == null) return;
    HapticFeedback.selectionClick();
    // Centered dialog (not a bottom sheet) so it opens in the middle of the screen.
    final item = await showDialog<OrderItem>(
      context: context,
      barrierDismissible: true,
      builder: (_) => Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        child: _BirdConfigSheet(bird: b, options: o),
      ),
    );
    if (item != null && mounted) _addToCart(item);
  }

  Future<void> _quickReorder(OrderItem template) async {
    HapticFeedback.mediumImpact();
    setState(() => _cart.add(OrderItem(
          itemName: template.itemName,
          birdType: template.birdType,
          size: template.size,
          cut: template.cut,
          birds: template.birds,
          kg: template.kg,
          boxes: template.boxes,
        )));
    _snack(
      'Added again · ${_itemTitle(template)}',
      icon: Icons.replay_rounded,
    );
  }

  Future<void> _checkout() async {
    if (_cart.isEmpty || _submitting) return;
    FocusScope.of(context).unfocus();
    setState(() => _submitting = true);
    HapticFeedback.mediumImpact();

    try {
      final placed = List.of(_cart);
      final res = await OrderService.placeOrder(
        placed,
        note: _noteCtrl.text.trim(),
      );
      final no = res.orderNo;
      if (!mounted) return;

      if (res.queued) {
        // No internet: the order is kept on the phone and placed automatically later.
        HapticFeedback.heavyImpact();
        setState(() {
          _cart.clear();
          _noteCtrl.clear();
        });
        _snack('No internet: order saved as a draft. It will be placed automatically.',
            icon: Icons.cloud_off_rounded);
        return;
      }

      _Prefs.rememberRecent(placed);
      HapticFeedback.heavyImpact();
      setState(() {
        _cart.clear();
        _noteCtrl.clear();
      });

      _snack('Order $no placed', icon: Icons.celebration_rounded);

      await _refreshActiveCount();
      if (mounted) {
        _openOrders();
      }
    } on ApiException catch (e) {
      if (mounted) _snack(e.message, icon: Icons.error_outline_rounded);
    } catch (_) {
      if (mounted) {
        _snack('Could not place order. Try again.',
            icon: Icons.error_outline_rounded);
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _openOrders() {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const _MyOrdersScreen()))
        .then((_) => _refreshActiveCount());
  }

  // ── filter ─────────────────────────────────────────────────────
  List<BirdTypeOption> get _filtered {
    final all = _options?.birdTypes ?? const <BirdTypeOption>[];
    if (_query.isEmpty) return all;
    final q = _query.toLowerCase();
    return all.where((b) {
      if (b.name.toLowerCase().contains(q)) return true;
      return b.sizes.any((s) => s.toLowerCase().contains(q));
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    final name = (user?.name ?? '').trim();
    final first = name.isEmpty ? '' : name.split(' ').first;
    final initial = first.isEmpty ? '?' : first.substring(0, 1).toUpperCase();

    final hasCart = _cart.isNotEmpty;
    final totalKg = _cart.fold<double>(0, (s, i) => s + i.kg);
    final totalBirds = _cart.fold<int>(0, (s, i) => s + i.birds);

    return Scaffold(
      backgroundColor: AppColors.bgPage,
      body: RefreshIndicator(
        onRefresh: () async {
          await _loadOptions();
          await _refreshActiveCount();
        },
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          keyboardDismissBehavior:
              ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            _HomeHeader(
              initial: initial,
              firstName: first,
              activeCount: _activeCount,
              onLogout: _logout,
              onOpenOrders: _openOrders,
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                child: _SearchField(
                  controller: _searchCtrl,
                  focusNode: _searchFocus,
                  onClear: () {
                    _searchCtrl.clear();
                    _searchFocus.unfocus();
                  },
                ),
              ),
            ),
            if (_activeCount > 0)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: _ActiveOrdersBanner(
                    count: _activeCount,
                    onTap: _openOrders,
                  ),
                ),
              ),
            if (_query.isEmpty && _Prefs.recent.isNotEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(top: 20),
                  child: _RecentStrip(
                    items: _Prefs.recent,
                    onReorder: _quickReorder,
                  ),
                ),
              ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 22, 16, 0),
                child: _SectionHeader(
                  title: 'Pick a bird',
                  subtitle: (_options?.isWholesale ?? false)
                      ? 'Tap a card to choose size, birds, weight and boxes'
                      : 'Tap a card to choose size, cut and weight',
                  trailing: (_options == null || _loadingOptions)
                      ? null
                      : Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: AppColors.primaryLight,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            _query.isEmpty
                                ? _count(_filtered.length, 'type')
                                : '${_filtered.length} found',
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.primaryDark,
                            ),
                          ),
                        ),
                ),
              ),
            ),
            _buildGrid(),
            if (hasCart)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 22, 16, 0),
                  child: _CartSection(
                    items: _cart,
                    noteCtrl: _noteCtrl,
                    onRemove: _removeAt,
                    onClear: _clearCart,
                  ),
                ),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 140)),
          ],
        ),
      ),
      bottomNavigationBar: hasCart
          ? _CheckoutBar(
              count: _cart.length,
              totalKg: totalKg,
              totalBirds: totalBirds,
              submitting: _submitting,
              onCheckout: _checkout,
            )
          : null,
    );
  }

  Widget _buildGrid() {
    if (_loadingOptions) return const _GridSkeleton();

    if (_optionsError != null) {
      return SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const Icon(Icons.cloud_off_rounded,
                  size: 44, color: AppColors.textMuted),
              const SizedBox(height: 10),
              Text(_optionsError!,
                  style: const TextStyle(color: AppColors.textSecondary)),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _loadOptions,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    final list = _filtered;
    if (list.isEmpty) {
      return SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 50, horizontal: 24),
          child: Column(
            children: [
              const Icon(Icons.search_off_rounded,
                  size: 44, color: AppColors.textMuted),
              const SizedBox(height: 10),
              Text(
                _query.isEmpty
                    ? 'Nothing available right now'
                    : 'No match for “$_query”',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                _query.isEmpty
                    ? 'Please check back a little later.'
                    : 'Try another bird type or size.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 12.5, color: AppColors.textMuted),
              ),
            ],
          ),
        ),
      );
    }

    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      sliver: SliverGrid(
        gridDelegate: _birdGridDelegate,
        delegate: SliverChildBuilderDelegate(
          (_, i) => _BirdCard(
            bird: list[i],
            index: i,
            onTap: () => _pickBird(list[i]),
          ),
          childCount: list.length,
        ),
      ),
    );
  }
}

// ── Header ────────────────────────────────────────────────────────
class _HomeHeader extends StatelessWidget {
  final String initial;
  final String firstName;
  final int activeCount;
  final VoidCallback onLogout;
  final VoidCallback onOpenOrders;
  const _HomeHeader({
    required this.initial,
    required this.firstName,
    required this.activeCount,
    required this.onLogout,
    required this.onOpenOrders,
  });

  @override
  Widget build(BuildContext context) {
    return SliverAppBar(
      pinned: false,
      floating: true,
      backgroundColor: AppColors.bgPage,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      toolbarHeight: 78,
      titleSpacing: 16,
      automaticallyImplyLeading: false,
      title: Row(
        children: [
          Semantics(
            label: 'Your avatar',
            child: Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [AppColors.primary, AppColors.primaryDark],
                ),
                shape: BoxShape.circle,
              ),
              child: Text(
                initial,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  firstName.isEmpty ? 'Welcome' : '${_greeting()}, $firstName',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 1),
                const Text(
                  'What would you like to order today?',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                ),
              ],
            ),
          ),
          _IconBadgeButton(
            icon: Icons.receipt_long_outlined,
            badge: activeCount,
            tooltip: 'My orders',
            onTap: onOpenOrders,
          ),
          _IconBadgeButton(
            icon: Icons.logout_rounded,
            tooltip: 'Log out',
            onTap: onLogout,
          ),
          const SizedBox(width: 4),
        ],
      ),
    );
  }
}

class _IconBadgeButton extends StatelessWidget {
  final IconData icon;
  final int badge;
  final VoidCallback onTap;
  final String tooltip;
  const _IconBadgeButton({
    required this.icon,
    required this.onTap,
    required this.tooltip,
    this.badge = 0,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(left: 8),
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        border: Border.all(color: AppColors.border),
      ),
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          IconButton(
            tooltip: tooltip,
            padding: EdgeInsets.zero,
            icon: Icon(icon, size: 20, color: AppColors.textPrimary),
            onPressed: onTap,
          ),
          if (badge > 0)
            Positioned(
              right: -2,
              top: -3,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                constraints: const BoxConstraints(minWidth: 16),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.danger,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.white, width: 1.5),
                ),
                child: Text(
                  badge > 9 ? '9+' : '$badge',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ── Search field ──────────────────────────────────────────────────
class _SearchField extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final VoidCallback onClear;
  const _SearchField({
    required this.controller,
    required this.focusNode,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final hasText = controller.text.isNotEmpty;
    OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          borderSide: BorderSide(color: c, width: w),
        );
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: TextField(
        controller: controller,
        focusNode: focusNode,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: 'Search bird types or sizes…',
          hintStyle: const TextStyle(fontSize: 14, color: AppColors.textMuted),
          prefixIcon:
              const Icon(Icons.search_rounded, color: AppColors.textMuted),
          suffixIcon: hasText
              ? IconButton(
                  tooltip: 'Clear',
                  icon: const Icon(Icons.close_rounded, size: 20),
                  onPressed: onClear,
                )
              : null,
          filled: true,
          fillColor: Colors.white,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          border: border(Colors.transparent),
          enabledBorder: border(Colors.transparent),
          focusedBorder: border(AppColors.primary, 1.4),
        ),
      ),
    );
  }
}

// ── Section header ────────────────────────────────────────────────
class _SectionHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? trailing;
  const _SectionHeader({required this.title, this.subtitle, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle!,
                  style: const TextStyle(
                      fontSize: 12.5, color: AppColors.textMuted),
                ),
              ],
            ],
          ),
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
}

// ── Active orders banner ──────────────────────────────────────────
class _ActiveOrdersBanner extends StatelessWidget {
  final int count;
  final VoidCallback onTap;
  const _ActiveOrdersBanner({required this.count, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.primaryDark,
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.15),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.local_fire_department_rounded,
                    color: Colors.white),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${_count(count, 'order')} in progress',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    const Text(
                      'Tap to track',
                      style: TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.arrow_forward_rounded,
                  color: Colors.white, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Recent strip (quick reorder) ──────────────────────────────────
class _RecentStrip extends StatelessWidget {
  final List<OrderItem> items;
  final ValueChanged<OrderItem> onReorder;
  const _RecentStrip({required this.items, required this.onReorder});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: _SectionHeader(
            title: 'Order again',
            subtitle: 'One tap to add the same thing',
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 92,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: items.length,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (_, i) {
              final it = items[i];
              return _RecentCard(item: it, onTap: () => onReorder(it));
            },
          ),
        ),
      ],
    );
  }
}

class _RecentCard extends StatelessWidget {
  final OrderItem item;
  final VoidCallback onTap;
  const _RecentCard({required this.item, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: Container(
          width: 172,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _itemTitle(item),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const Icon(Icons.replay_rounded,
                      size: 16, color: AppColors.primary),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                _itemDetail(item),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontSize: 11.5, color: AppColors.textMuted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Bird card ─────────────────────────────────────────────────────
class _BirdCard extends StatelessWidget {
  final BirdTypeOption bird;
  final int index;
  final VoidCallback onTap;
  const _BirdCard({
    required this.bird,
    required this.index,
    required this.onTap,
  });

  // (soft background, strong accent) pairs
  static const _tones = [
    (Color(0xFFE8F0FE), Color(0xFF2F62C9)),
    (Color(0xFFFCE8E6), Color(0xFFC5443B)),
    (Color(0xFFE6F4EA), Color(0xFF2E7D32)),
    (Color(0xFFFEF3D0), Color(0xFFB07A00)),
    (Color(0xFFF3E8FD), Color(0xFF7143B8)),
    (Color(0xFFE0F7FA), Color(0xFF00838F)),
  ];

  Widget _miniChip(String text, Color accent) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.75),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            color: accent,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final tone = _tones[index % _tones.length];
    final bg = tone.$1;
    final accent = tone.$2;

    final photo = _decodeBirdPhoto(bird.image);
    final sizes = bird.sizes;
    final shown = sizes.take(2).toList();
    final more = sizes.length - shown.length;

    return Semantics(
      button: true,
      label:
          '${bird.name}. ${sizes.isEmpty ? 'Standard size' : '${sizes.length} sizes'}. Tap to customise.',
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadius.lg),
              border: Border.all(color: accent.withOpacity(0.14)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (photo != null)
                  SizedBox(
                    height: 84,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Image.memory(
                              photo,
                              fit: BoxFit.cover,
                              gaplessPlayback: true,
                              errorBuilder: (_, __, ___) => Container(
                                color: Colors.white,
                                alignment: Alignment.center,
                                child: _BirdIcon(size: 28, color: accent),
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          top: 6,
                          right: 6,
                          child: Container(
                            width: 28,
                            height: 28,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                                color: accent, shape: BoxShape.circle),
                            child: const Icon(Icons.add_rounded,
                                size: 18, color: Colors.white),
                          ),
                        ),
                      ],
                    ),
                  )
                else
                Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        boxShadow: [
                          BoxShadow(
                            color: accent.withOpacity(0.12),
                            blurRadius: 8,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: _BirdIcon(size: 24, color: accent),
                    ),
                    const Spacer(),
                    Container(
                      width: 28,
                      height: 28,
                      alignment: Alignment.center,
                      decoration:
                          BoxDecoration(color: accent, shape: BoxShape.circle),
                      child: const Icon(Icons.add_rounded,
                          size: 18, color: Colors.white),
                    ),
                  ],
                ),
                const Spacer(),
                Text(
                  bird.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14.5,
                    height: 1.2,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 7),
                Wrap(
                  spacing: 5,
                  runSpacing: 4,
                  children: [
                    if (sizes.isEmpty)
                      _miniChip('Standard', accent)
                    else ...[
                      for (final sz in shown) _miniChip(sz, accent),
                      if (more > 0) _miniChip('+$more', accent),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── Grid skeleton ─────────────────────────────────────────────────
class _GridSkeleton extends StatelessWidget {
  const _GridSkeleton();

  @override
  Widget build(BuildContext context) {
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      sliver: SliverGrid(
        gridDelegate: _birdGridDelegate,
        delegate: SliverChildBuilderDelegate(
          (_, __) => const _ShimmerCard(),
          childCount: 4,
        ),
      ),
    );
  }
}

class _ShimmerCard extends StatefulWidget {
  const _ShimmerCard();
  @override
  State<_ShimmerCard> createState() => _ShimmerCardState();
}

class _ShimmerCardState extends State<_ShimmerCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) {
        final t = 0.35 + 0.35 * _c.value;
        return Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: AppColors.border),
          ),
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: AppColors.border.withOpacity(t),
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              const Spacer(),
              Container(
                height: 14,
                width: 100,
                decoration: BoxDecoration(
                  color: AppColors.border.withOpacity(t),
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              const SizedBox(height: 8),
              Container(
                height: 10,
                width: 60,
                decoration: BoxDecoration(
                  color: AppColors.border.withOpacity(t * 0.8),
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

// ── Cart section (swipe-to-remove + undo) ─────────────────────────
class _CartSection extends StatelessWidget {
  final List<OrderItem> items;
  final TextEditingController noteCtrl;
  final ValueChanged<int> onRemove;
  final VoidCallback onClear;
  const _CartSection({
    required this.items,
    required this.noteCtrl,
    required this.onRemove,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeader(
          title: 'Your cart',
          subtitle: _count(items.length, 'item'),
          trailing: TextButton.icon(
            onPressed: onClear,
            icon: const Icon(Icons.delete_outline_rounded, size: 18),
            label: const Text('Clear'),
            style: TextButton.styleFrom(
                foregroundColor: AppColors.textMuted),
          ),
        ),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: AppColors.border),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.md),
            child: Column(
              children: [
                for (var i = 0; i < items.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  Dismissible(
                    key: ValueKey('cart-$i-${items[i].birdType}-${items[i].cut}'),
                    direction: DismissDirection.endToStart,
                    background: Container(
                      alignment: Alignment.centerRight,
                      padding: const EdgeInsets.only(right: 20),
                      color: AppColors.danger.withOpacity(0.1),
                      child: const Icon(Icons.delete_outline_rounded,
                          color: AppColors.danger),
                    ),
                    onDismissed: (_) => onRemove(i),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
                      child: Row(
                        children: [
                          // Bird icon (green tint)
                          Container(
                            width: 38,
                            height: 38,
                            alignment: Alignment.center,
                            decoration: const BoxDecoration(
                              color: AppColors.primaryLight,
                              shape: BoxShape.circle,
                            ),
                            child: const _BirdIcon(
                              size: 22,
                              color: Colors.green,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _itemTitle(items[i]),
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  _itemDetail(items[i]),
                                  style: const TextStyle(
                                      fontSize: 12,
                                      color: AppColors.textMuted),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () => onRemove(i),
                            tooltip: 'Remove',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.close_rounded, size: 18),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  child: TextField(
                    controller: noteCtrl,
                    maxLength: 500,
                    minLines: 1,
                    maxLines: 3,
                    textCapitalization: TextCapitalization.sentences,
                    textInputAction: TextInputAction.newline,
                    decoration: const InputDecoration(
                      hintText: 'Note for the shop (optional)',
                      prefixIcon: Icon(Icons.edit_note_rounded),
                      counterText: '',
                      isDense: true,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        const Row(
          children: [
            Icon(Icons.swipe_left_rounded, size: 14, color: AppColors.textMuted),
            SizedBox(width: 6),
            Text(
              'Swipe an item to remove it',
              style: TextStyle(fontSize: 11.5, color: AppColors.textMuted),
            ),
          ],
        ),
      ],
    );
  }
}

// ── Bottom checkout bar ───────────────────────────────────────────
class _CheckoutBar extends StatelessWidget {
  final int count;
  final double totalKg;
  final int totalBirds;
  final bool submitting;
  final VoidCallback onCheckout;
  const _CheckoutBar({
    required this.count,
    required this.totalKg,
    this.totalBirds = 0,
    required this.submitting,
    required this.onCheckout,
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        decoration: BoxDecoration(
          color: Colors.white,
          border: const Border(top: BorderSide(color: AppColors.border)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.06),
              blurRadius: 14,
              offset: const Offset(0, -3),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.primaryLight,
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _count(count, 'item'),
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: AppColors.primaryDark,
                    ),
                  ),
                  Text(
                    totalBirds > 0
                        ? (totalKg > 0
                            ? '$totalBirds birds · ${_fmtKg(totalKg)} kg'
                            : '$totalBirds birds')
                        : '${_fmtKg(totalKg)} kg',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primaryDark,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: SizedBox(
                height: 50,
                child: FilledButton.icon(
                  onPressed: submitting ? null : onCheckout,
                  icon: submitting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.check_circle_outline_rounded),
                  label: Text(submitting ? 'Placing…' : 'Place order'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════════
// BIRD CONFIG SHEET
// ══════════════════════════════════════════════════════════════════
class _BirdConfigSheet extends StatefulWidget {
  final BirdTypeOption bird;
  final OrderOptions options;
  const _BirdConfigSheet({required this.bird, required this.options});

  @override
  State<_BirdConfigSheet> createState() => _BirdConfigSheetState();
}

class _BirdConfigSheetState extends State<_BirdConfigSheet> {
  String? _size;
  String? _cut;
  final _nameCtrl = TextEditingController();
  final _kgCtrl = TextEditingController();
  final _birdsCtrl = TextEditingController();
  final _boxesCtrl = TextEditingController();
  String? _error;

  // Wholesale customers order live birds: no cut, but birds / kg / boxes.
  bool get _wholesale => widget.options.isWholesale;

  @override
  void initState() {
    super.initState();
    final last = _Prefs.last[widget.bird.name];

    if (widget.bird.sizes.length == 1) {
      _size = widget.bird.sizes.first;
    } else if (last != null && widget.bird.sizes.contains(last.size)) {
      _size = last.size;
    }

    if (last != null && widget.options.cuts.contains(last.cut)) {
      _cut = last.cut;
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _kgCtrl.dispose();
    _birdsCtrl.dispose();
    _boxesCtrl.dispose();
    super.dispose();
  }

  double get _kg => double.tryParse(_kgCtrl.text.trim()) ?? 0;
  int get _birds => int.tryParse(_birdsCtrl.text.trim()) ?? 0;
  int get _boxes => int.tryParse(_boxesCtrl.text.trim()) ?? 0;

  void _setKg(double v) {
    final clamped = v < 0 ? 0.0 : v;
    HapticFeedback.selectionClick();
    if (mounted) setState(() {
      _kgCtrl.text = clamped == 0 ? '' : _fmtKg(clamped);
      _kgCtrl.selection =
          TextSelection.collapsed(offset: _kgCtrl.text.length);
      _error = null;
    });
  }

  void _submit() {
    if (widget.bird.sizes.isNotEmpty && _size == null) {
      HapticFeedback.heavyImpact();
      return setState(() => _error = 'Choose a size');
    }
    if (_wholesale) {
      if (_birds <= 0 && _kg <= 0) {
        HapticFeedback.heavyImpact();
        return setState(() => _error = 'Enter the number of birds or the weight in kg');
      }
    } else {
      if (_cut == null) {
        HapticFeedback.heavyImpact();
        return setState(() => _error = 'Choose a cut');
      }
      if (_kg <= 0) {
        HapticFeedback.heavyImpact();
        return setState(() => _error = 'Enter the weight in kg');
      }
    }
    final name = _nameCtrl.text.trim();
    _Prefs.rememberLast(widget.bird.name, size: _size, cut: _cut);
    Navigator.pop(
      context,
      OrderItem(
        itemName: name.isEmpty ? null : name,
        birdType: widget.bird.name,
        // "Standard" = the un-sized stock item; the order carries no size.
        size: _size == 'Standard' ? null : _size,
        cut: _wholesale ? '' : _cut!,
        birds: _wholesale ? _birds : 0,
        kg: _kg,
        boxes: _wholesale ? _boxes : 0,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.bird;

    var step = b.sizes.isNotEmpty ? 1 : 0;
    final cutStep = _wholesale ? 0 : ++step;
    final nameStep = ++step;
    final weightStep = ++step;

    return Container(
      decoration: BoxDecoration(
        color: AppColors.bgPage,
        borderRadius: BorderRadius.circular(24),
      ),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 10),
            // ── Header ───────────────────────────────────────────
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 12, 0),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: AppColors.primaryLight,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: _decodeBirdPhoto(b.image) != null
                        ? Image.memory(_decodeBirdPhoto(b.image)!,
                            width: 44, height: 44, fit: BoxFit.cover)
                        : const _BirdIcon(
                            size: 26,
                            color: Colors.green,
                          ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          b.name,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          b.sizes.isEmpty
                              ? 'Standard size'
                              : '${b.sizes.length} size${b.sizes.length == 1 ? '' : 's'}',
                          style: const TextStyle(
                              fontSize: 12, color: AppColors.textMuted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            const Divider(height: 1),
            const SizedBox(height: 16),

            // ── 1. Size ──────────────────────────────────────────
            if (b.sizes.isNotEmpty)
              _SheetSection(
                step: 1,
                title: 'Size',
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final s in b.sizes)
                      _Chip(
                        label: s,
                        selected: _size == s,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() {
                            _size = s;
                            _error = null;
                          });
                        },
                      ),
                  ],
                ),
              ),

            // ── 2. Cut (retail only) ─────────────────────────────
            if (!_wholesale)
              _SheetSection(
                step: cutStep,
                title: 'Cut',
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final c in widget.options.cuts)
                      _Chip(
                        label: c,
                        selected: _cut == c,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() {
                            _cut = c;
                            _error = null;
                          });
                        },
                      ),
                  ],
                ),
              ),

            // ── 3. Item name ─────────────────────────────────────
            _SheetSection(
              step: nameStep,
              title: 'Item name',
              subtitle: _wholesale
                  ? 'Optional — the shop sees this name with your order'
                  : 'Optional — the shop sees this name when cutting your order',
              child: TextField(
                controller: _nameCtrl,
                maxLength: 100,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.next,
                style: const TextStyle(fontSize: 14.5),
                decoration: InputDecoration(
                  hintText: 'e.g. Sunday roast, Wedding order',
                  prefixIcon: const Icon(Icons.edit_note_rounded),
                  counterText: '',
                  filled: true,
                  fillColor: Colors.white,
                  contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14, vertical: 14),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    borderSide: const BorderSide(color: AppColors.border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    borderSide: const BorderSide(color: AppColors.border),
                  ),
                ),
              ),
            ),

            // ── 4. Weight ────────────────────────────────────────
            _SheetSection(
              step: weightStep,
              title: _wholesale ? 'Quantity' : 'Weight',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_wholesale) ...[
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _birdsCtrl,
                            keyboardType: TextInputType.number,
                            textInputAction: TextInputAction.next,
                            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                            onChanged: (_) => setState(() => _error = null),
                            decoration: const InputDecoration(
                              labelText: 'No. of birds',
                              hintText: '0',
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: _boxesCtrl,
                            keyboardType: TextInputType.number,
                            textInputAction: TextInputAction.next,
                            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                            onChanged: (_) => setState(() => _error = null),
                            decoration: const InputDecoration(
                              labelText: 'No. of box',
                              hintText: '0',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                  ],
                  Row(
                    children: [
                      _RoundBtn(
                        icon: Icons.remove_rounded,
                        onTap: () => _setKg(_kg - 0.5),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _kgCtrl,
                          textAlign: TextAlign.center,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          textInputAction: TextInputAction.done,
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(
                                RegExp(r'[0-9.]')),
                          ],
                          onChanged: (_) =>
                              setState(() => _error = null),
                          onSubmitted: (_) => _submit(),
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                          ),
                          decoration: const InputDecoration(
                            hintText: '0',
                            suffixText: 'kg',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      _RoundBtn(
                        icon: Icons.add_rounded,
                        onTap: () => _setKg(_kg + 0.5),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            if (_error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Row(
                  children: [
                    const Icon(Icons.error_outline_rounded,
                        size: 16, color: AppColors.danger),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _error!,
                        style: const TextStyle(
                            color: AppColors.danger, fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),

            // ── Submit ───────────────────────────────────────────
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
              child: SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton.icon(
                  onPressed: _submit,
                  icon: const Icon(Icons.add_shopping_cart_rounded),
                  label: const Text('Add to cart'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SheetSection extends StatelessWidget {
  final int step;
  final String title;
  final String? subtitle;
  final Widget child;
  const _SheetSection({
    required this.step,
    required this.title,
    required this.child,
    this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 20,
                height: 20,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: AppColors.primaryLight,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  '$step',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primaryDark,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                title.toUpperCase(),
                style: const TextStyle(
                  fontSize: 11,
                  letterSpacing: 0.6,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textMuted,
                ),
              ),
            ],
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.only(left: 28),
              child: Text(
                subtitle!,
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppColors.textMuted,
                ),
              ),
            ),
          ],
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _Chip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? AppColors.primary : Colors.white,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            padding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: selected ? AppColors.primary : AppColors.border,
                width: 1.5,
              ),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: selected ? Colors.white : AppColors.textPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RoundBtn extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  const _RoundBtn({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.primaryLight,
      shape: const CircleBorder(),
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: SizedBox(
          width: 48,
          height: 48,
          child: Icon(icon, color: AppColors.primaryDark),
        ),
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════════
// MY ORDERS SCREEN
// ══════════════════════════════════════════════════════════════════
enum _OrdersFilter { active, past, all }

class _MyOrdersScreen extends StatefulWidget {
  const _MyOrdersScreen();
  @override
  State<_MyOrdersScreen> createState() => _MyOrdersScreenState();
}

class _MyOrdersScreenState extends State<_MyOrdersScreen> {
  final TextEditingController _searchCtrl = TextEditingController();

  List<CustomerOrder> _orders = [];
  bool _loading = true;
  String? _error;

  // Status Filter
  _OrdersFilter _filter = _OrdersFilter.active;

  // Date Filter
  String? _dateFilter; // ISO string yyyy-MM-dd

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_orders.isEmpty) setState(() => _loading = true);
    try {
      final list = await OrderService.getOrders();
      if (!mounted) return;
      setState(() {
        _orders = list;
        _error = null;
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not load orders');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _cancel(CustomerOrder o) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancel this order?'),
        content: Text('${o.orderNo} will be cancelled.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep it'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
            child: const Text('Cancel order'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await OrderService.setStatus(o.id, 'cancelled');
      HapticFeedback.mediumImpact();
      await _load();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not cancel order')),
        );
      }
    }
  }

  // ── Date Helpers ────────────────────────────────────────────────
  static String _iso(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static String _display(String isoDay) {
    final d = DateTime.tryParse(isoDay);
    if (d == null) return isoDay;
    return DateFormat('dd-MM-yyyy').format(d);
  }

  String get _today => _iso(DateTime.now());

  void _shiftDate(int days) {
    final base = _dateFilter != null ? DateTime.tryParse(_dateFilter!) : DateTime.now();
    final next = DateTime(base!.year, base.month, base.day + days);
    if (next.isAfter(DateTime.now())) return;
    setState(() {
      _dateFilter = _iso(next);
    });
  }

  Future<void> _pickDate() async {
    final initial = _dateFilter != null ? DateTime.tryParse(_dateFilter!) : DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (picked == null) return;
    if (mounted) setState(() {
      _dateFilter = _iso(picked);
    });
  }

  // ── Filtering ───────────────────────────────────────────────────
  void _clearFilters() {
    _searchCtrl.clear();
    setState(() {
      _filter = _OrdersFilter.active;
      _dateFilter = null;
    });
  }

  bool get _hasFilters =>
      _searchCtrl.text.trim().isNotEmpty ||
      _filter != _OrdersFilter.active ||
      _dateFilter != null;

  String _haystack(CustomerOrder o) => [
        o.orderNo,
        o.note ?? '',
        o.staffNote ?? '',
        ...o.items.map((i) => '${i.itemName ?? ''} ${i.birdType} ${i.size ?? ''} ${i.cut}'),
      ].join(' ').toLowerCase();

  List<CustomerOrder> get _shownOrders {
    final q = _searchCtrl.text.trim().toLowerCase();
    return _orders.where((o) {
      // 1. Status Tab filter
      bool matchesTab = false;
      switch (_filter) {
        case _OrdersFilter.active:
          matchesTab = _isActive(o.status);
          break;
        case _OrdersFilter.past:
          matchesTab = !_isActive(o.status);
          break;
        case _OrdersFilter.all:
          matchesTab = true;
          break;
      }
      if (!matchesTab) return false;

      // 2. Date filter
      if (_dateFilter != null) {
        if (o.createdAt == null) return false;
        if (_iso(o.createdAt!) != _dateFilter) return false;
      }

      // 3. Search filter
      if (q.isEmpty) return true;
      return _haystack(o).contains(q);
    }).toList();
  }

  double _sumKg(Iterable<CustomerOrder> list) =>
      list.fold<double>(0, (s, o) => s + o.totalKg);

  // ── Build ───────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final shown = _shownOrders;

    return Scaffold(
      backgroundColor: AppColors.bgPage,
      appBar: AppBar(
        title: const Text('My orders'),
        backgroundColor: AppColors.bgPage,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      body: Column(
        children: [
          // ── Search Bar ──────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: TextField(
              controller: _searchCtrl,
              textInputAction: TextInputAction.search,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: 'Search order no or item…',
                isDense: true,
                filled: true,
                fillColor: Colors.white,
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                prefixIcon: const Icon(Icons.search, size: 20),
                suffixIcon: _searchCtrl.text.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() {});
                        },
                      ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  borderSide: const BorderSide(color: AppColors.border),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  borderSide: const BorderSide(color: AppColors.border),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  borderSide: const BorderSide(color: AppColors.primary, width: 1.4),
                ),
              ),
            ),
          ),

          // ── Date Row ────────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: _dateRow(),
          ),

          // ── Segmented Tabs (Active, Past, All) ──────────────────
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: _SegmentedTabs(
              value: _filter,
              onChanged: (f) {
                HapticFeedback.selectionClick();
                setState(() => _filter = f);
              },
            ),
          ),

          // ── Result Count & Clear Filters ────────────────────────
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Showing ${shown.length} order${shown.length == 1 ? '' : 's'}'
                    ' • ${_fmtKg(_sumKg(shown))} kg',
                    style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
                  ),
                ),
                if (_hasFilters)
                  TextButton.icon(
                    onPressed: _clearFilters,
                    icon: const Icon(Icons.close_rounded, size: 16),
                    label: const Text('Clear all'),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.danger,
                      minimumSize: const Size(0, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                  ),
              ],
            ),
          ),

          // ── Orders List ─────────────────────────────────────────
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : (_error != null && _orders.isEmpty)
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(_error!, style: const TextStyle(color: AppColors.textSecondary)),
                            const SizedBox(height: 8),
                            OutlinedButton.icon(
                              onPressed: _load,
                              icon: const Icon(Icons.refresh_rounded),
                              label: const Text('Retry'),
                            ),
                          ],
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: _load,
                        child: shown.isEmpty
                            ? ListView(
                                physics: const AlwaysScrollableScrollPhysics(),
                                children: [
                                  const SizedBox(height: 80),
                                  EmptyState(
                                    icon: _orders.isEmpty
                                        ? Icons.receipt_long_outlined
                                        : Icons.search_off_rounded,
                                    message: _orders.isEmpty
                                        ? 'No orders here'
                                        : 'No matching orders',
                                    hint: _orders.isEmpty
                                        ? 'Orders you place will appear here.'
                                        : 'Try a different search, date or tab filter.',
                                  ),
                                ],
                              )
                            : ListView.separated(
                                physics: const AlwaysScrollableScrollPhysics(),
                                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                                itemCount: shown.length,
                                separatorBuilder: (_, __) => const SizedBox(height: 14),
                                itemBuilder: (_, i) {
                                  final o = shown[i];
                                  return _OrderCard(
                                    order: o,
                                    onCancel: o.status == 'pending' ? () => _cancel(o) : null,
                                  );
                                },
                              ),
                      ),
          ),
        ],
      ),
    );
  }

  // ── Date Row Widget ─────────────────────────────────────────────
  Widget _dateRow() {
    final isToday = _dateFilter != null && _dateFilter!.compareTo(_today) >= 0;
    return Row(
      children: [
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: 'Previous day',
                icon: const Icon(Icons.chevron_left_rounded),
                onPressed: () => _shiftDate(-1),
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              ),
              InkWell(
                onTap: _pickDate,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.calendar_today_rounded,
                          size: 14, color: AppColors.textMuted),
                      const SizedBox(width: 6),
                      Text(
                        _dateFilter != null ? _display(_dateFilter!) : 'All dates',
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Next day',
                icon: const Icon(Icons.chevron_right_rounded),
                onPressed: (_dateFilter == null || isToday) ? null : () => _shiftDate(1),
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              ),
            ],
          ),
        ),
        if (_dateFilter != null) ...[
          const SizedBox(width: 8),
          TextButton(
            onPressed: () => setState(() {
              _dateFilter = null;
            }),
            style: TextButton.styleFrom(
              foregroundColor: AppColors.danger,
              minimumSize: const Size(0, 44),
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
            child: const Text('All dates'),
          ),
        ],
      ],
    );
  }
}

// ── Segmented tabs ────────────────────────────────────────────────
class _SegmentedTabs extends StatelessWidget {
  final _OrdersFilter value;
  final ValueChanged<_OrdersFilter> onChanged;
  const _SegmentedTabs({required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          _tab('Active', _OrdersFilter.active),
          _tab('Past', _OrdersFilter.past),
          _tab('All', _OrdersFilter.all),
        ],
      ),
    );
  }

  Widget _tab(String label, _OrdersFilter f) {
    final selected = value == f;
    return Expanded(
      child: GestureDetector(
        onTap: () => onChanged(f),
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: selected ? AppColors.primary : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: selected ? Colors.white : AppColors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

// ── Order card ────────────────────────────────────────────────────
class _OrderCard extends StatelessWidget {
  final CustomerOrder order;
  final VoidCallback? onCancel;
  const _OrderCard({required this.order, this.onCancel});

  @override
  Widget build(BuildContext context) {
    final st = orderStatusStyle(order.status);
    final when = order.createdAt == null
        ? ''
        : DateFormat('d MMM, h:mm a').format(order.createdAt!);

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        order.orderNo,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (when.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          when,
                          style: const TextStyle(
                              fontSize: 12, color: AppColors.textMuted),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                StatusPill(label: st.label, fg: st.fg, bg: st.bg),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: _VerticalTimeline(status: order.status),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Column(
              children: [
                for (var i = 0; i < order.items.length; i++) ...[
                  if (i > 0) const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Padding(
                        padding: EdgeInsets.only(top: 6),
                        child: Icon(Icons.circle,
                            size: 6, color: AppColors.textMuted),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _itemTitle(order.items[i]),
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              order.items[i].cut.isNotEmpty
                                  ? order.items[i].cut
                                  : (order.items[i].boxes > 0
                                      ? '${order.items[i].boxes} box'
                                      : ''),
                              style: const TextStyle(
                                  fontSize: 12,
                                  color: AppColors.textMuted),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        [
                          if (order.items[i].birds > 0)
                            '${order.items[i].birds} birds',
                          if (order.items[i].kg > 0)
                            '${_fmtKg(order.items[i].kg)} kg',
                        ].join(' · '),
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          Container(
            padding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: AppColors.border)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  _count(order.items.length, 'item'),
                  style: const TextStyle(
                      fontSize: 12, color: AppColors.textMuted),
                ),
                Text(
                  order.totalBirds > 0
                      ? '${order.totalBirds} birds · ${_fmtKg(order.totalKg)} kg'
                      : '${_fmtKg(order.totalKg)} kg',
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
          if (order.note != null || order.staffNote != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (order.note != null)
                    Text(
                      'Your note: ${order.note}',
                      style: const TextStyle(
                          fontSize: 12, color: AppColors.textSecondary),
                    ),
                  if (order.staffNote != null)
                    Padding(
                      padding: EdgeInsets.only(
                          top: order.note != null ? 10 : 0),
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.primaryLight,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(Icons.storefront_outlined,
                                size: 14, color: AppColors.primaryDark),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                order.staffNote!,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppColors.primaryDark,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          if (onCancel != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              child: SizedBox(
                width: double.infinity,
                height: 42,
                child: OutlinedButton(
                  onPressed: onCancel,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.danger,
                  ),
                  child: const Text('Cancel order'),
                ),
              ),
            )
          else
            const SizedBox(height: 14),
        ],
      ),
    );
  }
}

// ── Vertical timeline ─────────────────────────────────────────────
class _VerticalTimeline extends StatelessWidget {
  final String status;
  const _VerticalTimeline({required this.status});

  static const _steps = ['Placed', 'Accepted', 'Ready', 'Delivered'];

  int get _current {
    switch (status) {
      case 'accepted':
        return 1;
      case 'ready':
        return 2;
      case 'completed':
        return 3;
      default:
        return 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (status == 'rejected' || status == 'cancelled') {
      final rejected = status == 'rejected';
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: rejected
              ? AppColors.danger.withOpacity(0.08)
              : AppColors.bgPage,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Icon(
              rejected ? Icons.block_rounded : Icons.cancel_outlined,
              size: 16,
              color: rejected ? AppColors.danger : AppColors.textMuted,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                rejected
                    ? 'Shop could not take this order'
                    : 'You cancelled this order',
                style: TextStyle(
                  fontSize: 12.5,
                  color: rejected ? AppColors.danger : AppColors.textMuted,
                ),
              ),
            ),
          ],
        ),
      );
    }

    final cur = _current;
    return Column(
      children: [
        for (var i = 0; i < _steps.length; i++)
          _row(
            label: _steps[i],
            done: i <= cur,
            active: i == cur,
            isLast: i == _steps.length - 1,
            lineDone: i < cur,
          ),
      ],
    );
  }

  Widget _row({
    required String label,
    required bool done,
    required bool active,
    required bool isLast,
    required bool lineDone,
  }) {
    return SizedBox(
      height: 26,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 20,
            child: Column(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: 16,
                  height: 16,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: done ? AppColors.primary : Colors.white,
                    border: Border.all(
                      color: done ? AppColors.primary : AppColors.border,
                      width: 1.5,
                    ),
                    boxShadow: active
                        ? [
                            BoxShadow(
                              color: AppColors.primary.withOpacity(0.25),
                              blurRadius: 0,
                              spreadRadius: 4,
                            ),
                          ]
                        : null,
                  ),
                  child: done
                      ? const Icon(Icons.check_rounded,
                          size: 10, color: Colors.white)
                      : null,
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 2,
                      color:
                          lineDone ? AppColors.primary : AppColors.border,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Align(
              alignment: Alignment.topLeft,
              child: Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight:
                        active ? FontWeight.w700 : FontWeight.w500,
                    color: done
                        ? AppColors.textPrimary
                        : AppColors.textMuted,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}