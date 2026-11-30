package com.readlist.panel;

import android.content.Context;
import android.net.ConnectivityManager;
import android.net.Network;
import android.net.NetworkCapabilities;
import android.os.Build;

/** What Android says about the active network (see the Dart ConnectivityService). */
final class NetworkState {
    private NetworkState() {}

    /** No network at all: the only answer that is trusted as "offline". */
    static final int NONE = 0;
    /** A network that says it has internet, but Android hasn't confirmed it
     *  yet (or can't: private DNS, some carriers / Wi-Fi block its check).
     *  Dart then checks for itself instead of calling it offline. */
    static final int UNVALIDATED = 1;
    /** A network Android confirmed reaches the internet. */
    static final int VALIDATED = 2;

    @SuppressWarnings("deprecation")
    static int of(Context context) {
        ConnectivityManager cm = (ConnectivityManager) context.getSystemService(Context.CONNECTIVITY_SERVICE);
        if (cm == null) return UNVALIDATED;
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            Network active = cm.getActiveNetwork();
            if (active == null) return NONE;
            NetworkCapabilities caps = cm.getNetworkCapabilities(active);
            if (caps == null) return UNVALIDATED;
            if (!caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)) {
                return NONE;
            }
            return caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
                    ? VALIDATED : UNVALIDATED;
        }
        android.net.NetworkInfo info = cm.getActiveNetworkInfo();
        return info != null && info.isConnected() ? UNVALIDATED : NONE;
    }
}
