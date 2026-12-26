/*
 * Copyright (C) 2024 Paranoid Android
 * Copyright (C) 2026 LineageOS
 *
 * SPDX-License-Identifier: Apache-2.0
 */

package org.pipacore;

import android.util.Log;

public final class BypassChargingUtils {

    private static final String TAG = "BypassChargingUtils";

    /*
     * Stops charging the battery while USB keeps powering the tablet. Do not use
     * input_suspend, it cuts off USB so that the tablet drains the battery.
     */
    public static final String BYPASS_CHARGING_PATH =
            "/sys/class/power_supply/battery/battery_charging_enabled";

    public static final String KEY_BYPASS_CHARGING = "bypass_charging_enable";

    private BypassChargingUtils() {}

    public static boolean isSupported() {
        return FileUtils.fileExists(BYPASS_CHARGING_PATH);
    }

    public static boolean getCurrentHardwareState() {
        if (!isSupported()) return false;
        final String value = FileUtils.readOneLine(BYPASS_CHARGING_PATH);
        return value != null && "0".equals(value.trim());
    }

    public static void setEnabled(boolean enable) {
        if (!isSupported()) {
            Log.w(TAG, "setEnabled: sysfs node not found, ignoring");
            return;
        }
        final boolean ok = FileUtils.writeLine(BYPASS_CHARGING_PATH, enable ? "0" : "1");
        if (!ok) {
            Log.e(TAG, "setEnabled: failed to write to " + BYPASS_CHARGING_PATH);
        }
    }
}
