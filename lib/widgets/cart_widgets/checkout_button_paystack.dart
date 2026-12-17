import 'dart:developer' as myLog;
import 'package:alert_info/alert_info.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:get/get.dart';
import 'package:jara_market/screens/checkout_address_change/checkout_address_change.dart';
import 'package:jara_market/screens/checkout_screen/controller/checkout_controller.dart';
import 'package:jara_market/screens/checkout_screen/location_servies/location_service.dart';
import 'package:jara_market/screens/checkout_screen/models/location_model.dart';
import 'package:jara_market/screens/profile_screen/pinScreen.dart';
import 'package:overlay_kit/overlay_kit.dart';
// import '../../models/cart_item.dart';

CheckoutController checkoutController = Get.find<CheckoutController>();

class CheckoutButtonPaystack extends StatelessWidget {
  final void Function(UserLocation location) onLocationDetected;

  /// Fired once the customer has entered an address manually. The address is
  /// saved on another screen, so checkout has to be told to re-read it -
  /// otherwise the card keeps showing whatever it was built with.
  /// Takes the id of the address that should end up selected. Without
  /// it the checkout screen re-resolves to the DEFAULT address, which
  /// would silently discard a location the customer just detected.
  final Future<void> Function({int? preferId})? onAddressChanged;
  final String title;
  final double amount;
  final Color? color;
  final String? audio;
  final String? address;

  /// Runs before the address dialog. Returning false aborts checkout -- used
  /// to require a transaction PIN before any money moves.
  final Future<bool> Function()? beforeCheckout;

  const CheckoutButtonPaystack(
      {super.key,
      required this.title,
      required this.amount,
      this.color,
      required this.address,
      required this.onLocationDetected,
      this.onAddressChanged,
      this.beforeCheckout,
      required this.audio});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 56,
      child: ElevatedButton(
        onPressed: () async {
          myLog.log(address.toString());
          myLog.log(amount.toString());
          if (beforeCheckout != null && !await beforeCheckout!()) return;
          // Navigate to the CheckoutScreen
          // Navigator.push(
          //   context,
          //   MaterialPageRoute(
          //     builder: (context) => CheckoutScreen(

          //     ),
          //   ),
          // );
          Get.defaultDialog(
            textConfirm: 'Proceed',
            textCancel: 'No, Use My Current Location',
            title: 'Confirm Address',
            content: Text(
                'We Will Deliver your order to this address.\n\n$address \n Confirm To CheckOut',
                textAlign: TextAlign.center),
            onCancel: () async {
              AlertInfo.show(
                  context: context,
                  text: 'We\'re Fetching Your Current Location...',
                  duration: 5);
              await checkoutController.detectLocation();
              if (checkoutController.hasLocation) {
                // onLocationDetected(checkoutController.currentLocation.value!);

                final location = await LocationService.getCurrentLocation();

                if (location != null) {
                  print(location
                      .fullAddress); // "12 Allen Ave, Ikeja, Lagos, Nigeria"
                  print(location.latitude); // 6.5944
                  print(location.longitude); // 3.3583
                  print(location.state); // "Lagos"
                  print(location.city); // "Ikeja"

                  Get.defaultDialog(
                    title: 'Location Detected',
                    content: Text(
                        'We detected your location as:\n\n${location.fullAddress}\n\nDo you want to use this address for delivery?',
                        textAlign: TextAlign.center),
                    textConfirm: 'Yes, Use This Location',
                    textCancel: 'No, Enter Manually',
                    onConfirm: () async {
                      Navigator.pop(context); // Close the dialog

                      OverlayLoadingProgress.start(
                          circularProgressColor: Colors.amber);
                      final saved = await checkoutController
                          .saveDetectedLocationAsAddress(location);
                      OverlayLoadingProgress.stop();

                      // Only fall back to manual entry when the location
                      // genuinely cannot be used. Choosing "use my current
                      // location" and then being sent to type an address
                      // is the worst of both, so the reasons that trigger
                      // it are now narrow and named -- an unmatched LGA no
                      // longer counts, it just saves without one.
                      if (!saved.ok) {
                        Get.snackbar(
                          'Address Needed',
                          saved.reason ??
                              'We could not use your current location. '
                                  'Please enter your address manually.',
                          backgroundColor: Colors.red,
                          colorText: Colors.white,
                          duration: const Duration(seconds: 5),
                        );
                        await Get.to(() => CheckoutAddressChangeScreen(),
                            arguments: {'isFromProfile': true});
                        await onAddressChanged?.call();
                        return;
                      }

                      // The detected address is saved and selected, so go
                      // straight to payment with it.
                      await onAddressChanged?.call(preferId: saved.addressId);

                      final pinToken = await showPinVerificationDialog(context);
                      if (pinToken.isEmpty) return;

                      //final success =
                      await checkoutController.createOrder(audio);
                      //if (success && context.mounted) Get.back();
                    },
                    onCancel: () async {
                      // Get.defaultDialog's cancel button calls back() itself
                      // right after this runs. Popping here as well and
                      // pushing straight away meant that back() closed the
                      // address screen the moment it opened. So let GetX
                      // close the dialog, then open the screen.
                      await Future.delayed(Duration.zero);
                      await Get.to(() => CheckoutAddressChangeScreen(),
                          arguments: {'isFromProfile': true});
                      await onAddressChanged?.call();
                    },
                  );
                }
              }
              // Navigator.pop(context); // Close the dialog
              // final pinToken = await showPinVerificationDialog(context);
              // if (pinToken.isEmpty) return;

              // //final success =
              // await checkoutController.createOrder(audio);
              //  Get.back(); // Close the dialog
            },
            onConfirm: () async {
              Navigator.pop(context); // Close the dialog
              final pinToken = await showPinVerificationDialog(context);
              if (pinToken.isEmpty) return;

              //final success =
              await checkoutController.createOrder(audio);
              //if (success && context.mounted) Get.back();
              //  checkoutController.initializeCheckout(amount);
              // checkoutController.createOrder(audio);
              print('paystack calling here');
            },
          );
          // final pinToken = await showPinVerificationDialog(context);
          // if (pinToken.isEmpty) return;

          // //final success =
          // await checkoutController.createOrder(audio);
          // //if (success && context.mounted) Get.back();
          //  checkoutController.initializeCheckout(amount);
          // checkoutController.createOrder(audio);
          print('paystack calling here');
        },
        style: ElevatedButton.styleFrom(
          backgroundColor: color ?? const Color(0xFFFF9800),
          foregroundColor: Colors.black,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          elevation: 0,
        ),
        child: Text(
          title,
          style: TextStyle(
            fontSize: 14,
            fontFamily: 'Poppins',
            fontWeight: FontWeight.w400,
            color: Colors.white,
          ),
        ),
      ),
    );
  }

  /// Opens the device location settings screen.
  static Future<void> openSettings() => Geolocator.openLocationSettings();
}
