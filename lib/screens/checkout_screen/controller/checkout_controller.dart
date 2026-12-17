import 'dart:convert';
import 'dart:io';

import 'package:intl/intl.dart';
import 'dart:developer' as myLog;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:jara_market/screens/cart_screen/controller/cart_controller.dart';
import 'package:jara_market/screens/checkout_address_change/models/country_model.dart';
import 'package:jara_market/screens/checkout_address_change/models/lga_model.dart';
import 'package:jara_market/screens/checkout_address_change/models/state_model.dart';
import 'package:jara_market/screens/checkout_screen/atomicWebViewScreen/atomic_webview_screen.dart';
import 'package:jara_market/screens/checkout_screen/location_servies/location_service.dart';
import 'package:jara_market/screens/checkout_screen/models/buildOrderPayload.dart';
import 'package:jara_market/screens/checkout_screen/models/location_model.dart';
import 'package:jara_market/screens/checkout_screen/models/models.dart';
import 'package:jara_market/screens/checkout_screen/models/ordersuccess.dart';
import 'package:jara_market/screens/profile_screen/controller/profile_controller.dart';
import 'package:jara_market/screens/success_screen/success_screen.dart';
import 'package:jara_market/services/api_service.dart';
import 'package:jara_market/services/osm_geocoding_service.dart';
import 'package:jara_market/utils/place_matching.dart';
import 'package:jara_market/utils/app_feedback.dart';
import 'package:jara_market/utils/json_helpers.dart';

class CheckoutController extends GetxController {
  ApiService _apiService = ApiService(Duration(seconds: 60 * 5));
  RxString selectedAddress = ''.obs;
  RxString selectedLga = ''.obs;
  RxString selectedCountry = ''.obs;
  RxString selectedState = ''.obs;
  RxString number = ''.obs;
  RxString address = ''.obs;
  RxString contactName = ''.obs;
  RxBool isDefault = false.obs;
  RxBool isLoading = false.obs;
  RxInt selectedAddressId = 0.obs;
  OrderSuccessModel orderSuccessModel = OrderSuccessModel();
  CheckoutModel checkoutModel = CheckoutModel(
    status: false,
    message: '',
    data: Data(url: ''),
  );
  @override
  void onInit() {
    super.onInit();
    // Initialize any necessary data or state here
  }

  void updateAddress(String newAddress) {
    selectedAddress.value = newAddress;
  }

  void updateLga(String newLga) {
    selectedLga.value = newLga;
  }

  void updateCountry(String newCountry) {
    selectedCountry.value = newCountry;
  }

  void updateState(String newState) {
    selectedState.value = newState;
  }

  void updateNumber(String newNumber) {
    number.value = newNumber;
  }

  void updateContactName(String newName) {
    contactName.value = newName;
  }

  void toggleDefault() {
    isDefault.value = !isDefault.value;
  }

  Future<void> initializeCheckout(double amount) async {
    isLoading.value = true;
    print('Initializing checkout with amount: $amount');
    try {
      var checkoutData = {
        "amount": amount,
        "currency": "NGN",
        "callback_url": "http://127.0.0.1:8000",
        "metadata": {"notes": "This is a sample payment"},
        "payment_gateway": "paystack"
      };
      var response = await _apiService.getCheckoutData(checkoutData);
      if (response.statusCode == 200 || response.statusCode == 201) {
        isLoading.value = false;
        // Handle successful response
        checkoutModel = checkoutModelFromJson(response.body);
        print('Checkout initialized successfully: ${checkoutModel.data?.url}');
        Navigator.push(
          Get.context!,
          CupertinoPageRoute(
            builder: (context) => AtomicWebViewScreen(
              url: checkoutModel.data?.url ?? '',
            ),
          ),
        );
      }
    } catch (e) {
      print('Error initializing checkout: $e');
      isLoading.value = false;
    } finally {
      isLoading.value = false;
    }
  }

  CartController cartController = Get.find<CartController>();

  Future<void> createOrder(String? audio) async {
    isLoading.value = true;

    try {
      final payload = 
//       {
//     "order_date": "2025-06-02",
//     "shipping_fee": "0",
//     "delivery_type": "pickup", //or walkin
//     "address_id": 1,
//     "service_charge": 1000,
//     "products": [
//         {
//                 "product_id": 7,
//                 "quantity": 3,
//                 "price": 4000
//         },
//         {
//                 "product_id": 8,
//                 "quantity": 3,
//                 "price": 4000
//         }
//     ],
//     "ingredients": [
//         {
//             "ingredient_id": 1,
//             "quantity": 2,
//             "unit": "kg",
//             "price": 3000
//         },
//         {
//             "ingredient_id": 4,
//             "quantity": 2,
//             "unit": "kg",
//             "price": 3000
//         }
//     ],
//     "vat": 100,
//     "total": 5000
// };
      buildOrderPayload(
        cartItems: cartController.cartItems,
        ingredient: cartController.ingredientList,
        // A full timestamp, not just the date: a date-only value is read as
        // midnight server-side, so every order looked like it was placed at
        // 00:00 (and 23:00 the day before once stored in UTC).
        orderDate: DateTime.now().toUtc().toIso8601String(),
        addressId: selectedAddressId.value,
        // 'delivery', not 'pickup'. Every order on this platform is
        // carried to the customer's address by a rider -- that is what the
        // whole logistics side exists for -- but the order detail screen
        // showed "Delivery Type: Pickup" to every customer because this
        // was hardcoded. The field is descriptive only; nothing branches
        // on it, so this is purely what the customer is told.
        deliveryType: 'delivery',
        // Display value only -- the backend re-resolves the delivery fee
        // from the order's address and charges that.
        shippingFee: cartController.shippingCost.value,
        serviceCharge: cartController.calculatedServiceCharge,
        vat: 0,
        // Empty when the customer wrote nothing -- this used to send "This is
        // a sample order", which vendors then saw as the customer's note.
        remarks: cartController.messageController.text.trim(),
      );

      // `audio` is the local recording's file path (from cart_screen's
      // flutter_sound recorder) -- send it as a real multipart file so the
      // backend actually receives and stores the voice note, instead of
      // just a meaningless on-device path string.
      File? audioFile;
      if (audio != null && audio.isNotEmpty && await File(audio).exists()) {
        audioFile = File(audio);
      }

// Send payload to backend
      var response = await apiService.createOrder(payload, audio: audioFile);
      if (response.statusCode == 200 || response.statusCode == 201) {
        isLoading.value = false;
        myLog.log(response.body, name: 'Order body');
        orderSuccessModel = orderSuccessModelFromJson(response.body);
        ScaffoldMessenger.of(Get.context!).showSnackBar(SnackBar(
          content: Text(orderSuccessModel.message.toString()),
          backgroundColor: Colors.green,
        ));
        Navigator.pushAndRemoveUntil(
          Get.context!,
          MaterialPageRoute(builder: (context) => SuccessScreen()),
          (route) => false,
        );
      } else {
        myLog.log('Order failed ${response.statusCode}: ${response.body}', name: 'CheckoutController');
        final msg = jsonDecode(response.body)['message'] ?? 'Something went wrong';
        ScaffoldMessenger.of(Get.context!).showSnackBar(SnackBar(
          content: Text(msg),
          backgroundColor: Colors.red,
        ));
      }
    } catch (e) {
      myLog.log('Order exception: $e', name: 'CheckoutController');
      AppFeedback.showError(e,
          fallback: 'We couldn\'t place your order. Please try again.');
    } finally {
      isLoading.value = false;
    }
  }



  Rx<UserLocation?> currentLocation = Rx<UserLocation?>(null);
  
  RxString error = ''.obs;
 
  /// Detect location and store it reactively.
  Future<void> detectLocation() async {
    isLoading.value = true;
    error.value = '';
    try {
      final location = await LocationService.getCurrentLocation();
      if (location != null) {
        currentLocation.value = location;
      } else {
        error.value = 'Could not detect location.';
      }
    } catch (e) {
      error.value = 'An error occurred: $e';
      Get.snackbar('Error', error.value,
          backgroundColor: Colors.red,
          colorText: Colors.white,
          snackPosition: SnackPosition.BOTTOM);
    } finally {
      isLoading.value = false;
    }
  }
 
  /// Convenience getters
  double? get latitude => currentLocation.value?.latitude;
  double? get longitude => currentLocation.value?.longitude;
  String get fullAddress => currentLocation.value?.fullAddress ?? '';
  bool get hasLocation => currentLocation.value != null;

  /// Turns a detected GPS location into a real saved address with a
  /// backend id, because an order needs an `address_id` -- a detected
  /// location on its own is free text and cannot be ordered to.
  ///
  /// Returns a reason on failure instead of a bare false. Eight different
  /// things can go wrong here and they used to collapse into one unhelpful
  /// "enter your address manually", which told the customer nothing and
  /// left nothing to debug.
  ///
  /// The LGA is deliberately OPTIONAL. It is the field a phone's geocoder
  /// is least likely to get right, and refusing to save without it was
  /// what sent customers back to manual entry even though their location
  /// was perfectly deliverable. The address column is nullable and the
  /// backend prices a missing LGA at the state rate, so saving without one
  /// is a worse delivery-fee estimate, not a broken order.
  Future<({bool ok, String? reason, int? addressId})>
      saveDetectedLocationAsAddress(
      UserLocation location) async {
    try {
      final countryResponse = await _apiService.fetchCountry();
      if (countryResponse.statusCode != 200 &&
          countryResponse.statusCode != 201) {
        return (ok: false, reason: 'Could not load countries.', addressId: null);
      }
      final countries = countryModelFromJson(countryResponse.body).data ?? [];
      final country = matchPlace(countries, (c) => c.name ?? '',
          [location.country, 'Nigeria']);
      if (country?.id == null) {
        return (
          ok: false,
          reason: 'We do not deliver to ${location.country}.',
          addressId: null,
        );
      }

      final stateResponse = await _apiService.fetchState();
      if (stateResponse.statusCode != 200 &&
          stateResponse.statusCode != 201) {
        return (ok: false, reason: 'Could not load states.', addressId: null);
      }
      final states = stateModelFromJson(stateResponse.body).data ?? [];

      // Two sources, asked in order of cost.
      //
      // The DEVICE geocoder is free and instant but returns a LOCALITY
      // ("Ewet Housing Estate") where we need an LGA -- matching on that
      // alone is why this path used to fail for most Nigerian addresses.
      // NOMINATIM returns the LGA properly, under `county`, but is rate
      // limited to one request a second, so it is only asked when the
      // device's answer does not match and is fetched ONCE for both the
      // state and the LGA rather than twice.
      OsmPlace? osm;
      var osmTried = false;
      Future<OsmPlace?> askOsm() async {
        if (!osmTried) {
          osmTried = true;
          osm = await OsmGeocodingService.reverse(
              location.latitude, location.longitude);
        }
        return osm;
      }

      var state = matchPlace(states, (s) => s.name ?? '',
          [location.state, ...location.fullAddress.split(',')]);
      if (state?.id == null) {
        final place = await askOsm();
        if (place != null) {
          state = matchPlace(states, (s) => s.name ?? '', [place.state]);
        }
      }
      if (state?.id == null || state?.name == null) {
        return (
          ok: false,
          reason: 'We could not tell which state "${location.fullAddress}" '
              'is in.',
          addressId: null,
        );
      }

      // Best effort: a null LGA is saved rather than abandoning an
      // otherwise deliverable address. See the note above the method.
      dynamic lga;
      final lgaResponse = await _apiService.fetchLgas(state!.name!);
      if (lgaResponse.statusCode == 200 || lgaResponse.statusCode == 201) {
        final lgas = lgaModelFromJson(lgaResponse.body).data ?? [];
        lga = matchPlace(lgas, (l) => l.name ?? '',
            [location.city, ...location.fullAddress.split(',')]);

        if (lga?.id == null) {
          final place = await askOsm();
          if (place != null) {
            lga = matchPlace(
                lgas, (l) => l.name ?? '',
                [place.lga, place.city, place.suburb]);
            if (lga?.id != null) {
              myLog.log('LGA resolved from OSM county: ${place.lga}',
                  name: 'CheckoutController');
            }
          }
        }
      }

      final phoneNumber = await _deliveryPhoneNumber();
      if (phoneNumber == null || phoneNumber.isEmpty) {
        return (
          ok: false,
          reason: 'Add a phone number to your profile so the rider can '
              'reach you.',
          addressId: null,
        );
      }

      final response = await _apiService.addCheckoutAddress({
        'country_id': country!.id,
        'state_id': state.id,
        if (lga?.id != null) 'lga_id': lga.id,
        'contact_address': location.fullAddress,
        'phone_number': phoneNumber,
        'is_default': false,
        'latitude': location.latitude,
        'longitude': location.longitude,
      });
      if (response.statusCode != 200 && response.statusCode != 201) {
        return (ok: false, reason: 'We could not save that address.', addressId: null);
      }

      final addressId = extractIdFromResponse(response.body);
      if (addressId == null) {
        return (ok: false, reason: 'We could not save that address.', addressId: null);
      }

      selectedAddressId.value = addressId;
      selectedAddress.value = location.fullAddress;
      selectedCountry.value = country.name ?? '';
      selectedState.value = state.name ?? '';
      selectedLga.value = lga?.name ?? '';
      // Price against the address we just saved, by id, so the summary and
      // the charge agree.
      await cartController.loadDeliveryFee(addressId: addressId);
      return (ok: true, reason: null, addressId: addressId);
    } catch (e) {
      myLog.log('Failed to auto-save detected location as address: $e',
          name: 'CheckoutController');
      return (
        ok: false,
        reason: 'We could not use your current location.',
        addressId: null,
      );
    }
  }

  /// The number a rider would call. Prefers the profile, then any number
  /// already on a saved address -- a missing profile field used to abandon
  /// an otherwise perfectly good detected address.
  Future<String?> _deliveryPhoneNumber() async {
    try {
      final profileController = Get.isRegistered<ProfileController>()
          ? Get.find<ProfileController>()
          : Get.put(ProfileController());
      await profileController.fetchUserProfile();
      final fromProfile = profileController.data.phoneNumber;
      if (fromProfile != null && fromProfile.isNotEmpty) return fromProfile;
    } catch (e) {
      myLog.log('Could not read profile phone: $e', name: 'CheckoutController');
    }
    try {
      final existing = await cartController.getCheckoutAddress();
      final rows = existing is Map ? existing['data'] : null;
      if (rows is List) {
        for (final row in rows.whereType<Map>()) {
          final phone = row['phone_number']?.toString();
          if (phone != null && phone.isNotEmpty) return phone;
        }
      }
    } catch (e) {
      myLog.log('Could not read address phone: $e', name: 'CheckoutController');
    }
    return null;
  }
}