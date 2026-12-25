/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2025 Oculus Desktop
 */

/**
 * The graphics card each app should run on, chosen per app and separately for "plugged in" and "on battery".
 * Choices are "default" (follow the app's own PrefersNonDefaultGPU), "integrated" or "discrete" and are stored in
 * the io.elementary.settings-daemon.graphics schema, which the dock and the Applications menu read when they launch
 * an app. Only available on computers with more than one graphics card (switcheroo-control reports HasDualGpu).
 */
public class Permissions.Backend.GpuSettings : GLib.Object {
    private const string SCHEMA_ID = "io.elementary.settings-daemon.graphics";

    private static GpuSettings? instance = null;
    public static unowned GpuSettings get_default () {
        if (instance == null) {
            instance = new GpuSettings ();
        }

        return instance;
    }

    /** The power state or a stored choice changed. */
    public signal void changed ();

    public bool on_battery { get; private set; default = false; }

    /** True when there are two graphics cards to choose between and the daemon schema is installed. */
    public bool available { get; private set; default = false; }

    private GLib.Settings? settings = null;
    private DBusProxy? upower = null;
    private DBusProxy? switcheroo = null;

    private GpuSettings () {}

    private const string STATUS_PATH = "/run/oculus/gpu-mode.json";
    // Set by tests to use a file of their own
    public static string? status_path;
    private bool dual_gpu = false;
    private GLib.FileMonitor? status_monitor = null;

    private void update_available () {
        bool choice = true;
        try {
            string contents;
            GLib.FileUtils.get_contents (status_path ?? STATUS_PATH, out contents);
            choice = !contents.contains ("\"gpu_choice\":false");
        } catch (GLib.FileError e) {
            // No NVIDIA graphics: nothing limits the choice
        }

        var now = settings != null && dual_gpu && choice;
        if (now != available) {
            available = now;
            changed ();
        }
    }

    construct {
        var source = GLib.SettingsSchemaSource.get_default ();
        if (source != null && source.lookup (SCHEMA_ID, true) != null) {
            settings = new GLib.Settings (SCHEMA_ID);
            settings.changed["app-gpu"].connect (() => changed ());
        }

        try {
            switcheroo = new DBusProxy.for_bus_sync (
                BusType.SYSTEM, DBusProxyFlags.NONE, null,
                "net.hadess.SwitcherooControl", "/net/hadess/SwitcherooControl", "net.hadess.SwitcherooControl"
            );
            var dual = switcheroo.get_cached_property ("HasDualGpu");
            dual_gpu = dual != null && dual.get_boolean ();
        } catch (Error e) {
            debug ("switcheroo-control not available: %s", e.message);
        }

        // Choosing a GPU per app means nothing when NVIDIA draws everything or no monitor is on the integrated GPU
        try {
            status_monitor = GLib.File.new_for_path (status_path ?? STATUS_PATH).monitor_file (NONE);
            status_monitor.changed.connect (() => update_available ());
        } catch (Error e) {
            debug ("Cannot monitor %s: %s", status_path ?? STATUS_PATH, e.message);
        }
        update_available ();

        try {
            upower = new DBusProxy.for_bus_sync (
                BusType.SYSTEM, DBusProxyFlags.NONE, null,
                "org.freedesktop.UPower", "/org/freedesktop/UPower", "org.freedesktop.UPower"
            );
            update_on_battery ();
            upower.g_properties_changed.connect ((changed_properties) => {
                if (changed_properties.lookup_value ("OnBattery", null) != null) {
                    update_on_battery ();
                    changed ();
                }
            });
        } catch (Error e) {
            debug ("UPower not available, treating the computer as plugged in: %s", e.message);
        }
    }

    private void update_on_battery () {
        var value = upower.get_cached_property ("OnBattery");
        on_battery = value != null && value.get_boolean ();
    }

    /**
     * Short name of one of the two graphics cards: the default (integrated) one when use_default is true,
     * otherwise the other (discrete) one. Names are collapsed to "NVIDIA", "Intel" or "AMD".
     */
    public string get_gpu_name (bool use_default) {
        if (switcheroo == null) {
            return _("Default");
        }

        var gpus = switcheroo.get_cached_property ("GPUs");
        if (gpus == null) {
            return _("Default");
        }

        foreach (var gpu in gpus) {
            var is_default = gpu.lookup_value ("Default", null);
            var name = gpu.lookup_value ("Name", null);
            if (is_default == null || name == null || is_default.get_boolean () != use_default) {
                continue;
            }

            var gpu_name = name.get_string ();
            if (gpu_name.contains ("NVIDIA")) {
                return "NVIDIA";
            }

            if (gpu_name.contains ("Intel")) {
                return "Intel";
            }

            if (gpu_name.contains ("AMD")) {
                return "AMD";
            }

            return gpu_name;
        }

        return _("Default");
    }

    /** The stored choices of an app as {plugged in, on battery}; "default" where nothing is stored. */
    public string[] get_choices (string app_id) {
        string[] choices = { "default", "default" };
        if (settings == null) {
            return choices;
        }

        var entry = settings.get_value ("app-gpu").lookup_value (app_id, null);
        if (entry != null) {
            string plugged_in, battery;
            entry.get ("(ss)", out plugged_in, out battery);
            choices = { plugged_in, battery };
        }

        return choices;
    }

    public void set_choices (string app_id, string plugged_in, string battery) {
        if (settings == null) {
            return;
        }

        var builder = new VariantBuilder (new VariantType ("a{s(ss)}"));
        var current = settings.get_value ("app-gpu");
        for (size_t i = 0; i < current.n_children (); i++) {
            var entry = current.get_child_value (i);
            if (entry.get_child_value (0).get_string () != app_id) {
                builder.add_value (entry);
            }
        }

        // Nothing is stored for an app that follows its defaults in both power states
        if (plugged_in != "default" || battery != "default") {
            builder.add ("{s(ss)}", app_id, plugged_in, battery);
        }

        settings.set_value ("app-gpu", builder.end ());
    }

    /** Whether the app runs on the default (integrated) GPU in the current power state. */
    public bool use_default_gpu (string app_id, bool prefers_nondefault_gpu) {
        var choices = get_choices (app_id);
        switch (on_battery ? choices[1] : choices[0]) {
            case "integrated":
                return true;
            case "discrete":
                return false;
            default:
                return !prefers_nondefault_gpu;
        }
    }
}
