/*
 * Copyright (C) 2026 MufasaXz
 *
 * SPDX-License-Identifier: Apache-2.0
 */

package org.pipacore

import android.content.Context
import androidx.preference.PreferenceManager
import java.io.File
import java.io.IOException

object ChargingLimitUtils {

    /* 1: follow the levels of the thermal daemon, 0: ignore them */
    private const val PATH = "/sys/class/power_supply/battery/thermal_limit_enabled"

    private const val KEY_CHARGING_LIMIT = "charging_limit_enable"

    fun isSupported(): Boolean = FileUtils.fileExists(PATH)

    fun isEnabled(): Boolean = FileUtils.readOneLine(PATH)?.trim() != "0"

    /* Returns the state which the kernel really has afterwards */
    fun setEnabled(context: Context, enabled: Boolean): Boolean {
        if (write(enabled)) {
            PreferenceManager.getDefaultSharedPreferences(context)
                .edit().putBoolean(KEY_CHARGING_LIMIT, enabled).apply()
        }
        return isEnabled()
    }

    fun restore(context: Context) {
        val enabled = PreferenceManager.getDefaultSharedPreferences(context)
            .getBoolean(KEY_CHARGING_LIMIT, true)
        if (isSupported() && isEnabled() != enabled) write(enabled)
    }

    private fun write(enabled: Boolean): Boolean = try {
        File(PATH).writeText(if (enabled) "1" else "0")
        true
    } catch (e: IOException) {
        android.util.Log.e("ChargingLimitUtils", "Could not write $PATH", e)
        false
    }
}
