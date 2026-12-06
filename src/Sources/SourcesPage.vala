/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop Project
 */

/*
 * Oculus Desktop: manage where Software finds apps. The system-wide Flatpak remotes: Oculus Apps (preinstalled), and
 * Fedora Flatpaks, Flathub and FlatPark, which ship as definitions in /usr/share/oculus/remotes/ and are only added when
 * switched on here (or in Onboarding). Fedora, Flathub (filtered) and FlatPark hide the apps the image ships as RPMs
 * (/usr/share/oculus/filters/in-image-apps.filter); Flathub (all apps) doesn't. When an app is in several sources, Oculus
 * wins, then Fedora, then Flathub, then FlatPark. Also lists other system remotes (for example from a .flatpakref file),
 * and the apps hidden in Software. (Extra Codecs is a stub app in Software, and is offered in Onboarding.) Changes ask an administrator to authenticate.
 */
public class SoftwareSources.Plug : Switchboard.SettingsPage {
    private const string DEFINITIONS_DIR = "/usr/share/oculus/remotes";
    private const string FILTER_PATH = "/usr/share/oculus/filters/in-image-apps.filter";

    // Source ids; "flathub" and "flathub-all" are the same remote, with and without the filter
    private const string OCULUS = "oculus";
    private const string FEDORA = "fedora";
    private const string FLATHUB_FILTERED = "flathub";
    private const string FLATHUB_ALL = "flathub-all";
    private const string FLATPARK = "flatpark";

    private Gee.ArrayList<SourceRow> rows;
    private Gtk.ListBox sources_list;
    private Gtk.Label warning_label;
    private Gtk.Label error_label;
    private Granite.Box hidden_section;
    private Gtk.ListBox hidden_list;
    private Settings? appcenter_settings = null;
    private bool syncing = true;

    public Plug () {
        Object (
            title: _("Software Sources"),
            icon: new ThemedIcon ("system-software-install")
        );
    }

    construct {
        rows = new Gee.ArrayList<SourceRow> ();
        var os_name = Environment.get_os_info ("NAME") ?? "Oculus Desktop";

        sources_list = new Gtk.ListBox () {
            selection_mode = NONE
        };
        sources_list.add_css_class (Granite.STYLE_CLASS_RICH_LIST);

        add_source (OCULUS, "com.oculusdesktop.software", _("Oculus Apps"),
            _("Apps built and tested for %s.").printf (os_name), false);
        add_source (FEDORA, "oculus-source-fedora", _("Fedora Flatpaks"), _("Apps built and signed by the Fedora Project."), false);
        add_source (FLATHUB_FILTERED, "oculus-source-flathub", _("Flathub (filtered)"),
            _("Flathub apps, minus ones %s already includes.").printf (os_name), false);
        add_source (FLATHUB_ALL, "oculus-source-flathub", _("Flathub (all apps)"),
            _("Everything on Flathub, including apps that aren't reviewed by %s.").printf (os_name), false);
        add_source (FLATPARK, "oculus-source-flatpark", _("FlatPark"),
            _("Community catalog of vendor apps such as Chrome and Visual Studio Code, downloaded from the vendor's servers."), false);

        // Anything else configured system-wide (for example added from a .flatpakref file)
        try {
            var installation = new Flatpak.Installation.system ();
            foreach (var remote in installation.list_remotes ()) {
                var name = remote.get_name ();
                if (remote.get_noenumerate () || is_known_remote (name)) {
                    continue;
                }

                add_source (name, "system-software-install", remote.get_title () ?? name, remote.get_url () ?? "", true);
            }
        } catch (Error e) {
            warning ("Couldn't list Flatpak remotes: %s", e.message);
        }

        warning_label = new Gtk.Label (
            _("Apps from sources other than Oculus Apps aren't reviewed or supported by %s. Many are proprietary, and some are listed without their developer's approval. Software shows where each app comes from.").printf (os_name)
        ) {
            wrap = true,
            xalign = 0,
            margin_start = 12,
            margin_end = 12
        };
        warning_label.add_css_class (Granite.CssClass.DIM);
        warning_label.add_css_class (Granite.CssClass.SMALL);

        error_label = new Gtk.Label ("") {
            wrap = true,
            xalign = 0,
            visible = false,
            margin_start = 12,
            margin_end = 12
        };
        error_label.add_css_class (Granite.CssClass.ERROR);

        // Apps hidden from their page in Software, each with a button to show it again
        hidden_list = new Gtk.ListBox () {
            selection_mode = NONE
        };
        hidden_list.add_css_class (Granite.STYLE_CLASS_RICH_LIST);

        hidden_section = new Granite.Box (VERTICAL, SINGLE);
        hidden_section.append (new Granite.HeaderLabel (_("Hidden Apps")) { margin_start = 12 });
        hidden_section.append (hidden_list);

        var box = new Granite.Box (VERTICAL, SINGLE);
        box.append (new Granite.HeaderLabel (_("Sources")) { margin_start = 12 });
        box.append (sources_list);
        box.append (warning_label);
        box.append (error_label);
        box.append (hidden_section);

        child = new Gtk.ScrolledWindow () {
            child = box,
            hscrollbar_policy = NEVER
        };
        show_end_title_buttons = true;

        foreach (var row in rows) {
            connect_row (row);
        }

        var schema = SettingsSchemaSource.get_default ().lookup ("io.elementary.appcenter.settings", true);
        if (schema != null && schema.has_key ("hidden-apps")) {
            appcenter_settings = new Settings ("io.elementary.appcenter.settings");
            appcenter_settings.changed["hidden-apps"].connect (refresh_hidden);
        }
        refresh_hidden ();

        sync_state.begin ();
    }

    private void add_source (string id, string icon, string title, string subtitle, bool removable) {
        // A shipped source only appears when the image has its definition (or it is already configured)
        if (id != OCULUS && !removable) {
            var remote = remote_name (id);
            if (!FileUtils.test (definition_path (remote), FileTest.EXISTS) && !remote_exists (remote)) {
                return;
            }
        }

        var row = new SourceRow (id, icon, title, subtitle, removable);
        sources_list.append (row);
        rows.add (row);
    }

    private void connect_row (SourceRow row) {
        row.toggle.notify["active"].connect (() => {
            if (!syncing) {
                apply.begin (row, row.toggle.active);
            }
        });

        row.remove_requested.connect (() => remove_remote.begin (row));
    }

    private static bool is_known_remote (string name) {
        return name == "oculus" || name == "fedora" || name == "flathub" || name == "flatpark";
    }

    private static string remote_name (string id) {
        return id == FLATHUB_ALL ? "flathub" : id;
    }

    private static string definition_path (string remote) {
        return Path.build_filename (DEFINITIONS_DIR, remote + ".flatpakrepo");
    }

    // Higher wins when the same app is in several remotes: Oculus (Flatpak's default of 1), Fedora, Flathub, FlatPark
    private static int priority (string id) {
        switch (id) {
            case OCULUS:
                return 1;
            case FEDORA:
                return 0;
            case FLATPARK:
                return -2;
            default:
                return -1;
        }
    }

    private static bool uses_filter (string id) {
        return id != OCULUS && id != FLATHUB_ALL;
    }

    private static Flatpak.Remote? find_remote (Flatpak.Installation installation, string name) {
        try {
            foreach (var remote in installation.list_remotes ()) {
                if (remote.get_name () == name) {
                    return remote;
                }
            }
        } catch (Error e) {
            warning ("Couldn't list remotes: %s", e.message);
        }

        return null;
    }

    private static bool remote_exists (string name) {
        try {
            return find_remote (new Flatpak.Installation.system (), name) != null;
        } catch (Error e) {
            return false;
        }
    }

    private static bool is_enabled (Flatpak.Installation installation, string id) {
        var remote = find_remote (installation, remote_name (id));
        if (remote == null || remote.get_disabled ()) {
            return false;
        }

        var filtered = remote.get_filter () != null && remote.get_filter () != "";
        switch (id) {
            case FLATHUB_FILTERED:
                return filtered;
            case FLATHUB_ALL:
                return !filtered;
            default:
                return true;
        }
    }

    // Show what the system really has
    private async void sync_state () {
        try {
            var installation = new Flatpak.Installation.system ();
            foreach (var row in rows) {
                row.toggle.active = is_enabled (installation, row.id);
            }
        } catch (Error e) {
            warning ("Couldn't read the Flatpak system installation: %s", e.message);
        }

        syncing = false;
        update_warning ();
    }

    private async void apply (SourceRow row, bool on) {
        row.busy = true;
        error_label.visible = false;

        var failure = yield change_remote (row.id, on);

        if (failure != null) {
            show_error (row, failure);
        }

        // Reflect what actually happened, and keep the two Flathub rows exclusive
        syncing = true;
        try {
            var installation = new Flatpak.Installation.system ();
            foreach (var other in rows) {
                other.toggle.active = is_enabled (installation, other.id);
            }
        } catch (Error e) {
            warning ("Couldn't read the Flatpak system installation: %s", e.message);
        }
        syncing = false;

        row.busy = false;
        update_warning ();
    }

    // Removing a source only works while no app from it is installed: flatpak refuses otherwise, and the apps stay
    private async void remove_remote (SourceRow row) {
        row.busy = true;
        error_label.visible = false;

        string? failure = yield in_thread (() => {
            var installation = new Flatpak.Installation.system ();
            installation.remove_remote (row.id, null);
        });

        if (failure != null) {
            show_error (row, failure);
            row.busy = false;
            return;
        }

        sources_list.remove (row);
        rows.remove (row);
    }

    // Turns a remote on or off through libflatpak (the system helper asks for authorization). Returns an error message.
    private async string? change_remote (string id, bool on) {
        var name = remote_name (id);

        return yield in_thread (() => {
            var installation = new Flatpak.Installation.system ();
            var remote = find_remote (installation, name);

            if (!on) {
                if (remote == null) {
                    return;
                }

                if (name == "oculus") {
                    // The Oculus remote is part of the image, so it is disabled, not removed
                    remote.set_disabled (true);
                    installation.modify_remote (remote, null);
                } else {
                    installation.remove_remote (name, null);
                }

                return;
            }

            if (remote == null) {
                uint8[] contents;
                FileUtils.get_data (definition_path (name), out contents);
                remote = new Flatpak.Remote.from_file (name, new Bytes (contents));
                apply_filter (remote, id);
                apply_gpg_verify (remote, id);
                remote.set_prio (priority (id));
                installation.add_remote (remote, true, null);
                refresh_appstream (installation, name);
                return;
            }

            remote.set_disabled (false);
            apply_filter (remote, id);
            apply_gpg_verify (remote, id);
            if (is_known_remote (name)) {
                remote.set_prio (priority (id));
            }
            installation.modify_remote (remote, null);
            refresh_appstream (installation, name);
        });
    }

    // Software lists apps from the remote's AppStream catalog, which libflatpak doesn't download when a remote is
    // added or re-enabled. A failed refresh isn't fatal: the remote stays enabled and the catalog updates later.
    private static void refresh_appstream (Flatpak.Installation installation, string name) {
        try {
            installation.update_appstream_sync (name, null, null, null);
        } catch (Error e) {
            warning ("Couldn't refresh the catalog of %s: %s", name, e.message);
        }
    }

    // The definitions of Flathub and FlatPark carry a signing key, but libflatpak doesn't turn verification on from it.
    // Without gpg-verify an unprivileged user can't pull from the remote, so refreshing its catalog fails.
    private static void apply_gpg_verify (Flatpak.Remote remote, string id) {
        if (id != OCULUS && id != FEDORA) {
            remote.set_gpg_verify (true);
        }
    }

    private static void apply_filter (Flatpak.Remote remote, string id) {
        if (uses_filter (id) && FileUtils.test (FILTER_PATH, FileTest.EXISTS)) {
            remote.set_filter (FILTER_PATH);
        } else if (id != OCULUS) {
            remote.set_filter ("");
        }
    }

    private delegate void ThreadWork () throws Error;

    // libflatpak calls block (and wait for polkit), so they run off the main loop; returns an error message or null
    private async string? in_thread (owned ThreadWork work) {
        SourceFunc callback = in_thread.callback;
        string? failure = null;

        new Thread<void> ("software-sources", () => {
            try {
                work ();
            } catch (Error e) {
                failure = e.message;
            }

            Idle.add ((owned) callback);
        });

        yield;
        return failure;
    }

    private void show_error (SourceRow row, string failure) {
        warning ("Couldn't change %s: %s", row.id, failure);
        error_label.label = _("Couldn't change “%s”: %s").printf (row.title, failure);
        error_label.visible = true;
    }

    private void update_warning () {
        var shown = false;
        foreach (var row in rows) {
            if (row.id != OCULUS && row.toggle.active) {
                shown = true;
            }
        }
        warning_label.visible = shown;
    }

    private void refresh_hidden () {
        Gtk.Widget? widget;
        while ((widget = hidden_list.get_first_child ()) != null) {
            hidden_list.remove (widget);
        }

        var hidden = appcenter_settings != null ? appcenter_settings.get_strv ("hidden-apps") : new string[0];
        hidden_section.visible = hidden.length > 0;

        foreach (unowned var id in hidden) {
            var show_button = new Gtk.Button.with_label (_("Show")) {
                valign = CENTER
            };

            var row = new Adw.ActionRow () {
                title = id
            };
            row.add_suffix (show_button);
            hidden_list.append (row);

            var app_id = id;
            show_button.clicked.connect (() => {
                string[] remaining = {};
                foreach (unowned var other in appcenter_settings.get_strv ("hidden-apps")) {
                    if (other != app_id) {
                        remaining += other;
                    }
                }

                appcenter_settings.set_strv ("hidden-apps", remaining);
            });
        }
    }

    private class SourceRow : Granite.Box {
        public signal void remove_requested ();

        public string id { get; construct; }
        public string icon { get; construct; }
        public string title { get; construct; }
        public string subtitle { get; construct; }
        public bool removable { get; construct; }
        public Gtk.Switch toggle { get; private set; }
        public bool busy {
            set {
                spinner.spinning = value;
                spinner.visible = value;
                toggle.sensitive = !value;
                if (remove_button != null) {
                    remove_button.sensitive = !value;
                }
            }
        }

        private Gtk.Spinner spinner;
        private Gtk.Button? remove_button = null;

        public SourceRow (string id, string icon, string title, string subtitle, bool removable) {
            Object (
                id: id,
                icon: icon,
                title: title,
                subtitle: subtitle,
                removable: removable,
                orientation: Gtk.Orientation.HORIZONTAL
            );
        }

        construct {
            var image = new Gtk.Image.from_icon_name (icon) {
                icon_size = Gtk.IconSize.LARGE
            };

            toggle = new Gtk.Switch () {
                valign = CENTER
            };
            toggle.update_property_value ({ LABEL }, { title });

            spinner = new Gtk.Spinner () {
                valign = CENTER,
                visible = false
            };

            var label = new Granite.HeaderLabel (title) {
                hexpand = true,
                mnemonic_widget = toggle,
                secondary_text = subtitle
            };

            child_spacing = HALF;
            append (image);
            append (label);
            append (spinner);

            if (removable) {
                remove_button = new Gtk.Button.from_icon_name ("edit-delete-symbolic") {
                    tooltip_text = _("Remove source"),
                    valign = CENTER
                };
                remove_button.add_css_class (Granite.STYLE_CLASS_FLAT);
                remove_button.clicked.connect (() => remove_requested ());
                append (remove_button);
            }

            append (toggle);
        }
    }
}
