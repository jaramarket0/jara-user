import 'dart:convert';
import 'dart:developer' as log;

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:jara_market/config/routes.dart';
import 'package:jara_market/screens/cart_screen/controller/cart_controller.dart';
import 'package:jara_market/screens/cart_screen/models/models.dart';
import 'package:jara_market/screens/grains_screen/models/models.dart' as grains;
import 'package:jara_market/screens/orders_screen/models/order_model.dart';
import 'package:jara_market/services/api_service.dart';

class OrdersController extends GetxController {
  final ApiService _api = ApiService(const Duration(seconds: 300));

  final RxBool isLoading = false.obs;
  final RxBool isCancelling = false.obs;
  // Id of the order currently being rebuilt, so only that card's button
  // shows a spinner rather than every card at once.
  final RxInt reorderingId = 0.obs;
  final RxList<OrderData> allOrders = <OrderData>[].obs;
  final RxString selectedStatus = 'all'.obs;
  final RxString errorMessage = ''.obs;

  static const List<Map<String, String>> statusTabs = [
    {'key': 'all', 'label': 'All'},
    {'key': 'pending', 'label': 'Pending'},
    {'key': 'processing', 'label': 'Shopping'},
    {'key': 'completed', 'label': 'Completed'},
    {'key': 'cancelled', 'label': 'Cancelled'},
  ];

  /// Which tab an order belongs in, from the customer's point of view.
  /// The backend has more statuses than there are tabs, and matching them
  /// one-to-one left delivered / in_transit / received orders in no tab at
  /// all -- a received order never showed up under Completed.
  ///   pending                                   -> Pending
  ///   processing, delivered (vendors handed in),
  ///   completed (admin approved), in_transit    -> Shopping (in progress)
  ///   received                                  -> Completed
  ///   cancelled                                 -> Cancelled
  static String tabFor(String status) {
    switch (status.toLowerCase()) {
      case 'pending':
        return 'pending';
      case 'cancelled':
        return 'cancelled';
      case 'received':
        return 'completed';
      default:
        // processing, accepted, delivered, completed, in_transit, and any
        // new in-flight status the backend adds later.
        return 'processing';
    }
  }

  /// Tab for an order, preferring the server's progress stage: it moves to
  /// "shopping" as soon as ONE vendor accepts, while the raw status stays
  /// "pending" until every item is taken -- which kept part-shopped orders
  /// out of the Shopping tab.
  static String tabForOrder(OrderData o) {
    switch (o.progress?.stage) {
      case 'placed':
        return 'pending';
      case 'cancelled':
        return 'cancelled';
      case 'delivered':
        return 'completed';
      case null:
        return tabFor(o.displayStatus);
      default:
        return 'processing';
    }
  }

  List<OrderData> get filteredOrders {
    if (selectedStatus.value == 'all') return allOrders;
    return allOrders
        .where((o) => tabForOrder(o) == selectedStatus.value)
        .toList();
  }

  int countForStatus(String status) {
    if (status == 'all') return allOrders.length;
    return allOrders.where((o) => tabForOrder(o) == status).length;
  }

  @override
  void onInit() {
    super.onInit();
    fetchOrders();
  }

  Future<void> fetchOrders() async {
    isLoading.value = true;
    errorMessage.value = '';
    try {
      final response = await _api.getOrders();
      if (response.statusCode == 200 || response.statusCode == 201) {
        final parsed = ordersResponseFromJson(response.body);
        allOrders.value = parsed.orders;
        log.log('Orders loaded: ${allOrders.length}', name: 'OrdersController');
      } else {
        errorMessage.value = 'Failed to load orders (${response.statusCode})';
        log.log('Error: ${response.body}', name: 'OrdersController');
      }
    } catch (e) {
      errorMessage.value = 'Could not connect. Pull down to retry.';
      log.log('Exception: $e', name: 'OrdersController');
    } finally {
      isLoading.value = false;
    }
  }

  /// Asks first, then cancels. Only offered while the server says the order
  /// can still be cancelled (no vendor has taken any item yet).
  Future<bool> confirmAndCancel(OrderData order) async {
    final yes = await Get.dialog<bool>(AlertDialog(
      title: const Text('Cancel this order?'),
      content: Text(
          '${order.title} will be cancelled and ${order.formattedTotal} '
          'refunded to your wallet.'),
      actions: [
        TextButton(
            onPressed: () => Get.back(result: false),
            child: const Text('Keep order')),
        TextButton(
            onPressed: () => Get.back(result: true),
            child: const Text('Cancel order',
                style: TextStyle(color: Color(0xFFF44336)))),
      ],
    ));
    if (yes != true) return false;
    return cancelOrder(order.id);
  }

  Future<bool> cancelOrder(int orderId) async {
    isCancelling.value = true;
    try {
      final response = await _api.cancelOrder(orderId.toString());
      if (response.statusCode == 200 || response.statusCode == 201) {
        // Reload rather than patch locally, so the card shows the server's
        // state (cancelled, refunded, no longer cancellable).
        await fetchOrders();
        Get.snackbar('Order cancelled',
            'Your payment has been refunded to your wallet.',
            backgroundColor: const Color(0xFF4CAF50), colorText: Colors.white,
            snackPosition: SnackPosition.TOP);
        return true;
      }
      final body = jsonDecode(response.body);
      Get.snackbar('Error', body['message'] ?? 'Could not cancel order.',
          backgroundColor: Colors.red, colorText: Colors.white,
          snackPosition: SnackPosition.TOP);
      return false;
    } catch (e) {
      Get.snackbar('Error', 'Network error. Please try again.',
          backgroundColor: Colors.red, colorText: Colors.white,
          snackPosition: SnackPosition.TOP);
      return false;
    } finally {
      isCancelling.value = false;
    }
  }

  /// Puts a past order back in the cart.
  ///
  /// The rebuild happens server-side: a food order is stored as one row per
  /// recipe ingredient scaled by how many of the dish were bought, so only
  /// the backend (which holds the recipe) can say "that was 3 Atama Soups".
  /// It also reprices at today's rates and drops anything no longer sold in
  /// the customer's area.
  ///
  /// This fills the cart and opens it -- it does NOT re-place the order.
  /// Placing an order debits the wallet immediately, so the customer gets to
  /// review the new prices and confirm for themselves.
  Future<void> reorder(OrderData order) async {
    if (reorderingId.value != 0) return; // ignore double taps
    reorderingId.value = order.id;
    try {
      final response = await _api.getReorderItems(order.id.toString());
      final body = jsonDecode(response.body);

      if (response.statusCode != 200 && response.statusCode != 201) {
        Get.snackbar('Cannot reorder',
            body['message']?.toString() ?? 'Could not rebuild this order.',
            backgroundColor: Colors.red, colorText: Colors.white,
            snackPosition: SnackPosition.TOP);
        return;
      }

      final data = body['data'] as Map<String, dynamic>? ?? {};
      final cart = Get.isRegistered<CartController>()
          ? Get.find<CartController>()
          : Get.put(CartController());

      var added = 0;
      for (final raw in (data['products'] as List? ?? [])) {
        final p = raw as Map<String, dynamic>;
        cart.addToCart(CartItem(
          id: p['id'] as int,
          name: p['name']?.toString() ?? 'Item',
          description: p['description']?.toString() ?? 'N/A',
          price: double.tryParse(p['price']?.toString() ?? '0') ?? 0.0,
          originalPrice: double.tryParse(p['price']?.toString() ?? '0') ?? 0.0,
          quantity: (p['order_quantity'] as int?) ?? 1,
          ingredients: (p['ingredients'] as List? ?? []).map((e) {
            final i = e as Map<String, dynamic>;
            final price = double.tryParse(i['price']?.toString() ?? '0') ?? 0.0;
            return Ingredients(
              id: i['id'] as int,
              name: i['name']?.toString(),
              description: i['description']?.toString(),
              price: price,
              basePrice: price,
              unit: i['unit']?.toString(),
              imageUrl: i['image_url']?.toString(),
            );
          }).toList(),
        ));
        added++;
      }

      for (final raw in (data['ingredients'] as List? ?? [])) {
        final i = raw as Map<String, dynamic>;
        cart.addIngredientToCart(grains.Data.fromJson(i)
          ..quantity = RxInt((i['order_quantity'] as int?) ?? 1));
        added++;
      }

      if (added == 0) {
        Get.snackbar('Cannot reorder',
            'Nothing from this order is available right now.',
            backgroundColor: Colors.red, colorText: Colors.white,
            snackPosition: SnackPosition.TOP);
        return;
      }

      // Anything the backend could not bring back is named rather than
      // silently missing from the cart.
      final dropped = (data['unavailable'] as List? ?? [])
          .map((e) => e.toString())
          .toList();
      Get.snackbar(
        dropped.isEmpty ? 'Added to cart' : 'Partly added to cart',
        dropped.isEmpty
            ? 'Your order is back in the cart. Prices are today\'s.'
            : 'No longer available here: ${dropped.join(', ')}.',
        backgroundColor: dropped.isEmpty
            ? const Color(0xFF4CAF50)
            : const Color(0xFFFFAA00),
        colorText: Colors.white,
        snackPosition: SnackPosition.TOP,
        duration: Duration(seconds: dropped.isEmpty ? 2 : 4),
      );

      Get.toNamed(AppRoutes.cartScreen);
    } catch (e) {
      log.log('Reorder failed: $e', name: 'OrdersController');
      Get.snackbar('Error', 'Network error. Please try again.',
          backgroundColor: Colors.red, colorText: Colors.white,
          snackPosition: SnackPosition.TOP);
    } finally {
      reorderingId.value = 0;
    }
  }

  void selectStatus(String status) {
    selectedStatus.value = status;
  }
}
