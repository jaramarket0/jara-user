import 'dart:convert';
import 'package:jara_market/services/shop_location_override.dart';
import 'dart:developer' as myLog;
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:jara_market/screens/address_google/address_google.dart';
import 'package:jara_market/screens/home_screen/models/advertisement_model.dart';
import 'package:jara_market/screens/home_screen/models/food_model.dart';
import 'package:jara_market/screens/home_screen/models/models.dart';
import 'package:jara_market/screens/main_screen/main_screen.dart';
import 'package:jara_market/services/api_service.dart';
import 'package:jara_market/utils/app_feedback.dart';

class HomeController extends GetxController {
  ApiService apiService = ApiService(Duration(seconds: 60 * 5));
  Categories categories = Categories(data: [], message: 'success');
  List<Category> category = <Category>[];
  RxList<Products> product = <Products>[].obs;

  List<Food> foods = <Food>[];
  RxList<Ingredient> ingredient = <Ingredient>[].obs;

  RxList<Advertisement> advertisements = <Advertisement>[].obs;

  RxBool _isLoading = false.obs;
  RxBool isLoading1 = false.obs;
  RxBool get isLoading => _isLoading;

  /// Search's own spinner. It used to set the page-wide loader, which the
  /// whole home screen watches -- so every search blanked the page,
  /// dropped the keyboard and rebuilt everything.
  final RxBool isSearchLoading = false.obs;

  // Pagination state
  int _currentPage = 1;
  int _lastPage    = 1;
  bool _hasMore    = true;
  RxBool isLoadingMore = false.obs;
  String? _cachedLgaId;
  String? _cachedStateId;

  bool get hasMore => _hasMore;

  // Active price filter -- kept on the controller (not local widget state)
  // so pull-to-refresh and load-more keep using it instead of silently
  // dropping back to an unfiltered list.
  double? minPrice;
  double? maxPrice;

  Future<void> applyPriceFilter({double? minPrice, double? maxPrice}) async {
    this.minPrice = minPrice;
    this.maxPrice = maxPrice;
    await fetchFoodCategories(_cachedLgaId, _cachedStateId, reset: true);
  }

  RxBool isSearching = false.obs;
  RxList<Products> searchResults = <Products>[].obs;

  // "Shopping for someone else" mode — in-memory only, never persisted, so a
  // fresh app launch always defaults back to "Myself".
  RxBool isShoppingForSomeoneElse = false.obs;

  /// Set when the server says we don't cover this location. An empty product
  /// list on its own reads as "nothing in stock" or a broken feed, so the
  /// screen needs the reason and the copy to show.
  RxBool outOfCoverage = false.obs;
  RxString coverageMessage = ''.obs;

  /// True when we were blocked for want of coordinates rather than because
  /// we don't cover the area. Different cause, different fix, different copy.
  RxBool needsLocation = false.obs;
  RxnInt otherStateId = RxnInt();
  RxnString otherStateName = RxnString();
  RxnInt otherLgaId = RxnInt();
  RxnString otherLgaName = RxnString();

  /// Where the other person actually is. The state/LGA answer the coarse
  /// question; these are what the server's distance-to-market rule needs.
  RxnDouble otherLatitude = RxnDouble();
  RxnDouble otherLongitude = RxnDouble();

  Future<String> getActiveStateId() async => isShoppingForSomeoneElse.value
      ? (otherStateId.value?.toString() ?? '')
      : await dataBase.getStateAddressId();

  Future<String> getActiveLgaId() async => isShoppingForSomeoneElse.value
      ? (otherLgaId.value?.toString() ?? '')
      : (await dataBase.getLGAAddressId()).toString();

  void setOtherLocation({
    required int stateId,
    required String stateName,
    required int lgaId,
    required String lgaName,
    double? latitude,
    double? longitude,
  }) {
    otherStateId.value = stateId;
    otherStateName.value = stateName;
    otherLgaId.value = lgaId;
    otherLgaName.value = lgaName;
    otherLatitude.value = latitude;
    otherLongitude.value = longitude;
    // Catalogue requests are built in the HTTP layer, which has no view of
    // which mode we're in, so the coordinates are handed to it directly.
    if (latitude != null && longitude != null) {
      ShopLocationOverride.set(latitude, longitude);
    } else {
      ShopLocationOverride.clear();
    }
  }

  void clearOtherLocation() {
    otherStateId.value = null;
    otherStateName.value = null;
    otherLgaId.value = null;
    otherLgaName.value = null;
    otherLatitude.value = null;
    otherLongitude.value = null;
    ShopLocationOverride.clear();
  }

  @override
  void onInit() {
    super.onInit();
    fetchFoodCategoriesByCondition();
    fetchAdvertisements();
  }

  Future<void> fetchAdvertisements() async {
    try {
      final response = await apiService.fetchAdvertisements();
      if (response.statusCode == 200 || response.statusCode == 201) {
        final parsed = advertisementModelFromJson(response.body);
        advertisements.value = parsed.data;
      } else {
        myLog.log('Failed to load advertisements: ${response.body}',
            name: 'HomeController');
      }
    } catch (e, stackTrace) {
      myLog.log('Error fetching advertisements: $e\n$stackTrace',
          name: 'HomeController');
    }
  }

  fetchFoodCategoriesByCondition() async {
    var stateId = await dataBase.getStateAddressId();
    var lgaId   = await dataBase.getLGAAddressId();
    myLog.log('state id: $stateId  lga id: $lgaId', name: 'HomeController');
    if (stateId.isNotEmpty) {
      if (category.isNotEmpty || _isLoading.value) return;
      fetchFoodCategories(lgaId.toString(), stateId);
      return;
    }
    Navigator.push(
        Get.context!,
        MaterialPageRoute(builder: (context) => AddressGoogleChangeScreen()));
  }

  Future<void> fetchFoodCategories(String? lgaId, String? stateId,
      {bool reset = true}) async {
    if (Get.isSnackbarOpen) return;

    if (reset) {
      _currentPage    = 1;
      _hasMore        = true;
      _cachedLgaId    = lgaId;
      _cachedStateId  = stateId;
      _isLoading.value = true;
    } else {
      if (!_hasMore || isLoadingMore.value) return;
      isLoadingMore.value = true;
    }

    try {
      final response = await apiService.fetchFoodCategory(
        lgaId ?? _cachedLgaId ?? '4',
        stateId ?? _cachedStateId ?? '',
        page: _currentPage,
        minPrice: minPrice,
        maxPrice: maxPrice,
      );

      if (response.statusCode == 200 || response.statusCode == 201) {
        // The server answers 200 with available:false when the customer is
        // outside our service network -- it isn't an error, it's an answer.
        final raw = jsonDecode(response.body);
        final payload = raw is Map<String, dynamic> ? raw['data'] : null;
        if (payload is Map<String, dynamic> && payload['available'] == false) {
          outOfCoverage.value = true;
          needsLocation.value = payload['reason'] == 'location_required';
          coverageMessage.value = raw['message']?.toString() ??
              'Jaramarket isn\'t available in your area just yet.';
          category = [];
          _hasMore = false;
          return;
        }
        outOfCoverage.value = false;
        needsLocation.value = false;
        coverageMessage.value = '';

        final parsed = categoriesFromJson(response.body);
        _lastPage = parsed.lastPage ?? 1;
        _hasMore  = _currentPage < _lastPage;

        if (reset) {
          category = parsed.data ?? [];
        } else {
          category.addAll(parsed.data ?? []);
        }
        _currentPage++;
        myLog.log(
            'Page ${_currentPage - 1} loaded — total cats: ${category.length}',
            name: 'HomeController');
      } else {
        myLog.log('Failed to load categories: ${response.body}',
            name: 'HomeController');
        AppFeedback.showError(null,
            fallback: 'We couldn\'t load products right now. Please try again.');
      }
    } catch (e, stackTrace) {
      myLog.log('Error fetching food categories: $e\n$stackTrace',
          name: 'HomeController');
      AppFeedback.showError(e,
          fallback: 'We couldn\'t load products right now. Please try again.');
    } finally {
      _isLoading.value    = false;
      isLoadingMore.value = false;
    }
  }

  Future<void> loadMoreCategories() async {
    if (!_hasMore || isLoadingMore.value) return;
    await fetchFoodCategories(null, null, reset: false);
  }

  // Guards against out-of-order network responses: if a newer search has
  // started since this request went out, its (possibly stale) response is
  // dropped instead of overwriting the latest results.
  String _latestSearchQuery = '';

  Future<void> searchProducts(String query, String lgaId, String stateId) async {
    _latestSearchQuery = query;
    isSearching.value = true;
    isSearchLoading.value = true;
    try {
      // Search is gated on location server-side exactly like browsing is, so
      // it has to carry coordinates too -- otherwise every search comes back
      // empty once a service area is configured.
      final url = Uri.parse('${apiService.baseUrl}/fetch/product').replace(
          queryParameters: {
            'search': query,
            'lga_id': lgaId,
            'state_id': stateId,
            ...await apiService.shopCoords(),
          });
      var token = await dataBase.getToken();
      final response = await authHttpClient.get(
        url,
        headers: <String, String>{
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
      );
      if (query != _latestSearchQuery) return; // superseded by a newer search
      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        // The endpoint paginates, so the list sits one level down
        // ({data: {data: [...], current_page: ...}}), and the location gate
        // answers {data: {items: [], available: false}}. Casting `data`
        // straight to a List threw on both, so every food search failed.
        final payload = decoded['data'];
        final list = payload is List
            ? payload
            : payload is Map
                ? (payload['data'] ?? payload['items'])
                : null;
        if (list is List) {
          searchResults.value = list
              .whereType<Map<String, dynamic>>()
              .map((e) => Products.fromJson(e))
              .toList();
        } else {
          searchResults.clear();
        }
      } else {
        myLog.log('Search failed: ${response.body}', name: 'HomeController');
        AppFeedback.showError(null,
            fallback: 'Search didn\'t go through. Please try again.');
        searchResults.clear();
      }
    } catch (e) {
      if (query != _latestSearchQuery) return;
      myLog.log('Error searching: $e', name: 'HomeController');
      AppFeedback.showError(e,
          fallback: 'Search didn\'t go through. Please try again.');
      searchResults.clear();
    } finally {
      if (query == _latestSearchQuery) {
        isSearchLoading.value = false;
      }
    }
  }

  /// Searches the customer has already asked us to add, so the button
  /// turns into a confirmation instead of inviting duplicate taps.
  final RxSet<String> requestedFoods = <String>{}.obs;
  final RxBool isRequestingFood = false.obs;

  Future<void> requestFood(String name) async {
    final key = name.trim().toLowerCase();
    if (key.isEmpty || requestedFoods.contains(key)) return;
    isRequestingFood.value = true;
    try {
      final res = await apiService.requestFood(name.trim());
      if (res.statusCode == 200 || res.statusCode == 201) {
        requestedFoods.add(key);
        AppFeedback.showSuccess(
            'Thanks! We\'ve noted your request for "${name.trim()}".');
      } else {
        AppFeedback.showApiError(res,
            fallback: 'We couldn\'t send your request. Please try again.');
      }
    } catch (e) {
      AppFeedback.showError(e,
          fallback: 'We couldn\'t send your request. Please try again.');
    } finally {
      isRequestingFood.value = false;
    }
  }

  /// Category name for a search result, from the categories the home screen
  /// has loaded: by the food's category ids, or failing that, whichever
  /// loaded category lists the food. Null when neither knows it.
  String? categoryNameFor(Products p) {
    for (final id in p.categoryIds) {
      for (final c in category) {
        if (c.id == id && (c.name ?? '').isNotEmpty) return c.name;
      }
    }
    for (final c in category) {
      if ((c.products ?? const []).any((x) => x.id == p.id)) return c.name;
    }
    return null;
  }

  void clearSearch() {
    isSearching.value = false;
    searchResults.clear();
  }

  Future<void> fetchFoods() async {
    try {
      final response = await apiService.fetchFood();
      if (response.statusCode == 200 || response.statusCode == 201) {
        final decodedData = jsonDecode(response.body);
        myLog.log('Decoded Data: $decodedData', name: 'HomeController');
        foods = foodFromJson(response.body);
        isLoading1.value = false;
      } else {
        isLoading1.value = false;
        myLog.log('Failed to load foods: ${response.body}',
            name: 'HomeController');
        AppFeedback.showError(null,
            fallback: 'We couldn\'t load foods right now. Please try again.');
      }
    } catch (e, stackTrace) {
      myLog.log('Error fetching foods: $e\n$stackTrace',
          name: 'HomeController');
      isLoading1.value = false;
      AppFeedback.showError(e,
          fallback: 'We couldn\'t load foods right now. Please try again.');
    }
  }

  Future<bool> addFavorite(int id) async {
    try {
      final response = await apiService.addToFavorites(id);
      if (response.statusCode == 200 || response.statusCode == 201) {
        ScaffoldMessenger.of(Get.context!).showSnackBar(
          SnackBar(content: Text('Added to favorites'), backgroundColor: Colors.green),
        );
      } else {
        myLog.log('Failed to add to favorites: ${response.body}',
            name: 'HomeController');
        AppFeedback.showError(null,
            fallback: 'Couldn\'t add to favorites. Please try again.');
      }
      return true;
    } catch (e, stackTrace) {
      myLog.log('Error adding to favorites: $e\n$stackTrace',
          name: 'HomeController');
      AppFeedback.showError(e,
          fallback: 'Couldn\'t add to favorites. Please try again.');
      return false;
    }
  }

  Future<bool> removeFavorite(int id) async {
    try {
      final response = await apiService.removeFromFavorites(id);
      if (response.statusCode == 200 || response.statusCode == 201) {
        ScaffoldMessenger.of(Get.context!).showSnackBar(
          SnackBar(content: Text('Removed from favorites'), backgroundColor: Colors.red),
        );
      } else {
        myLog.log('Failed to remove from favorites: ${response.body}',
            name: 'HomeController');
        AppFeedback.showError(null,
            fallback: 'Couldn\'t remove from favorites. Please try again.');
      }
      return true;
    } catch (e, stackTrace) {
      myLog.log('Error removing from favorites: $e\n$stackTrace',
          name: 'HomeController');
      AppFeedback.showError(e,
          fallback: 'Couldn\'t remove from favorites. Please try again.');
      return false;
    }
  }
}
