package com.readlist.panel;

import android.app.Activity;
import android.app.KeyguardManager;
import android.content.Context;
import android.content.Intent;
import android.hardware.biometrics.BiometricManager;
import android.hardware.biometrics.BiometricPrompt;
import android.os.Build;
import android.os.CancellationSignal;

import java.util.HashMap;
import java.util.Map;

import io.flutter.plugin.common.MethodChannel;

/** Incognito unlock: a biometric prompt, or the phone's PIN / pattern / password. */
final class DeviceAuth {
    private static final int REQ_CREDENTIAL = 4401;

    private final Activity activity;
    private MethodChannel.Result pending;

    DeviceAuth(Activity activity) {
        this.activity = activity;
    }

    /** Whether a screen lock is set (biometrics can't be enrolled without one). */
    boolean hasCredential() {
        KeyguardManager km = (KeyguardManager) activity.getSystemService(Context.KEYGUARD_SERVICE);
        return km != null && km.isDeviceSecure();
    }

    @SuppressWarnings("deprecation")
    void authenticate(String title, String subtitle, MethodChannel.Result result) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            BiometricPrompt.Builder builder = new BiometricPrompt.Builder(activity)
                    .setTitle(title)
                    .setSubtitle(subtitle);
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                builder.setAllowedAuthenticators(
                        BiometricManager.Authenticators.BIOMETRIC_STRONG
                                | BiometricManager.Authenticators.BIOMETRIC_WEAK
                                | BiometricManager.Authenticators.DEVICE_CREDENTIAL);
            } else {
                builder.setNegativeButton("Cancel", activity.getMainExecutor(), (dialog, which) -> {
                    Map<String, Object> out = new HashMap<>();
                    out.put("ok", false);
                    out.put("error", "Authentication cancelled");
                    result.success(out);
                });
            }
            CancellationSignal signal = new CancellationSignal();
            builder.build().authenticate(signal, activity.getMainExecutor(),
                    new BiometricPrompt.AuthenticationCallback() {
                        @Override
                        public void onAuthenticationSucceeded(BiometricPrompt.AuthenticationResult authResult) {
                            Map<String, Object> out = new HashMap<>();
                            out.put("ok", true);
                            result.success(out);
                        }

                        @Override
                        public void onAuthenticationError(int errorCode, CharSequence errString) {
                            // If biometrics are unavailable on API 28-29, try device credential.
                            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R &&
                                    (errorCode == BiometricPrompt.BIOMETRIC_ERROR_NO_BIOMETRICS ||
                                     errorCode == BiometricPrompt.BIOMETRIC_ERROR_HW_NOT_PRESENT)) {
                                launchDeviceCredential(title, subtitle, result);
                                return;
                            }
                            Map<String, Object> out = new HashMap<>();
                            out.put("ok", false);
                            out.put("unavailable",
                                    errorCode == BiometricPrompt.BIOMETRIC_ERROR_NO_BIOMETRICS ||
                                    errorCode == BiometricPrompt.BIOMETRIC_ERROR_HW_NOT_PRESENT);
                            out.put("error", errString != null ? errString.toString() : "Authentication failed");
                            result.success(out);
                        }
                    });
            return;
        }
        launchDeviceCredential(title, subtitle, result);
    }

    @SuppressWarnings("deprecation")
    private void launchDeviceCredential(String title, String subtitle, MethodChannel.Result result) {
        KeyguardManager km = (KeyguardManager) activity.getSystemService(Context.KEYGUARD_SERVICE);
        if (km == null || !km.isDeviceSecure()) {
            Map<String, Object> out = new HashMap<>();
            out.put("ok", false);
            out.put("unavailable", true);
            out.put("error", "No fingerprint or screen lock configured on this device");
            result.success(out);
            return;
        }
        Intent intent = km.createConfirmDeviceCredentialIntent(title, subtitle);
        if (intent == null) {
            Map<String, Object> out = new HashMap<>();
            out.put("ok", false);
            out.put("unavailable", true);
            out.put("error", "Device authentication is unavailable");
            result.success(out);
            return;
        }
        pending = result;
        activity.startActivityForResult(intent, REQ_CREDENTIAL);
    }

    /** True when [requestCode] was ours (the screen-lock prompt finished). */
    boolean onActivityResult(int requestCode, int resultCode) {
        if (requestCode != REQ_CREDENTIAL || pending == null) return false;
        MethodChannel.Result res = pending;
        pending = null;
        Map<String, Object> out = new HashMap<>();
        out.put("ok", resultCode == Activity.RESULT_OK);
        if (resultCode != Activity.RESULT_OK) {
            out.put("error", "Authentication cancelled");
        }
        res.success(out);
        return true;
    }
}
