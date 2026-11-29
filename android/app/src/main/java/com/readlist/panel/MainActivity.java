package com.readlist.panel;

import android.app.KeyguardManager;
import android.content.Context;
import android.content.Intent;
import android.content.pm.FeatureInfo;
import android.content.pm.PackageInfo;
import android.content.pm.PackageManager;
import android.hardware.biometrics.BiometricManager;
import android.hardware.biometrics.BiometricPrompt;
import android.net.ConnectivityManager;
import android.net.Network;
import android.net.NetworkCapabilities;
import android.net.Uri;
import android.os.Build;
import android.os.CancellationSignal;
import android.provider.Settings;

import androidx.annotation.NonNull;
import androidx.core.content.FileProvider;

import com.readlist.panel.ext.ExtensionBridge;

import java.io.File;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

import io.flutter.embedding.android.FlutterFragmentActivity;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodChannel;

// FlutterFragmentActivity (with the AppCompat theme in styles.xml) is kept
// from the app-lock days; it works the same as FlutterActivity without it.
public class MainActivity extends FlutterFragmentActivity {
    private static final String CHANNEL = "com.readlist.panel/updater";

    @Override
    public void configureFlutterEngine(@NonNull FlutterEngine flutterEngine) {
        super.configureFlutterEngine(flutterEngine);
        // Mihon extension APKs, run natively (see android/app/src/main/kotlin).
        ExtensionBridge extensions = new ExtensionBridge(this);
        extensions.register(flutterEngine.getDartExecutor().getBinaryMessenger());
        extensions.warmUp();
        new MethodChannel(flutterEngine.getDartExecutor().getBinaryMessenger(), CHANNEL)
                .setMethodCallHandler((call, result) -> {
                    try {
                        switch (call.method) {
                            case "appVersion": {
                                PackageInfo info = getPackageManager()
                                        .getPackageInfo(getPackageName(), 0);
                                result.success(info.versionName);
                                break;
                            }
                            case "updateDir": {
                                File dir = new File(getCacheDir(), "updates");
                                //noinspection ResultOfMethodCallIgnored
                                dir.mkdirs();
                                result.success(dir.getAbsolutePath());
                                break;
                            }
                            case "extensionDir": {
                                File dir = new File(getCacheDir(), "extensions");
                                //noinspection ResultOfMethodCallIgnored
                                dir.mkdirs();
                                result.success(dir.getAbsolutePath());
                                break;
                            }
                            case "installedExtensions": {
                                result.success(installedExtensions());
                                break;
                            }
                            case "uninstallPackage": {
                                String pkg = call.argument("package");
                                startActivity(new Intent(Intent.ACTION_DELETE,
                                        Uri.parse("package:" + pkg))
                                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
                                result.success(null);
                                break;
                            }
                            case "canInstall": {
                                result.success(Build.VERSION.SDK_INT < Build.VERSION_CODES.O
                                        || getPackageManager().canRequestPackageInstalls());
                                break;
                            }
                            case "openInstallSettings": {
                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                    startActivity(new Intent(
                                            Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                            Uri.parse("package:" + getPackageName())));
                                }
                                result.success(null);
                                break;
                            }
                            case "hasInternet": {
                                result.success(networkState() == NET_VALIDATED);
                                break;
                            }
                            case "networkState": {
                                result.success(networkState());
                                break;
                            }
                            case "hasDeviceCredential": {
                                KeyguardManager km = (KeyguardManager) getSystemService(Context.KEYGUARD_SERVICE);
                                result.success(km != null && km.isDeviceSecure());
                                break;
                            }
                            case "authenticateBiometric": {
                                String title = call.argument("title");
                                String subtitle = call.argument("subtitle");
                                authenticateBiometric(
                                        title != null ? title : "Unlock Incognito",
                                        subtitle != null ? subtitle : "Verify your fingerprint or device lock",
                                        result);
                                break;
                            }
                            case "installApk": {
                                String path = call.argument("path");
                                File apk = new File(path);
                                Uri uri = FileProvider.getUriForFile(
                                        this, getPackageName() + ".updates", apk);
                                Intent intent = new Intent(Intent.ACTION_VIEW)
                                        .setDataAndType(uri, "application/vnd.android.package-archive")
                                        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION
                                                | Intent.FLAG_ACTIVITY_NEW_TASK);
                                startActivity(intent);
                                result.success(null);
                                break;
                            }
                            default:
                                result.notImplemented();
                        }
                    } catch (Exception e) {
                        result.error("updater", e.getMessage(), null);
                    }
                });
    }

    /** Installed Mihon / Tachiyomi extensions: they declare the
     *  "tachiyomi.extension" feature in their manifest. */
    @SuppressWarnings("deprecation")
    private List<Map<String, Object>> installedExtensions() {
        List<Map<String, Object>> out = new ArrayList<>();
        PackageManager pm = getPackageManager();
        for (PackageInfo info : pm.getInstalledPackages(PackageManager.GET_CONFIGURATIONS)) {
            boolean isExtension = false;
            if (info.reqFeatures != null) {
                for (FeatureInfo f : info.reqFeatures) {
                    if ("tachiyomi.extension".equals(f.name)) {
                        isExtension = true;
                        break;
                    }
                }
            }
            if (!isExtension) continue;
            Map<String, Object> m = new HashMap<>();
            m.put("package", info.packageName);
            m.put("versionName", info.versionName == null ? "" : info.versionName);
            m.put("versionCode", Build.VERSION.SDK_INT >= Build.VERSION_CODES.P
                    ? info.getLongVersionCode() : (long) info.versionCode);
            out.add(m);
        }
        return out;
    }

    /** No network at all: the only answer that is trusted as "offline". */
    static final int NET_NONE = 0;
    /** A network that says it has internet, but Android hasn't confirmed it
     *  yet (or can't: private DNS, some carriers / Wi-Fi block its check).
     *  Dart then checks for itself instead of calling it offline. */
    static final int NET_UNVALIDATED = 1;
    /** A network Android confirmed reaches the internet. */
    static final int NET_VALIDATED = 2;

    @SuppressWarnings("deprecation")
    private int networkState() {
        ConnectivityManager cm = (ConnectivityManager) getSystemService(Context.CONNECTIVITY_SERVICE);
        if (cm == null) return NET_UNVALIDATED;
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            Network active = cm.getActiveNetwork();
            if (active == null) return NET_NONE;
            NetworkCapabilities caps = cm.getNetworkCapabilities(active);
            if (caps == null) return NET_UNVALIDATED;
            if (!caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)) {
                return NET_NONE;
            }
            return caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
                    ? NET_VALIDATED : NET_UNVALIDATED;
        }
        android.net.NetworkInfo info = cm.getActiveNetworkInfo();
        return info != null && info.isConnected() ? NET_UNVALIDATED : NET_NONE;
    }

    private static final int REQ_CREDENTIAL = 4401;
    private MethodChannel.Result pendingAuthResult;

    @SuppressWarnings("deprecation")
    private void authenticateBiometric(String title, String subtitle, MethodChannel.Result result) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            BiometricPrompt.Builder builder = new BiometricPrompt.Builder(this)
                    .setTitle(title)
                    .setSubtitle(subtitle);
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                builder.setAllowedAuthenticators(
                        BiometricManager.Authenticators.BIOMETRIC_STRONG
                                | BiometricManager.Authenticators.BIOMETRIC_WEAK
                                | BiometricManager.Authenticators.DEVICE_CREDENTIAL);
            } else {
                builder.setNegativeButton("Cancel", getMainExecutor(), (dialog, which) -> {
                    Map<String, Object> out = new HashMap<>();
                    out.put("ok", false);
                    out.put("error", "Authentication cancelled");
                    result.success(out);
                });
            }
            CancellationSignal signal = new CancellationSignal();
            builder.build().authenticate(signal, getMainExecutor(),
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
        KeyguardManager km = (KeyguardManager) getSystemService(Context.KEYGUARD_SERVICE);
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
        pendingAuthResult = result;
        startActivityForResult(intent, REQ_CREDENTIAL);
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        if (requestCode == REQ_CREDENTIAL && pendingAuthResult != null) {
            MethodChannel.Result res = pendingAuthResult;
            pendingAuthResult = null;
            Map<String, Object> out = new HashMap<>();
            out.put("ok", resultCode == RESULT_OK);
            if (resultCode != RESULT_OK) {
                out.put("error", "Authentication cancelled");
            }
            res.success(out);
            return;
        }
        super.onActivityResult(requestCode, resultCode, data);
    }
}
