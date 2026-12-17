import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:jara_market/screens/new_password_screen/new_password_screen.dart';
import 'package:jara_market/services/api_service.dart';

class OtpVerificationController extends GetxController {
ApiService apiService = ApiService(Duration(seconds: 60 * 5));
  RxBool isLoading = false.obs;
  RxBool showCountdown = false.obs;
  /// Bumped on each resend so the countdown widget restarts from the top.
  RxInt countdownRun = 0.obs;
TextEditingController otpController = TextEditingController();


  void startCountdown() {
    Future.delayed(const Duration(seconds: 2), () {
      
        showCountdown.value = true;
      
    });
  }



  Future<void> validateOtp(Map<String,dynamic> otpData) async {
    print(otpData);
      isLoading.value = true;


    try {
      // Non-consuming check: confirms the OTP is valid without burning it,
      // since the actual reset-password step still needs to validate (and
      // consume) it for real -- calling /validate-otp here would delete it
      // early and make the reset-password step always fail afterwards.
      final response = await apiService.checkOtp(otpData);


        isLoading.value = false;


      if (response.statusCode == 200 || response.statusCode == 201) {
        final otp = otpData['otp'];
        otpController.dispose();
        Navigator.pushReplacement(
          Get.context!,
          MaterialPageRoute(builder: (context) =>  NewPasswordScreen(email: otpData['email'], otp: otp,)),
        );
      } else {
        ScaffoldMessenger.of(Get.context!).showSnackBar(
          SnackBar(content: Text('OTP validation failed: ${response.body}')),
        );
      }
    } catch (e) {
      
        isLoading.value = false;
      
      ScaffoldMessenger.of(Get.context!).showSnackBar(
        SnackBar(content: Text('Error: $e')),
      );
    }
  }

  Future<void> resendOtp(Map<String,dynamic> resendData) async {
    try {
      // 

      // You might need to implement a resend OTP endpoint in your API service
      // For now, we'll use the login endpoint to trigger a new OTP
      // purpose=reset gets the short password-reset expiry on the backend.
      final response =
          await apiService.resendOtp({...resendData, 'purpose': 'reset'});

      // The backend answers 201 on success; treating only 200 as success
      // showed "Failed to resend code" for codes that had been sent.
      if (response.statusCode == 200 || response.statusCode == 201) {
        countdownRun.value++;
        ScaffoldMessenger.of(Get.context!).showSnackBar(
          const SnackBar(content: Text('A new code has been sent to your email.')),
        );
        startCountdown();
      } else {
        ScaffoldMessenger.of(Get.context!).showSnackBar(
          SnackBar(content: Text('Failed to resend code: ${response.body}')),
        );
      }
    } catch (e) {
      ScaffoldMessenger.of(Get.context!).showSnackBar(
        SnackBar(content: Text('Error: $e')),
      );
    }
  }

}