import 'dart:convert';
import 'dart:developer' as myLog;
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:jara_market/screens/cart_screen/models/models.dart';
import 'package:jara_market/services/api_service.dart';
import 'package:jara_market/screens/grains_screen/models/models.dart';
import 'package:jara_market/screens/home_screen/widgets/shopping_type_sheet.dart';

ApiService _apiService = ApiService(Duration(seconds: 60 * 5));

class CartController extends GetxController {
  TextEditingController messageController = TextEditingController();

  RxList<CartItem> cartItems = <CartItem>[].obs;
  RxList<Data> ingredientList = <Data>[].obs;

  RxBool isSet = false.obs;
  RxDouble? itemsCost;
  var mealCost = 0.0.obs;
  var serviceChargeValue = 0.0.obs;
  // Location-based, fetched from the backend by loadDeliveryFee() in
  // onInit. This value is only what shows for the few hundred milliseconds
  // before that call returns -- it is never what the customer is charged,
  // because the server recomputes the fee from the delivery address when
  // the order is created.
  var shippingCost = 2000.0.obs;
  var totalAmount = 0.0.obs;
  RxBool isLoading = false.obs;
  RxBool mealPrep = false.obs;
  RxBool updatePrice = false.obs;
  RxDouble shippingCost1 = 1500.0.obs;

  /// Platform setting the admin controls: the least a corporate customer may
  /// pay for an ingredient. 0 until loaded (or if unset), in which case the
  /// ingredient's own price is the floor, same as for individual shoppers.
  RxDouble corporateMinPrice = 0.0.obs;

  /// Settings key the backend uses for the corporate minimum price.
  static const corporateMinPriceKey = 'corporate_min_price';

  @override
  void onInit() {
    super.onInit();
    fetchCorporateMinPrice();
    // Price delivery as soon as the cart exists. Without this the cart
    // renders the 2000 placeholder above until checkout is opened, which is
    // the first thing that actually asks the server -- so the customer sees
    // one delivery fee in the cart and a different one at checkout.
    //
    // No arguments: the endpoint falls back to the customer's default
    // address, which is the same address checkout will pre-select.
    loadDeliveryFee();
    loadServiceFeeTiers();
  }

  Future<void> fetchCorporateMinPrice() async {
    try {
      final response = await _apiService.getPlatformSettings();
      if (response.statusCode != 200) {
        myLog.log(
            'fetchCorporateMinPrice ${response.statusCode}: ${response.body}');
        return;
      }
      final value =
          _readSetting(jsonDecode(response.body), corporateMinPriceKey);
      final parsed = double.tryParse('${value ?? ''}');
      if (parsed == null) return;
      corporateMinPrice.value = parsed;
      for (final item in cartItems.where((i) => i.isCorporate)) {
        applyCorporateDefaults(item);
      }
    } catch (e) {
      myLog.log('fetchCorporateMinPrice failed: $e');
    }
  }

  /// Finds [key] whether settings come back as a flat map
  /// (`{data: {key: value}}`) or a list of rows (`{data: [{key, value}]}`).
  dynamic _readSetting(dynamic body, String key) {
    dynamic data =
        body is Map && body.containsKey('data') ? body['data'] : body;
    if (data is Map) {
      if (data.containsKey(key)) return data[key];
      if (data['data'] != null) return _readSetting(data, key);
    }
    if (data is List) {
      for (final row in data) {
        if (row is Map && (row['key'] == key || row['name'] == key)) {
          return row['value'];
        }
      }
    }
    return null;
  }

  /// Lowest custom price allowed for [ingredient] in [item].
  double minCustomPrice(CartItem item, Ingredients ingredient) {
    final base = ingredient.basePrice ?? 0;
    if (!item.isCorporate) return base;
    return corporateMinPrice.value > base ? corporateMinPrice.value : base;
  }

  /// Turns custom price on for every ingredient of a corporate item and
  /// raises any price below the corporate minimum up to it.
  void applyCorporateDefaults(CartItem item) {
    if (!item.isCorporate) return;
    for (final ing in item.ingredients) {
      final min = minCustomPrice(item, ing);
      ing.isSelected.value = true;
      final current = double.tryParse(ing.controller.text);
      if (current == null || current < min) {
        ing.controller.text = min.toStringAsFixed(0);
        ing.price = min;
      }
    }
    item.ingredients.refresh();
    recalculateTotals();
    cartItems.refresh();
    update();
  }

  /// True while any corporate ingredient's custom price is missing or below
  /// the minimum - checkout stays disabled until it is fixed.
  bool get hasInvalidCorporatePrice => cartItems
      .where((i) => i.isCorporate)
      .any((item) => item.ingredients.any((ing) {
            final price = double.tryParse(ing.controller.text);
            return price == null || price < minCustomPrice(item, ing);
          }));

  /// Pull the delivery fee for a location from the backend.
  ///
  /// Called on cart open with no arguments (the endpoint then prices against
  /// the customer's default address) and again whenever the checkout address
  /// changes, so the fee on screen matches what the server will charge for
  /// that destination.
  Future<void> loadDeliveryFee(
      {int? stateId, int? lgaId, int? addressId}) async {
    try {
      final response = await _apiService.fetchDeliveryFee(
        stateId: stateId,
        lgaId: lgaId,
        addressId: addressId,
      );
      if (response.statusCode == 200 || response.statusCode == 201) {
        final body = jsonDecode(response.body);
        final fee = double.tryParse('${body['data']?['delivery_fee']}');
        // `total` is a getter over shippingCost, so updating it is enough
        // for every Obx-bound summary to recompute.
        if (fee != null) shippingCost.value = fee;
      }
    } catch (e) {
      myLog.log('loadDeliveryFee failed, keeping current fee: $e');
    }
  }

  void updateCosts({
    double? items,
    double? meal,
    double? service,
    double? shipping,
    double? total,
  }) {
    if (items != null) itemsCost!.value = items;
    if (meal != null) mealCost.value = meal;
    if (service != null) serviceChargeValue.value = service;
    if (shipping != null) shippingCost.value = shipping;
    if (total != null) totalAmount.value = total;
  }

  void addToCart(CartItem item) {
    print(item.name);
    int index = cartItems.indexWhere((cartItem) => cartItem.id == item.id);
    print('Index found: $index');
    if (index == -1) {
      cartItems.add(item);
      print(cartItems.length);
      print('Item added to cart: ${item.name}, Quantity: ${item.quantity}');
    } else {
      cartItems[index].quantity += item.quantity.value;
      // Adding the same food as corporate upgrades the existing line.
      if (item.isCorporate) {
        cartItems[index].shoppingType = ShoppingType.corporate;
      }
      print(cartItems.length);
      print(cartItems[index].quantity);
    }
    final added = cartItems.firstWhere((cartItem) => cartItem.id == item.id);
    if (added.isCorporate) applyCorporateDefaults(added);
    // print('Item added to cart: ${item.name}, Quantity: ${item.quantity}');
  }

  void addIngredientToCart(Data item) {
    print(item.name);
    int index = ingredientList
        .indexWhere((ingredientItem) => ingredientItem.id == item.id);
    print('Index found: $index');
    if (index == -1) {
      ingredientList.add(item);
      print(ingredientList.length);
      isSet.value = true;
      print('Item added to cart: ${item.name}, Quantity: ${item.quantity}');
    } else {
      if (ingredientList[index].stock != null) {
        ingredientList[index].quantity =
            ingredientList[index].quantity! + item.quantity!.value;
      }
      print(ingredientList.length);
      print(ingredientList[index].quantity);
    }
    // print('Item added to cart: ${item.name}, Quantity: ${item.quantity}');
  }

  void removeFromCart(int itemId) {
    print('removing $itemId');
    cartItems.removeWhere((item) => item.id == itemId);
  }

  // void removeFromCart(int itemId) {
  //   print('removing $itemId');
  //   cartItems.removeWhere((item) => item.id == itemId);
  // }

  void removeIngredientFromCart(int itemId) {
    print('removing $itemId');
    ingredientList.removeWhere((item) => item.id == itemId);
  }

  void deleteIngredientList() {
    ingredientList.clear();
  }

  void updateItemQuantity(int itemId, int quantity) {
    print(quantity);
    int index = cartItems.indexWhere((item) => item.id == itemId);
    if (index != -1) {
      if (quantity <= 0) {
        cartItems.removeAt(index);
      } else {
        cartItems[index].quantity.value = quantity;
      }
    }
  }

// Add a single method to recalculate all of them:
  void recalculateTotals() {
    totalIngredientPrice.value = cartItems.fold<double>(
      0.0,
      (sum, item) =>
          sum +
          item.ingredients.fold<double>(
            0.0,
            (s, ing) => s + (ing.price! * ing.quantity!.value),
          ),
    );

    totalIngredientPriceForIngredient.value = ingredientList.fold<double>(
      0.0,
      (s, ing) => s + (ing.price! * ing.quantity!.value),
    );

    totalItems.value =
        totalIngredientPrice.value + totalIngredientPriceForIngredient.value;
  }

  void updateIngredientQuantity(int itemId, int quantity) {
    print(quantity);
    int index = ingredientList.indexWhere((item) => item.id == itemId);
    if (index != -1) {
      if (quantity <= 0) {
        ingredientList.removeAt(index);
      } else {
        //  myLog.log("====================${ingredientList[index].quantity!.value}");
        ingredientList[index].quantity!.value = quantity;
      }
    }
  }

  void updateIngredientUi(int itemId, int quantity) {
    print(quantity);
    int index = ingredientList.indexWhere((item) => item.id == itemId);
    if (index != -1) {
      if (quantity <= 0) {
        ingredientList.removeAt(index);
      } else {
        myLog.log(
            "====================${ingredientList[index].quantity!.value}");
        ingredientList[index].quantity!.value += quantity;
        ingredientList[index].quantity!.value -= quantity;
      }
    }
  }

  void updateCartItemUi(int itemId, int ingredientId, int quantity) {
    int index = cartItems.indexWhere((item) => item.id == itemId);
    if (index != -1) {
      //cartItems[index].ingredients = updatedItem.ingredients;
      int ingredientIndex = cartItems[index]
          .ingredients
          .indexWhere((ingredient) => ingredient.id == ingredientId);
      if (ingredientIndex != -1) {
        if (quantity <= 0) {
          cartItems[index].ingredients.removeAt(ingredientIndex);
        } else {
          cartItems[index].ingredients[ingredientIndex].quantity!.value +=
              quantity;
          cartItems[index].ingredients[ingredientIndex].quantity!.value -=
              quantity;
        }
      } else {
        print('Ingredient with id $ingredientId not found in item $itemId.');
      }
    } else {
      print('Item with id $itemId not found in cart.');
    }
  }

  void clearCart() {
    cartItems.clear();
  }

  double get totalPrice {
    return cartItems.fold(
        0.0, (sum, item) => sum + (item.price * item.quantity.value));
  }

  double get mealPrepPrice {
    return mealPrep.value ? 2000.00 : 0.00;
  }

  RxDouble get shippingCost2 {
    return itemsCost! > 0.0 ? 2000.0.obs : 0.0.obs;
  }

  void updateShippingCost() {
    if (itemsCost != null && itemsCost!.value > 0) {
      shippingCost1.value = 2000.0;
    } else {
      shippingCost1.value = 0.0;
    }
  }

// double get calculatedServiceCharge{
//   return calculatedServiceChargeForFood + (ingredientList.isNotEmpty ? calculatedServiceCharge : 0.0 ) ;
// }

  /// Service fee bands, loaded from the server (admin-editable) so the cart
  /// quotes what the order will be charged. These defaults mirror the
  /// server's seeded bands and are only used until the fetch succeeds.
  final RxList<ServiceFeeTier> serviceFeeTiers = <ServiceFeeTier>[
    ServiceFeeTier(min: 0, max: 10000, flat: true, value: 1000),
    ServiceFeeTier(min: 10000, max: 100000, flat: false, value: 10),
    ServiceFeeTier(min: 100000, max: 500000, flat: false, value: 8),
    ServiceFeeTier(min: 500000, max: 1000000, flat: false, value: 7),
    ServiceFeeTier(min: 1000000, max: null, flat: false, value: 5),
  ].obs;

  Future<void> loadServiceFeeTiers() async {
    try {
      final res = await _apiService.fetchServiceFeeTiers();
      if (res.statusCode != 200) return;
      final data = jsonDecode(res.body)['data'];
      if (data is! List || data.isEmpty) return;
      serviceFeeTiers.assignAll(data
          .whereType<Map>()
          .map((t) => ServiceFeeTier(
                min: double.tryParse('${t['min_amount']}') ?? 0,
                max: t['max_amount'] == null
                    ? null
                    : double.tryParse('${t['max_amount']}'),
                flat: t['fee_type'] == 'flat',
                value: double.tryParse('${t['value']}') ?? 0,
              )));
      recalculateTotals();
      cartItems.refresh();
      update();
    } catch (e) {
      myLog.log('loadServiceFeeTiers failed, keeping current bands: $e');
    }
  }

  /// The band a subtotal falls in. Same rule as the server: a band applies
  /// when min < subtotal <= max (no max = no upper bound).
  ServiceFeeTier? serviceFeeTierFor(double amount) {
    if (amount <= 0) return null;
    ServiceFeeTier? match;
    for (final t in serviceFeeTiers) {
      if (amount > t.min && (t.max == null || amount <= t.max!)) {
        if (match == null || t.min > match.min) match = t;
      }
    }
    return match;
  }

  double _serviceChargeFor(double amount) {
    final tier = serviceFeeTierFor(amount);
    if (tier == null) return 0.0;
    return tier.flat ? tier.value : amount * tier.value / 100;
  }

  /// How the current fee is worked out, e.g. "10%" or "₦1,000 flat", for
  /// the checkout summary.
  String get serviceChargeLabel {
    final tier = serviceFeeTierFor(totalItems.value);
    if (tier == null) return '';
    String n(double v) => v == v.roundToDouble()
        ? v.toStringAsFixed(0)
        : v.toStringAsFixed(2);
    return tier.flat
        ? '\u20A6${n(tier.value).replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (m) => ',')} flat'
        : '${n(tier.value)}%';
  }

  double get calculatedServiceCharge {
    return _serviceChargeFor(totalItems.value);
  }

  double get calculatedServiceChargeForIngredient {
    return _serviceChargeFor(totalIngredientPriceForIngredient.value);
  }

  RxDouble get totalIngredientPrice {
    final total = cartItems.fold<double>(
      0.0,
      (sum, item) =>
          sum +
          item.ingredients.fold<double>(
            0.0,
            (ingredientSum, ingredient) =>
                ingredientSum +
                (ingredient.price! * ingredient.quantity!.value),
          ),
    );
    return total.obs;
  }

  RxDouble get totalIngredientPriceForIngredient {
    final total = ingredientList.fold<double>(
      0.0,
      (ingredientSum, ingredient) =>
          ingredientSum + (ingredient.price! * ingredient.quantity!.value),
    );
    return total.obs;
  }

  RxDouble get totalItems {
    return (totalIngredientPriceForIngredient.value +
            totalIngredientPrice.value)
        .obs;
  }

  double get total {
    return totalIngredientPrice.value +
        mealPrepPrice +
        calculatedServiceCharge +
        shippingCost.value +
        (ingredientList.isNotEmpty
            ? totalIngredientPriceForIngredient.value
            : 0.0);
  }

  void incrementIngredientQuantity(int itemId, int ingredientId) {
    // Find the cart item
    final itemIndex = cartItems.indexWhere((item) => item.id == itemId);
    if (itemIndex != -1) {
      final cartItem = cartItems[itemIndex];

      // Find the ingredient
      final ingredientIndex =
          cartItem.ingredients.indexWhere((ing) => ing.id == ingredientId);
      if (ingredientIndex != -1) {
        final ingredient = cartItem.ingredients[ingredientIndex];

        // Increment ingredient quantity
        ingredient.quantity?.value++;
        print(
            'Incremented ${ingredient.name} to ${ingredient.quantity?.value}');
      } else {
        print('Ingredient with id $ingredientId not found.');
      }
    } else {
      print('Cart item with id $itemId not found.');
    }
  }

  void decrementIngredientQuantity(int itemId, int ingredientId) {
    // Find the cart item
    print('calling method');
    final itemIndex = cartItems.indexWhere((item) => item.id == itemId);
    if (itemIndex != -1) {
      final cartItem = cartItems[itemIndex];

      // Find the ingredient
      final ingredientIndex =
          cartItem.ingredients.indexWhere((ing) => ing.id == ingredientId);
      if (ingredientIndex != -1) {
        final ingredient = cartItem.ingredients[ingredientIndex];

        // Decrement ingredient quantity
        if (ingredient.quantity?.value != null &&
            ingredient.quantity!.value > 0) {
          ingredient.quantity?.value--;
          print(
              'Decremented ${ingredient.name} to ${ingredient.quantity?.value}');
        } else {
          print('Ingredient quantity is already zero-one or null.');
        }
      } else {
        print('Ingredient with id $ingredientId not found.');
      }
    } else {
      print('Cart item with id $itemId not found.');
    }
  }

  removeIngredient(int itemId, int ingredientId) {
    // Find the cart item
    final itemIndex = cartItems.indexWhere((item) => item.id == itemId);
    if (itemIndex != -1) {
      final cartItem = cartItems[itemIndex];

      // Remove the ingredient
      cartItem.ingredients.removeWhere((ing) => ing.id == ingredientId);
      print('Removed ingredient with id $ingredientId from item $itemId');
    } else {
      print('Cart item with id $itemId not found.');
    }
  }

  void toggleItemSelection(int itemId, int ingredientId) {
    int index = cartItems.indexWhere((item) => item.id == itemId);
    // Custom price can't be turned off for corporate shopping.
    if (index != -1 && cartItems[index].isCorporate) return;
    if (index != -1) {
      final ingredientIndex = cartItems[index]
          .ingredients
          .indexWhere((ing) => ing.id == ingredientId);
      if (ingredientIndex != -1) {
        cartItems[index].ingredients[ingredientIndex].isSelected.value =
            !cartItems[index].ingredients[ingredientIndex].isSelected.value;
        print(
            'Toggled selection for ingredient: ${cartItems[index].ingredients[ingredientIndex].name}, Selected: ${cartItems[index].ingredients[ingredientIndex].isSelected.value}');
      } else {
        print('Ingredient with id $ingredientId not found in item $itemId.');
      }

      // cartItems[index].isSelected.value = !cartItems[index].isSelected.value;
      //  print('Toggled selection for item: ${cartItems[index].name}, Selected: ${cartItems[index].isSelected.value}');
    } else {
      print('Item with id $itemId not found.');
    }
  }

  void toggleItemSelectionIngredient(int itemId) {
    int index = ingredientList.indexWhere((item) => item.id == itemId);
    if (index != -1) {
      ingredientList[index].isSelected!.value =
          !ingredientList[index].isSelected!.value;
    } else {
      print('Ingredient with id $itemId not found in item $itemId.');
    }

    // cartItems[index].isSelected.value = !cartItems[index].isSelected.value;
    //  print('Toggled selection for item: ${cartItems[index].name}, Selected: ${cartItems[index].isSelected.value}');
  }

//   void updateCartItemPrice(int itemId, double newPrice) {
//   final index = cartItems.indexWhere((item) => item.id == itemId);
//   if (index != -1) {
//     cartItems[index]. = newPrice;
//     cartItems.refresh(); // If using RxList
//   }
// }

  void updateCustomPrice(int id, int id2, String p0) {
    int index = cartItems.indexWhere((item) => item.id == id);
    if (index != -1) {
      final ingredientIndex =
          cartItems[index].ingredients.indexWhere((ing) => ing.id == id2);
      if (ingredientIndex != -1) {
        double? parsedPrice = double.tryParse(p0);
        if (parsedPrice == null) {
          cartItems.refresh();
          return;
        }
        if (parsedPrice <
            minCustomPrice(cartItems[index],
                cartItems[index].ingredients[ingredientIndex])) {
          // Still refresh so the cart's checkout button reacts to the
          // now-invalid corporate price.
          cartItems.refresh();
          return;
        }
        cartItems[index].ingredients[ingredientIndex].price = parsedPrice;
        recalculateTotals();
        cartItems.refresh(); // ← add this
        ingredientList.refresh(); // ← add this
        totalItems();
        totalIngredientPrice();
        totalIngredientPriceForIngredient();
        calculatedServiceCharge;
        //  totalPrice();
        update();
        print(
            'Updated custom price for ingredient: ${cartItems[index].ingredients[ingredientIndex].name}, New Price: ${cartItems[index].ingredients[ingredientIndex].price}');
      } else {
        print('Ingredient with id $id2 not found in item $id.');
      }
    }
  }

  void updateCustomPriceIngredient(int id, String p0) {
    print(id);
    print(p0);
    int ingredientIndex = ingredientList.indexWhere((item) => item.id == id);
    if (ingredientIndex != -1) {
      double? parsedPrice = double.tryParse(p0);

      if (parsedPrice == null) return;
      if (ingredientList[ingredientIndex].price != null &&
          parsedPrice < ingredientList[ingredientIndex].basePrice!) return;
      ingredientList[ingredientIndex].price = parsedPrice;
      recalculateTotals();
      totalItems();
      totalIngredientPrice();
      totalIngredientPriceForIngredient();
      calculatedServiceCharge;
      update();
      refresh();
    }
  }

  Future<dynamic> getCheckoutAddress() async {
    // Implement the logic to retrieve the checkout address
    isLoading.value = true;
    try {
      final response = await _apiService.getCheckoutAddress();
      if (response.statusCode == 200 || response.statusCode == 201) {
        isLoading.value = false;
        var data = jsonDecode(response.body);
        var datax = data['data'];
        myLog.log('Checkout address data: $data');
        myLog.log('Checkout address data: ${data['data']}');
        if (datax.isEmpty) return {};

        // Price delivery against the address the customer is checking out
        // to, so the fee shown matches what the server will charge.
        final first = datax is List ? datax.first : datax;
        if (first is Map) {
          await loadDeliveryFee(
            stateId: first['state_id'] as int?,
            lgaId: first['lga_id'] as int?,
          );
        }
        return data;
      } else {
        isLoading.value = false;
        Get.snackbar(
            'Error', 'Failed to load checkout address: ${response.body}',
            backgroundColor: Colors.red, colorText: Colors.white);
        return [];
      }
    } catch (error) {
      isLoading.value = false;
      Get.snackbar('Error', 'An error occurred: $error',
          backgroundColor: Colors.red, colorText: Colors.white);
      myLog.log('Error fetching checkout address: $error');
    }
    ;
    return [];
  }
}


/// One service fee band: a flat fee, or a percentage of the subtotal.
class ServiceFeeTier {
  final double min;
  final double? max;
  final bool flat;
  final double value;

  const ServiceFeeTier(
      {required this.min, required this.max, required this.flat, required this.value});
}
