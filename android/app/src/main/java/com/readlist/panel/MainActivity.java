package com.readlist.panel;

import android.content.Intent;
import android.content.pm.FeatureInfo;
import android.content.pm.PackageInfo;
import android.content.pm.PackageManager;
import android.net.Uri;
import android.os.Build;
import android.provider.Settings;

import androidx.annotation.NonNull;
import androidx.core.content.FileProvider;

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

    private final DeviceAuth deviceAuth = new DeviceAuth(this);

    @Override
    public void configureFlutterEngine(@NonNull FlutterEngine flutterEngine) {
        super.configureFlutterEngine(flutterEngine);
        // The extension host is sideload-only. Reflection keeps the Play
        // variant free of the extension runtime and its dependencies.
        registerSideloadExtensionBridge(flutterEngine);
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
                                result.success(NetworkState.of(this) == NetworkState.VALIDATED);
                                break;
                            }
                            case "networkState": {
                                result.success(NetworkState.of(this));
                                break;
                            }
                            case "hasDeviceCredential": {
                                result.success(deviceAuth.hasCredential());
                                break;
                            }
                            case "authenticateBiometric": {
                                String title = call.argument("title");
                                String subtitle = call.argument("subtitle");
                                deviceAuth.authenticate(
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

    private void registerSideloadExtensionBridge(@NonNull FlutterEngine engine) {
        if ("play".equals(BuildConfig.FLAVOR)) return;
        try {
            Class<?> bridgeClass = Class.forName("com.readlist.panel.ext.ExtensionBridge");
            Object bridge = bridgeClass.getConstructor(android.content.Context.class)
                    .newInstance(this);
            java.lang.reflect.Method register = bridgeClass.getMethod(
                    "register", io.flutter.plugin.common.BinaryMessenger.class);
            register.invoke(bridge, engine.getDartExecutor().getBinaryMessenger());
            bridgeClass.getMethod("warmUp").invoke(bridge);
        } catch (ClassNotFoundException ignored) {
            // Expected in the Play variant.
        } catch (ReflectiveOperationException ignored) {
            // A sideload build without the optional bridge still opens safely.
        }
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        if (!deviceAuth.onActivityResult(requestCode, resultCode)) {
            super.onActivityResult(requestCode, resultCode, data);
        }
    }
}
