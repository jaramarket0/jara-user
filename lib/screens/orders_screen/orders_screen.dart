import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:pull_to_refresh_flutter3/pull_to_refresh_flutter3.dart';
import 'package:jara_market/screens/orders_screen/controller/orders_controller.dart';
import 'package:jara_market/screens/orders_screen/models/order_model.dart';
import 'package:jara_market/screens/orders_screen/order_detail_screen.dart';

class OrdersScreen extends StatefulWidget {
  const OrdersScreen({Key? key, this.onBack}) : super(key: key);

  /// Used by the back button when there is no page to pop - i.e. when this
  /// screen is showing as a bottom-nav tab - to switch back to Home.
  final VoidCallback? onBack;

  @override
  State<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends State<OrdersScreen> {
  final OrdersController _ctrl = Get.put(OrdersController());
  final RefreshController _refreshController =
      RefreshController(initialRefresh: false);

  static const Color _primary = Color(0xFFFFAA00);

  void _onRefresh() async {
    await _ctrl.fetchOrders();
    _refreshController.refreshCompleted();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: SmartRefresher(
          controller: _refreshController,
          onRefresh: _onRefresh,
          header: const WaterDropHeader(
            waterDropColor: _primary,
            complete: Icon(Icons.check, color: _primary),
          ),
          child: Column(
            children: [
              _buildHeader(),
              _buildStatusTabs(),
              Expanded(child: _buildBody()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 16, 20, 8),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.chevron_left_rounded, size: 28),
            onPressed: () {
              if (Navigator.of(context).canPop()) {
                Navigator.of(context).pop();
              } else {
                widget.onBack?.call();
              }
            },
          ),
          const Expanded(
            child: Text(
              'My Orders',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: Color(0xFF212429),
              ),
            ),
          ),
          Obx(() => _ctrl.isLoading.value
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: _primary),
                )
              : GestureDetector(
                  onTap: _ctrl.fetchOrders,
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF5F5F5),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.refresh_rounded,
                        size: 18, color: Color(0xFF212429)),
                  ),
                )),
        ],
      ),
    );
  }

  Widget _buildStatusTabs() {
    return Obx(() {
      // Read observables here (in Obx scope) so GetX tracks them.
      final selectedStatus = _ctrl.selectedStatus.value;
      final orders = _ctrl.allOrders.toList();

      return SizedBox(
        height: 44,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          itemCount: OrdersController.statusTabs.length,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (_, i) {
            final tab = OrdersController.statusTabs[i];
            final key = tab['key']!;
            final label = tab['label']!;
            final isSelected = selectedStatus == key;
            // Same grouping as the tab contents, so e.g. a part-shopped
            // order (raw status still "pending") counts under Shopping.
            final count = key == 'all'
                ? orders.length
                : orders
                    .where((o) => OrdersController.tabForOrder(o) == key)
                    .length;

            return GestureDetector(
              onTap: () => _ctrl.selectStatus(key),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: isSelected ? _primary : const Color(0xFFF5F5F5),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color:
                            isSelected ? Colors.white : const Color(0xFF666666),
                      ),
                    ),
                    if (count > 0 && key != 'all') ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? Colors.white.withOpacity(0.3)
                              : _tabColor(key).withOpacity(0.15),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '$count',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color:
                                isSelected ? Colors.white : _tabColor(key),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        ),
      );
    });
  }

  Widget _buildBody() {
    return Obx(() {
      if (_ctrl.isLoading.value && _ctrl.allOrders.isEmpty) {
        return const Center(
          child: CircularProgressIndicator(color: _primary),
        );
      }

      if (_ctrl.errorMessage.value.isNotEmpty && _ctrl.allOrders.isEmpty) {
        return _buildError();
      }

      final orders = _ctrl.filteredOrders;

      if (orders.isEmpty) {
        return _buildEmptyState();
      }

      // Grouped by the day each order was placed, newest first, with a
      // header per day ("Today", "Yesterday", then the date).
      final entries = _groupByDay(orders);
      return ListView.builder(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        itemCount: entries.length,
        itemBuilder: (_, i) {
          final entry = entries[i];
          if (entry is String) return _DayHeader(label: entry);
          final order = entry as OrderData;
          return Obx(() => _OrderCard(
                order: order,
                onTap: () => _openDetail(order),
                onReorder: () => _ctrl.reorder(order),
                isReordering: _ctrl.reorderingId.value == order.id,
                // Another reorder mid-flight disables the rest so two orders
                // can't race into the same cart.
                reorderEnabled: _ctrl.reorderingId.value == 0,
                onCancel: () => _ctrl.confirmAndCancel(order),
                isCancelling: _ctrl.isCancelling.value,
              ));
        },
      );
    });
  }

  void _openDetail(OrderData order) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => OrderDetailScreen(order: order),
      ),
    ).then((_) => _ctrl.fetchOrders());
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 100,
            height: 100,
            decoration: BoxDecoration(
              color: const Color(0xFFFFF3E0),
              borderRadius: BorderRadius.circular(50),
            ),
            child: const Icon(Icons.receipt_long_outlined,
                size: 48, color: _primary),
          ),
          const SizedBox(height: 20),
          const Text(
            'No orders yet',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: Color(0xFF212429),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _ctrl.selectedStatus.value == 'all'
                ? 'When you place an order,\nit will appear here.'
                : 'No ${_ctrl.selectedStatus.value} orders found.',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 14, color: Color(0xFF888888)),
          ),
          const SizedBox(height: 32),
          if (_ctrl.selectedStatus.value != 'all')
            TextButton(
              onPressed: () => _ctrl.selectStatus('all'),
              child: const Text('View all orders',
                  style:
                      TextStyle(color: _primary, fontWeight: FontWeight.w600)),
            ),
        ],
      ),
    );
  }

  Widget _buildError() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.wifi_off_rounded, size: 56, color: Colors.grey),
          const SizedBox(height: 16),
          Text(_ctrl.errorMessage.value,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.grey, fontSize: 14)),
          const SizedBox(height: 20),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: _primary,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: _ctrl.fetchOrders,
            icon: const Icon(Icons.refresh, color: Colors.white),
            label: const Text('Retry', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }
}

/// Colour for a tab's count badge. Tabs group several order statuses, so
/// they can't borrow _statusColor: backend "completed" means admin-approved
/// (still in progress, blue), but the Completed tab is received orders.
Color _tabColor(String tab) {
  switch (tab) {
    case 'completed':
      return const Color(0xFF4CAF50);
    case 'processing':
      return const Color(0xFF2196F3);
    case 'cancelled':
      return const Color(0xFFF44336);
    case 'pending':
    default:
      return const Color(0xFFFFAA00);
  }
}

Color _statusColor(String status) {
  switch (status.toLowerCase()) {
    case 'received':
      return const Color(0xFF4CAF50);
    // Still on its way to the customer.
    case 'processing':
    case 'accepted':
    case 'delivered':
    case 'completed':
    case 'in_transit':
      return const Color(0xFF2196F3);
    case 'cancelled':
      return const Color(0xFFF44336);
    case 'pending':
    default:
      return const Color(0xFFFFAA00);
  }
}

String _statusLabel(String status) {
  switch (status.toLowerCase()) {
    // Backend 'completed' is admin approval, not the customer having it;
    // 'delivered' is vendors handing items in, not delivery to the door.
    case 'received':
      return 'Received';
    case 'in_transit':
      return 'Out for Delivery';
    case 'completed':
      return 'Approved';
    case 'delivered':
      return 'Packed';
    case 'processing':
      return 'Shopping';
    case 'accepted':
      return 'Accepted';
    case 'cancelled':
      return 'Cancelled';
    case 'pending':
      return 'Pending';
    default:
      return status[0].toUpperCase() + status.substring(1);
  }
}

DateTime? _placedOn(OrderData o) {
  final raw = o.orderDate ?? o.createdAt;
  if (raw.isEmpty) return null;
  try {
    return DateTime.parse(raw).toLocal();
  } catch (_) {
    return null;
  }
}

/// Flattens [orders] into a list of day headers (String) and orders, newest
/// day first. Orders with an unreadable date go last under "Earlier".
List<Object> _groupByDay(List<OrderData> orders) {
  final sorted = [...orders]..sort((a, b) {
      final da = _placedOn(a), db = _placedOn(b);
      if (da == null && db == null) return 0;
      if (da == null) return 1;
      if (db == null) return -1;
      return db.compareTo(da);
    });
  final out = <Object>[];
  String? current;
  for (final o in sorted) {
    final label = _dayLabel(_placedOn(o));
    if (label != current) {
      out.add(label);
      current = label;
    }
    out.add(o);
  }
  return out;
}

String _dayLabel(DateTime? dt) {
  if (dt == null) return 'Earlier';
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(dt.year, dt.month, dt.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Yesterday';
  const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
                  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final base = '${weekdays[dt.weekday - 1]}, ${dt.day} ${months[dt.month - 1]}';
  return dt.year == now.year ? base : '$base ${dt.year}';
}

class _DayHeader extends StatelessWidget {
  final String label;

  const _DayHeader({required this.label});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 10),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: Color(0xFF888888),
          letterSpacing: 0.3,
        ),
      ),
    );
  }
}

String _formatDate(String raw) {
  if (raw.isEmpty) return '';
  try {
    // DateTime.parse() yields a UTC instant, so formatting it directly
    // prints UTC -- an hour out from Lagos. Convert to the device's
    // zone before reading any field off it.
    final dt = DateTime.parse(raw).toLocal();
    const months = [
      '',
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec'
    ];
    return '${months[dt.month]} ${dt.day}, ${dt.year}';
  } catch (_) {
    return raw.length > 10 ? raw.substring(0, 10) : raw;
  }
}

class _OrderCard extends StatelessWidget {
  final OrderData order;
  final VoidCallback onTap;
  final VoidCallback onReorder;
  final bool isReordering;
  final bool reorderEnabled;
  /// Shown while no vendor has taken any item (server's can_cancel).
  final VoidCallback? onCancel;
  final bool isCancelling;

  const _OrderCard({
    required this.order,
    required this.onTap,
    required this.onReorder,
    this.isReordering = false,
    this.reorderEnabled = true,
    this.onCancel,
    this.isCancelling = false,
  });

  /// Reordering is offered once an order is done with -- the customer has it
  /// in hand, so buying the same thing again is a sensible next step. An
  /// order still being shopped or delivered is not.
  bool get _isFinished => const {'completed', 'received', 'delivered'}
      .contains(order.status.toLowerCase());

  @override
  Widget build(BuildContext context) {
    final statusColor = _statusColor(order.displayStatus);

    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFEEEEEE)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.05),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Top row: status bar accent
            Container(
              height: 4,
              decoration: BoxDecoration(
                color: statusColor,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(16)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Header row
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // What was ordered reads first; the reference is
                            // detail for support calls.
                            Text(
                              order.title,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF212429),
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Order #${order.reference} · '
                              '${_formatDate(order.orderDate ?? order.createdAt)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF888888),
                              ),
                            ),
                          ],
                        ),
                      ),
                      _StatusBadge(status: order.displayStatus),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Divider(height: 1, color: Color(0xFFF0F0F0)),
                  const SizedBox(height: 12),
                  // Items summary
                  Row(
                    children: [
                      const Icon(Icons.fastfood_outlined,
                          size: 16, color: Color(0xFF888888)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          order.itemsSummary,
                          style: const TextStyle(
                            fontSize: 13,
                            color: Color(0xFF444444),
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  // Delivery type
                  Row(
                    children: [
                      Icon(
                        order.deliveryType.toLowerCase().contains('pickup')
                            ? Icons.store_outlined
                            : Icons.delivery_dining_outlined,
                        size: 16,
                        color: const Color(0xFF888888),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        order.deliveryType.isEmpty
                            ? 'Standard Delivery'
                            : _capitalize(order.deliveryType),
                        style: const TextStyle(
                            fontSize: 13, color: Color(0xFF666666)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  // Footer: total + actions
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Total',
                            style: TextStyle(
                                fontSize: 11, color: Color(0xFF888888)),
                          ),
                          Text(
                            order.formattedTotal,
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF212429),
                            ),
                          ),
                        ],
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (order.canCancel && onCancel != null) ...[
                            _ActionButton(
                              label: 'Cancel',
                              color: const Color(0xFFF44336),
                              outline: true,
                              loading: isCancelling,
                              onTap: onCancel!,
                            ),
                            const SizedBox(width: 8),
                          ],
                          if (_isFinished) ...[
                            _ActionButton(
                              label: 'Reorder',
                              color: const Color(0xFFFFAA00),
                              outline: true,
                              loading: isReordering,
                              enabled: reorderEnabled,
                              icon: Icons.refresh_rounded,
                              onTap: onReorder,
                            ),
                            const SizedBox(width: 8),
                          ],
                          _ActionButton(
                            label: 'Details',
                            color: const Color(0xFFFFAA00),
                            outline: false,
                            onTap: onTap,
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _capitalize(String s) {
    if (s.isEmpty) return s;
    return s[0].toUpperCase() + s.substring(1);
  }
}

class _StatusBadge extends StatelessWidget {
  final String status;

  const _StatusBadge({required this.status});

  @override
  Widget build(BuildContext context) {
    final color = _statusColor(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withOpacity(0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Text(
            _statusLabel(status),
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  final String label;
  final Color color;
  final bool outline;
  final VoidCallback onTap;
  final bool loading;
  final bool enabled;
  final IconData? icon;

  const _ActionButton({
    required this.label,
    required this.color,
    required this.outline,
    required this.onTap,
    this.loading = false,
    this.enabled = true,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final active = enabled && !loading;
    final tint = active ? color : color.withOpacity(0.4);
    final foreground = outline ? tint : Colors.white;

    return GestureDetector(
      onTap: active ? onTap : null,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 150),
        opacity: active ? 1 : 0.6,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            color: outline ? Colors.transparent : tint,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: outline ? tint : Colors.transparent),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (loading)
                SizedBox(
                  width: 13,
                  height: 13,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: foreground),
                )
              else if (icon != null)
                Icon(icon, size: 15, color: foreground),
              if (loading || icon != null) const SizedBox(width: 6),
              Text(
                loading ? 'Adding…' : label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: foreground,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
