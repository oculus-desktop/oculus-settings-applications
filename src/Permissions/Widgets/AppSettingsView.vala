/*
* Copyright 2020-2024 elementary, Inc. (https://elementary.io)
*
* This program is free software; you can redistribute it and/or
* modify it under the terms of the GNU General Public
* License as published by the Free Software Foundation; either
* version 3 of the License, or (at your option) any later version.
*
* This program is distributed in the hope that it will be useful,
* but WITHOUT ANY WARRANTY; without even the implied warranty of
* MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
* General Public License for more details.
*
* You should have received a copy of the GNU General Public
* License along with this program; if not, write to the
* Free Software Foundation, Inc., 51 Franklin Street, Fifth Floor,
* Boston, MA 02110-1301 USA
*
* Authored by: Marius Meisenzahl <mariusmeisenzahl@gmail.com>
*/

public class Permissions.Widgets.AppSettingsView : Switchboard.SettingsPage {
    public Backend.App? selected_app { get; set; default = null; }

    private const string BACKGROUND_TABLE = "background";
    private const string BACKGROUND_ID = "background";
    private const string LOCATION_TABLE = "location";
    private const string LOCATION_ID = "location";
    private const string NOTIFICATIONS_TABLE = "notifications";
    private const string NOTIFICATION_ID = "notification";
    private const string SCREENSHOT_TABLE = "screenshot";
    private const string SCREENSHOT_ID = "screenshot";
    private const string WALLPAPER_TABLE = "wallpaper";
    private const string WALLPAPER_ID = "wallpaper";

    private string location_timestamp = "0";

    private Gtk.ListBox sandbox_box;
    private Gtk.ListBox permission_box;
    private Gtk.Button reset_button;
    private Gtk.Box graphics_section;
    private Granite.HeaderLabel graphics_header;
    private Granite.HeaderLabel sandbox_header;
    private Adw.ActionRow graphics_current_row;
    private Adw.ComboRow graphics_plugged_in_row;
    private Adw.ComboRow graphics_battery_row;
    private bool updating_graphics = false;
    private PermissionSettingsWidget background_row;
    private PermissionSettingsWidget notifications_row;
    private PermissionSettingsWidget location_row;
    private PermissionSettingsWidget screenshot_row;
    private PermissionSettingsWidget wallpaper_row;

    construct {
        // Shown only until an app is selected, or when there are none
        title = _("Permissions");
        icon = new ThemedIcon ("application-default-icon");
        description = _("Choose what apps can reach on this computer.");

        notify["selected-app"].connect (update_view);

        permission_box = new Gtk.ListBox () {
            hexpand = true,
            selection_mode = NONE
        };
        permission_box.add_css_class ("boxed-list");
        permission_box.add_css_class (Granite.STYLE_CLASS_RICH_LIST);

        sandbox_box = new Gtk.ListBox () {
            hexpand = true,
            selection_mode = NONE
        };
        sandbox_box.add_css_class ("boxed-list");
        sandbox_box.add_css_class (Granite.STYLE_CLASS_RICH_LIST);

        sandbox_header = new Granite.HeaderLabel (_("Advanced System Access")) {
            halign = FILL,
            mnemonic_widget = sandbox_box,
            secondary_text = _("Access to system features can be restricted to make apps more secure, but some apps may not function properly without it")
        };

        reset_button = new Gtk.Button.with_label (_("Reset to Defaults")) {
            halign = END
        };

        build_graphics_section ();

        var box = new Gtk.Box (VERTICAL, 12);
        box.append (permission_box);
        box.append (sandbox_header);
        box.append (sandbox_box);
        box.append (graphics_section);
        box.append (reset_button);

        child = box;
        show_end_title_buttons = true;

        update_view ();

        permission_box.row_activated.connect ((row) => {
            if (row is PermissionSettingsWidget) {
                row.active = !row.active;
            }
        });

        sandbox_box.row_activated.connect ((row) => {
            if (row is PermissionSettingsWidget) {
                row.active = !row.active;
            }
        });

        reset_button.clicked.connect (() => {
            if (selected_app != null) {
                selected_app.reset_settings_to_standard ();
                update_view ();
            }
        });
    }

    // Graphics card choices, only shown on computers with two graphics cards (for example NVIDIA Optimus laptops)
    private void build_graphics_section () {
        graphics_current_row = new Adw.ActionRow () {
            title = _("Currently Uses")
        };

        graphics_plugged_in_row = new Adw.ComboRow () {
            title = _("When Plugged In")
        };

        graphics_battery_row = new Adw.ComboRow () {
            title = _("On Battery")
        };

        var graphics_box = new Gtk.ListBox () {
            hexpand = true,
            selection_mode = NONE
        };
        graphics_box.add_css_class ("boxed-list");
        graphics_box.append (graphics_current_row);
        graphics_box.append (graphics_plugged_in_row);
        graphics_box.append (graphics_battery_row);

        graphics_header = new Granite.HeaderLabel (_("Graphics")) {
            halign = FILL,
            mnemonic_widget = graphics_box
        };

        graphics_section = new Gtk.Box (VERTICAL, 6) {
            visible = false
        };
        graphics_section.append (graphics_header);
        graphics_section.append (graphics_box);

        graphics_plugged_in_row.notify["selected"].connect (save_graphics_choices);
        graphics_battery_row.notify["selected"].connect (save_graphics_choices);
        Backend.GpuSettings.get_default ().changed.connect (update_graphics);
    }

    private const string[] GRAPHICS_CHOICES = { "default", "integrated", "discrete" };

    private void update_graphics () {
        var gpu = Backend.GpuSettings.get_default ();
        graphics_section.visible = selected_app != null && gpu.available;
        if (!graphics_section.visible) {
            return;
        }

        updating_graphics = true;

        if (selected_app.is_game) {
            graphics_header.secondary_text = _("Choose which graphics card this game uses. This applies when opening the game also starts Steam or Lutris; if it is already running, the game uses the same card as it does.");
        } else if (selected_app.id == "com.valvesoftware.Steam" || selected_app.id == "net.lutris.Lutris" || selected_app.id == "com.epicgames.launcher") {
            graphics_header.secondary_text = _("Choose which graphics card this app and its games use. A change applies the next time the app starts.");
        } else {
            graphics_header.secondary_text = _("Choose which graphics card this app uses. This only applies when the app is opened from the dock or the Applications menu; apps started any other way, such as from a terminal or at login, use their default.");
        }

        var integrated_name = gpu.get_gpu_name (true);
        var discrete_name = gpu.get_gpu_name (false);
        // The first entry says what "default" means for this app, so it is never a bare "Default"
        var default_name = selected_app.prefers_nondefault_gpu ? discrete_name : integrated_name;

        string[] names = { _("Default (%s)").printf (default_name), integrated_name, discrete_name };
        set_names (graphics_plugged_in_row, names);
        set_names (graphics_battery_row, names);

        var choices = gpu.get_choices (selected_app.id);
        graphics_plugged_in_row.selected = choice_to_index (choices[0]);
        graphics_battery_row.selected = choice_to_index (choices[1]);

        var in_use = gpu.get_gpu_name (gpu.use_default_gpu (selected_app.id, selected_app.prefers_nondefault_gpu));
        graphics_current_row.subtitle = gpu.on_battery
            ? _("%s, because the computer is running on battery").printf (in_use)
            : _("%s, because the computer is plugged in").printf (in_use);

        updating_graphics = false;
    }

    // Saving a choice updates the rows while their selection is still changing: replacing a model that
    // already says the same would free the selection object that is emitting the change
    private static void set_names (Adw.ComboRow row, string[] names) {
        var current = row.model as Gtk.StringList;
        if (current != null && current.get_string (0) == names[0] && current.get_string (1) == names[1]
            && current.get_string (2) == names[2]) {
            return;
        }
        row.model = new Gtk.StringList (names);
    }

    private uint choice_to_index (string choice) {
        for (uint i = 0; i < GRAPHICS_CHOICES.length; i++) {
            if (GRAPHICS_CHOICES[i] == choice) {
                return i;
            }
        }

        return 0;
    }

    private void save_graphics_choices () {
        if (updating_graphics || selected_app == null) {
            return;
        }

        var plugged_in = GRAPHICS_CHOICES[uint.min (graphics_plugged_in_row.selected, 2)];
        var battery = GRAPHICS_CHOICES[uint.min (graphics_battery_row.selected, 2)];
        Backend.GpuSettings.get_default ().set_choices (selected_app.id, plugged_in, battery);
    }

    private void update_view () {
        permission_box.remove_all ();
        sandbox_box.remove_all ();
        update_graphics ();

        // A game has no sandbox or permissions of its own
        var sandboxed = selected_app == null || !selected_app.is_game;
        permission_box.visible = sandboxed;
        sandbox_header.visible = sandboxed;
        sandbox_box.visible = sandboxed;
        reset_button.visible = sandboxed;

        if (selected_app == null) {
            sensitive = false;
            return;
        }

        var should_enable_reset = false;
        selected_app.settings.foreach ((settings) => {
            string description = "Unknown";
            string icon_name = "image-missing";

            switch (settings.context) {
                case "filesystems=home":
                    description = _("Including all documents, downloads, music, pictures, videos, and any hidden folders.");
                    icon_name = "user-home";
                    break;
                case "filesystems=host":
                    description = _("Including everyone's Home folders, but not including system internals.");
                    icon_name = "drive-harddisk";
                    break;
                case "devices=all":
                    description = _("Manage all connected devices, such as webcams, microphones, and USB devices.");
                    icon_name = "camera-web";
                    break;
                case "shared=network":
                    description = _("Connect to the Internet and local networks.");
                    icon_name = "preferences-system-network";
                    break;
                case "features=bluetooth":
                    description = _("Manage Bluetooth devices including pairing, unpairing, and discovery.");
                    icon_name = "bluetooth";
                    break;
                case "sockets=cups":
                    description = _("Manage printers and see the print queue.");
                    icon_name = "printer";
                    break;
                case "sockets=ssh-auth":
                    description = _("Connect to other devices on the network via SSH.");
                    icon_name = "utilities-terminal";
                    break;
                case "hidraw=vr":
                    description = _("Use the controllers, trackers and dongles of VR hardware.");
                    icon_name = "input-gaming";
                    break;
                case "devices=dri":
                    description = _("Accelerate graphical output.");
                    icon_name = "application-x-firmware";
                    break;
            }

            var override_row = new PermissionSettingsWidget (
                Backend.App.permission_names[settings.context],
                description,
                icon_name
            );

            settings.bind_property ("enabled", override_row, "active", SYNC_CREATE | BIDIRECTIONAL);
            settings.notify["enabled"].connect (() => {
                    change_permission_settings (settings);
            });

            if (settings.enabled != settings.standard) {
                should_enable_reset = true;
            }

            sandbox_box.append (override_row);
        });

        if (selected_app.is_game) {
            sensitive = true;
            update_property (Gtk.AccessibleProperty.LABEL, _("%s settings").printf (selected_app.name), -1);
            title = selected_app.name;
            description = _("Choose which graphics card %s uses.").printf (Markup.escape_text (selected_app.name));
            icon = selected_app.icon;
            return;
        }

        var permission_store = PermissionStore.get_default ();

        background_row = new PermissionSettingsWidget (
            _("Background Activity"),
            _("Perform tasks and use system resources while its window is closed."),
            "permissions-background"
        );

        background_row.notify["active"].connect (() => {
            string[] permissions = { background_row.active ? "yes" : "no" };
            permission_store.set_permission (BACKGROUND_TABLE, BACKGROUND_ID, selected_app.id, permissions);
        });

        location_row = new PermissionSettingsWidget (
            _("Location Services"),
            _("Determine the location of this device."),
            "find-location"
        );

        location_row.notify["active"].connect (() => {
            string[] permissions = {
                location_row.active ? "EXACT" : "NONE",
                location_timestamp
            };
            permission_store.set_permission (LOCATION_TABLE, LOCATION_ID, selected_app.id, permissions);
        });

        notifications_row = new PermissionSettingsWidget (
            _("Notifications"),
            _("Send notification bubbles that may play sound and appear in Notification Center."),
            "permissions-notifications"
        );

        notifications_row.notify["active"].connect (() => {
            string[] permissions = { notifications_row.active ? "yes" : "no" };
            permission_store.set_permission (NOTIFICATIONS_TABLE, NOTIFICATION_ID, selected_app.id, permissions);
        });

        screenshot_row = new PermissionSettingsWidget (
            _("Screenshot"),
            _("Take pictures of the display without asking first."),
            "accessories-screenshot-tool"
        );

        screenshot_row.notify["active"].connect (() => {
            string[] permissions = { screenshot_row.active ? "yes" : "no" };
            permission_store.set_permission (SCREENSHOT_TABLE, SCREENSHOT_ID, selected_app.id, permissions);
        });

        wallpaper_row = new PermissionSettingsWidget (
            _("Wallpaper"),
            _("Set the wallpaper on the desktop and lock screen."),
            "preferences-desktop-wallpaper"
        );

        wallpaper_row.notify["active"].connect (() => {
            string[] permissions = { wallpaper_row.active ? "yes" : "no" };
            permission_store.set_permission (WALLPAPER_TABLE, WALLPAPER_ID, selected_app.id, permissions);
        });

        update_permissions.begin ();
        permission_store.notify["dbus"].connect (update_permissions);
        permission_store.changed.connect (update_permissions);

        sensitive = true;
        reset_button.sensitive = should_enable_reset;

        update_property (Gtk.AccessibleProperty.LABEL, _("%s permissions").printf (selected_app.name), -1);
        title = selected_app.name;
        description = _("Choose what %s can reach on this computer.").printf (Markup.escape_text (selected_app.name));
        icon = selected_app.icon;
    }

    private async void update_permissions () {
        if (selected_app == null || selected_app.is_game) {
            return;
        }

        var permission_store = PermissionStore.get_default ();
        if (permission_store.dbus == null) {
            permission_box.sensitive = false;
            return;
        }

        permission_box.sensitive = true;

        var background_permission = yield permission_store.get_permission (BACKGROUND_TABLE, BACKGROUND_ID, selected_app.id);
        if (background_permission[0] != null) {
            background_row.active = background_permission[0] == "yes";

            if (background_row.parent == null) {
                permission_box.append (background_row);
            }
        }

        var location_permission = yield permission_store.get_permission (LOCATION_TABLE, LOCATION_ID, selected_app.id);
        if (location_permission[0] != null) {
            // Values are usually EXACT or NONE, but safer to assume anything but NONE is active
            location_row.active = location_permission[0] != "NONE";
            location_timestamp = location_permission[1];

            if (location_row.parent == null) {
                permission_box.append (location_row);
            }
        }

        var notifications_permission = yield permission_store.get_permission (NOTIFICATIONS_TABLE, NOTIFICATION_ID, selected_app.id);
        if (notifications_permission[0] != null) {
            notifications_row.active = notifications_permission[0] == "yes";

            if (notifications_row.parent == null) {
                permission_box.append (notifications_row);
            }
        }

        var screenshot_permission = yield permission_store.get_permission (SCREENSHOT_TABLE, SCREENSHOT_ID, selected_app.id);
        if (screenshot_permission[0] != null) {
            screenshot_row.active = screenshot_permission[0] == "yes";

            if (screenshot_row.parent == null) {
                permission_box.append (screenshot_row);
            }
        }

        var wallpaper_permission = yield permission_store.get_permission (WALLPAPER_TABLE, WALLPAPER_ID, selected_app.id);
        if (wallpaper_permission[0] != null) {
            wallpaper_row.active = wallpaper_permission[0] == "yes";

            if (wallpaper_row.parent == null) {
                permission_box.append (wallpaper_row);
            }
        }

        permission_box.visible = permission_box.get_row_at_index (0) != null;
    }

    private void change_permission_settings (Backend.PermissionSettings settings) {
        if (selected_app == null) {
            return;
        }

        var should_enable_reset = false;
        for (var i = 0; i < selected_app.settings.length; i++) {
            var s = selected_app.settings.get (i);
            if (s.context == settings.context) {
                s.enabled = settings.enabled;

                if (settings.enabled != settings.standard) {
                    should_enable_reset = true;
                }

                break;
            }
        }

        selected_app.save_overrides ();

        reset_button.sensitive = should_enable_reset;
    }
}
