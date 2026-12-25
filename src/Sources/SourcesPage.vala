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
    // Set by tests to use definitions of their own
    public static string? definitions_dir;
    public static string? filter_path;

    // Source ids; "flathub" and "flathub-all" are the same remote, with and without the filter
    private const string OCULUS = "oculus";
    private const string FEDORA = "fedora";
    private const string FLATHUB_FILTERED = "flathub";
    private const string FLATHUB_ALL = "flathub-all";
    private const string FLATPARK = "flatpark";

    private Gee.ArrayList<SourceRow> rows;
    private Gtk.ListBox sources_list;
    private Gtk.ListBox other_list;
    private Granite.Box other_section;
    private Gtk.Label warning_label;
    private Gtk.Label error_label;
    private Granite.Box progress_box;
    private Gtk.Label progress_label;
    private Gtk.ProgressBar progress_bar;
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

        // Everything else: remotes added from a .flatpakrepo or .flatpakref file, or on the command line, for the whole
        // system or for this user only
        other_list = new Gtk.ListBox () {
            selection_mode = NONE
        };
        other_list.add_css_class (Granite.STYLE_CLASS_RICH_LIST);

        try {
            add_other_sources (new Flatpak.Installation.system (), false);
        } catch (Error e) {
            warning ("Couldn't read the Flatpak system installation: %s", e.message);
        }

        try {
            add_other_sources (new Flatpak.Installation.user (), true);
        } catch (Error e) {
            warning ("Couldn't read the Flatpak user installation: %s", e.message);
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

        // Shown while apps are being uninstalled or moved
        progress_label = new Gtk.Label ("") {
            xalign = 0,
            ellipsize = END
        };
        progress_bar = new Gtk.ProgressBar ();
        progress_box = new Granite.Box (VERTICAL, HALF) {
            visible = false,
            margin_start = 12,
            margin_end = 12
        };
        progress_box.append (progress_label);
        progress_box.append (progress_bar);

        // Apps hidden from their page in Software, each with a button to show it again
        hidden_list = new Gtk.ListBox () {
            selection_mode = NONE
        };
        hidden_list.add_css_class (Granite.STYLE_CLASS_RICH_LIST);

        hidden_section = new Granite.Box (VERTICAL, SINGLE);
        hidden_section.append (new Granite.HeaderLabel (_("Hidden Apps")) { margin_start = 12 });
        hidden_section.append (hidden_list);

        other_section = new Granite.Box (VERTICAL, SINGLE);
        other_section.append (new Granite.HeaderLabel (_("Other Sources")) { margin_start = 12 });
        other_section.append (other_list);
        update_other_visibility ();

        var box = new Granite.Box (VERTICAL, SINGLE);
        box.append (new Granite.HeaderLabel (_("Sources")) { margin_start = 12 });
        box.append (sources_list);
        box.append (progress_box);
        box.append (warning_label);
        box.append (error_label);
        box.append (other_section);
        box.append (hidden_section);

        child = box;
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
        if (id != OCULUS) {
            var remote = remote_name (id);
            if (!FileUtils.test (definition_path (remote), FileTest.EXISTS) && !remote_exists (remote)) {
                return;
            }
        }

        Flatpak.Installation installation;
        try {
            installation = new Flatpak.Installation.system ();
        } catch (Error e) {
            warning ("Couldn't read the Flatpak system installation: %s", e.message);
            return;
        }

        var row = new SourceRow (id, icon, title, subtitle, removable, installation);
        sources_list.append (row);
        rows.add (row);
    }

    private void add_other_sources (Flatpak.Installation installation, bool is_user) {
        try {
            foreach (var remote in installation.list_remotes ()) {
                var name = remote.get_name ();
                if (!is_user && is_known_remote (name)) {
                    continue;
                }

                var subtitle = is_user ? _("Only for you") : (remote.get_url () ?? "");
                var row = new SourceRow (
                    name, "system-software-install", remote.get_title () ?? name, subtitle, true, installation
                );
                other_list.append (row);
                rows.add (row);
            }
        } catch (Error e) {
            warning ("Couldn't list Flatpak remotes: %s", e.message);
        }
    }

    private void update_other_visibility () {
        other_section.visible = other_list.get_first_child () != null;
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
        return Path.build_filename (definitions_dir ?? DEFINITIONS_DIR, remote + ".flatpakrepo");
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

    private static bool is_enabled (SourceRow row) {
        var remote = find_remote (row.installation, row.removable ? row.id : remote_name (row.id));
        if (remote == null || remote.get_disabled ()) {
            return false;
        }

        if (row.removable) {
            return true;
        }

        var filtered = remote.get_filter () != null && remote.get_filter () != "";
        switch (row.id) {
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
        foreach (var row in rows) {
            row.toggle.active = is_enabled (row);
        }

        syncing = false;
        update_warning ();
    }

    private async void apply (SourceRow row, bool on) {
        row.busy = true;
        error_label.visible = false;

        string? failure = null;
        var plan = on ? new RemovalPlan () : yield confirm_removal (row, false);
        if (plan != null) {
            failure = yield change_remote (row, on, plan);
            finish_progress ();
        }

        if (failure != null) {
            show_error (row, failure);
        }

        // Reflect what actually happened (also when the user cancelled), and keep the two Flathub rows exclusive
        syncing = true;
        foreach (var other in rows) {
            other.toggle.active = is_enabled (other);
        }
        syncing = false;

        row.busy = false;
        update_warning ();
    }

    // The delete button: uninstalls what came from the source (after asking), then removes it
    private async void remove_remote (SourceRow row) {
        row.busy = true;
        error_label.visible = false;

        var plan = yield confirm_removal (row, true);
        if (plan == null) {
            row.busy = false;
            return;
        }

        var installation = row.installation;
        var name = row.id;
        string? failure = yield in_thread (() => {
            run_plan (installation, plan, report_progress);
            report_progress (_("Removing the source…"), 1);
            installation.remove_remote (name, null);
        });
        finish_progress ();

        if (failure != null) {
            show_error (row, failure);
            row.busy = false;
            return;
        }

        // The list wraps each SourceRow in a row of its own, and only that can be removed
        var list_row = (Gtk.ListBoxRow) row.get_parent ();
        ((Gtk.ListBox) list_row.get_parent ()).remove (list_row);
        rows.remove (row);
        update_other_visibility ();
        update_warning ();
    }

    // What taking a source away does to what is installed: its apps are uninstalled; the runtimes and extensions that
    // other apps need are moved to another enabled source that has them (reinstalled from there); what no other
    // source has is uninstalled, along with the apps from other sources that can't run without it.
    private class RemovalPlan {
        public Gee.ArrayList<string> app_names = new Gee.ArrayList<string> ();
        public Gee.ArrayList<string> dependent_names = new Gee.ArrayList<string> ();
        public Gee.ArrayList<string> uninstall_refs = new Gee.ArrayList<string> ();
        public Gee.HashMap<string, string> moves = new Gee.HashMap<string, string> (); // ref -> remote to reinstall from
        public Gee.TreeSet<string> target_titles = new Gee.TreeSet<string> ();
        public int unused = 0;

        public bool is_empty {
            get {
                return uninstall_refs.is_empty && moves.is_empty;
            }
        }
    }

    // The runtime, SDK and ref of a ref, from its metadata; empty when it can't be read
    private static Gee.ArrayList<string> needs_of (Flatpak.InstalledRef installed) {
        var needs = new Gee.ArrayList<string> ();
        try {
            var keyfile = new KeyFile ();
            var bytes = installed.load_metadata ();
            keyfile.load_from_bytes (bytes, KeyFileFlags.NONE);
            foreach (unowned var group in new string[] { "Application", "Runtime" }) {
                foreach (unowned var key in new string[] { "runtime", "sdk" }) {
                    if (keyfile.has_key (group, key)) {
                        needs.add (keyfile.get_string (group, key));
                    }
                }
            }
        } catch (Error e) {
            debug ("Couldn't read the metadata of %s: %s", installed.get_name (), e.message);
        }

        return needs;
    }

    // Whether `installed` (from another source) needs `candidate`: it names it as runtime or SDK, or the candidate is an
    // extension of its runtime or of itself (by name, like org.freedesktop.Platform.GL.default). `direct` is the first.
    private static bool depends_on (Flatpak.InstalledRef installed, Gee.List<string> needs, Flatpak.InstalledRef candidate, out bool direct) {
        direct = false;
        var wanted = "%s/%s/%s".printf (candidate.get_name (), candidate.get_arch (), candidate.get_branch ());
        foreach (var need in needs) {
            if (need == wanted) {
                direct = true;
                return true;
            }
        }

        if (installed.get_arch () != candidate.get_arch ()) {
            return false;
        }

        if (candidate.get_name ().has_prefix (installed.get_name () + ".")) {
            return true;
        }

        foreach (var need in needs) {
            var runtime = need.split ("/")[0];
            if (candidate.get_name ().has_prefix (runtime + ".")) {
                return true;
            }
        }

        return false;
    }

    // Another enabled source in the installation that has the same ref (the best by priority), or null
    private static Flatpak.Remote? find_alternative (Flatpak.Installation installation, string excluded, Flatpak.InstalledRef installed) {
        try {
            foreach (var remote in installation.list_remotes ()) {
                if (remote.get_name () == excluded || remote.get_disabled () || remote.get_noenumerate ()) {
                    continue;
                }

                try {
                    installation.fetch_remote_ref_sync (
                        remote.get_name (), installed.get_kind (), installed.get_name (), installed.get_arch (), installed.get_branch ()
                    );
                    return remote;
                } catch (Error e) {
                    // not there
                }
            }
        } catch (Error e) {
            warning ("Couldn't list remotes: %s", e.message);
        }

        return null;
    }

    private static RemovalPlan make_plan (Flatpak.Installation installation, string remote) throws Error {
        var plan = new RemovalPlan ();
        var from_here = new Gee.ArrayList<Flatpak.InstalledRef> ();
        var elsewhere = new Gee.ArrayList<Flatpak.InstalledRef> ();
        foreach (var installed in installation.list_installed_refs ()) {
            if (installed.get_origin () == remote) {
                from_here.add (installed);
            } else {
                elsewhere.add (installed);
            }
        }

        var needs = new Gee.HashMap<Flatpak.InstalledRef, Gee.ArrayList<string>> ();
        foreach (var installed in elsewhere) {
            needs[installed] = needs_of (installed);
        }

        var doomed = new Gee.HashSet<string> ();
        foreach (var installed in from_here) {
            var ref_string = installed.format_ref ();
            if (installed.get_kind () == Flatpak.RefKind.APP) {
                plan.app_names.add (installed.get_appdata_name () ?? installed.get_name ());
                plan.uninstall_refs.add (ref_string);
                continue;
            }

            Gee.ArrayList<Flatpak.InstalledRef> direct_users = new Gee.ArrayList<Flatpak.InstalledRef> ();
            var needed = false;
            foreach (var other in elsewhere) {
                bool direct;
                if (depends_on (other, needs[other], installed, out direct)) {
                    needed = true;
                    if (direct) {
                        direct_users.add (other);
                    }
                }
            }

            if (!needed) {
                plan.unused++;
                plan.uninstall_refs.add (ref_string);
                continue;
            }

            var alternative = find_alternative (installation, remote, installed);
            if (alternative != null) {
                plan.moves[ref_string] = alternative.get_name ();
                plan.target_titles.add (alternative.get_title () ?? alternative.get_name ());
                continue;
            }

            // Nothing else has it: it goes, and the apps that need it can't run
            plan.unused++;
            plan.uninstall_refs.add (ref_string);
            foreach (var user in direct_users) {
                if (doomed.add (user.format_ref ())) {
                    plan.uninstall_refs.add (user.format_ref ());
                    plan.dependent_names.add (user.get_appdata_name () ?? user.get_name ());
                }
            }
        }

        return plan;
    }

    private delegate void ProgressFn (string text, double fraction);

    // Runs one transaction, reporting each operation and how far along it is. `before` operations of `total` are done.
    private static void run_transaction (Flatpak.Transaction transaction, ProgressFn report, int before, int total) throws Error {
        var finished = 0;
        var text = "";
        transaction.new_operation.connect ((operation, progress) => {
            var id = operation.get_ref ().split ("/")[1];
            text = operation.get_operation_type () == Flatpak.TransactionOperationType.INSTALL
                ? _("Moving %s…").printf (id)
                : _("Uninstalling %s…").printf (id);
            report (text, (before + finished) / (double) total);
            progress.changed.connect (() => {
                report (text, (before + finished + progress.get_progress () / 100.0) / total);
            });
        });
        transaction.operation_done.connect (() => {
            finished++;
            report (text, (before + finished) / (double) total);
        });
        transaction.run ();
    }

    // Moves first, so that a failure leaves everything installed; then the uninstalls
    private static void run_plan (Flatpak.Installation installation, RemovalPlan plan, ProgressFn report) throws Error {
        var total = plan.moves.size + plan.uninstall_refs.size;
        var done = 0;

        if (!plan.moves.is_empty) {
            var move = new Flatpak.Transaction.for_installation (installation);
            move.set_reinstall (true);
            move.set_disable_dependencies (true);
            move.set_disable_related (true);
            foreach (var entry in plan.moves.entries) {
                move.add_install (entry.value, entry.key, null);
            }
            run_transaction (move, report, done, total);
            done += plan.moves.size;
        }

        if (!plan.uninstall_refs.is_empty) {
            var removal = new Flatpak.Transaction.for_installation (installation);
            removal.set_force_uninstall (true);
            removal.set_disable_dependencies (true);
            removal.set_disable_related (true);
            foreach (var ref_string in plan.uninstall_refs) {
                removal.add_uninstall (ref_string);
            }
            run_transaction (removal, report, done, total);
        }
    }

    // Safe to call from the worker thread
    private void report_progress (string text, double fraction) {
        Idle.add (() => {
            progress_label.label = text;
            progress_bar.fraction = fraction.clamp (0, 1);
            progress_box.visible = true;
            return Source.REMOVE;
        });
    }

    private void finish_progress () {
        Idle.add (() => {
            progress_box.visible = false;
            return Source.REMOVE;
        });
    }

    // Removing a remote only works while nothing from it is installed: libflatpak refuses otherwise. So work out what
    // that means for what is installed, show it, and ask first. Returns the plan, or null when the user cancels.
    private async RemovalPlan? confirm_removal (SourceRow row, bool deleting) {
        var plan = new RemovalPlan ();

        // Disabling the Oculus remote or one of the user's own remotes keeps what is installed
        if (!deleting && (row.id == OCULUS || row.removable)) {
            return plan;
        }

        var installation = row.installation;
        var name = row.removable ? row.id : remote_name (row.id);

        var failure = yield in_thread (() => {
            plan = make_plan (installation, name);
        });

        if (failure != null) {
            warning ("Couldn't tell what's installed from %s: %s", name, failure);
            return new RemovalPlan ();
        }

        if (plan.is_empty) {
            return plan;
        }

        var dialog = new Granite.MessageDialog (
            deleting ? _("Remove “%s”?").printf (row.title) : _("Turn off “%s”?").printf (row.title),
            plan.app_names.size > 0
                ? ngettext (
                    "%i app installed from this source will be uninstalled first.",
                    "%i apps installed from this source will be uninstalled first.",
                    plan.app_names.size
                ).printf (plan.app_names.size)
                : _("Components installed from this source have to be dealt with first."),
            new ThemedIcon ("system-software-install"),
            Gtk.ButtonsType.NONE
        ) {
            badge_icon = new ThemedIcon ("dialog-warning"),
            modal = true,
            transient_for = ((Gtk.Application) GLib.Application.get_default ()).active_window
        };
        dialog.custom_bin.orientation = VERTICAL;
        dialog.custom_bin.spacing = 12;

        if (plan.app_names.size > 0) {
            dialog.custom_bin.append (names_list (plan.app_names));
        }

        if (!plan.moves.is_empty) {
            dialog.custom_bin.append (note (ngettext (
                "%i runtime or extension that other apps need will be moved to %s.",
                "%i runtimes and extensions that other apps need will be moved to %s.",
                plan.moves.size
            ).printf (plan.moves.size, string.joinv (", ", plan.target_titles.to_array ()))));
        }

        if (!plan.dependent_names.is_empty) {
            dialog.custom_bin.append (note (_("These apps from other sources need something that only this source has, so they will be uninstalled too:")));
            dialog.custom_bin.append (names_list (plan.dependent_names));
        }

        if (plan.unused > 0) {
            dialog.custom_bin.append (note (ngettext (
                "%i runtime or extension that nothing else needs will be removed.",
                "%i runtimes and extensions that nothing else needs will be removed.",
                plan.unused
            ).printf (plan.unused)));
        }

        dialog.add_button (_("Cancel"), Gtk.ResponseType.CANCEL);
        var confirm = dialog.add_button (
            deleting ? _("Uninstall and Remove") : _("Uninstall and Turn Off"), Gtk.ResponseType.ACCEPT
        );
        confirm.add_css_class (Granite.CssClass.DESTRUCTIVE);

        var accepted = false;
        SourceFunc resume = confirm_removal.callback;
        dialog.response.connect ((response) => {
            accepted = response == Gtk.ResponseType.ACCEPT;
            dialog.destroy ();
            resume ();
        });
        dialog.present ();
        yield;

        return accepted ? plan : null;
    }

    private static Gtk.Widget names_list (Gee.List<string> names) {
        return new Gtk.ScrolledWindow () {
            child = new Gtk.Label (string.joinv ("\n", names.to_array ())) {
                xalign = 0
            },
            hscrollbar_policy = NEVER,
            max_content_height = 140,
            propagate_natural_height = true
        };
    }

    private static Gtk.Widget note (string text) {
        var label = new Gtk.Label (text) {
            wrap = true,
            xalign = 0
        };
        label.add_css_class (Granite.CssClass.DIM);
        return label;
    }

    // Turns a source on or off through libflatpak (the system helper asks for authorization). Returns an error message.
    private async string? change_remote (SourceRow row, bool on, RemovalPlan plan) {
        var id = row.id;
        var removable = row.removable;
        var installation = row.installation;
        var name = removable ? id : remote_name (id);

        return yield in_thread (() => {
            var remote = find_remote (installation, name);

            if (!on) {
                if (remote == null) {
                    return;
                }

                if (name == "oculus" || removable) {
                    // The Oculus remote is part of the image, and the user's own remotes have a delete button, so
                    // they are disabled, not removed
                    remote.set_disabled (true);
                    installation.modify_remote (remote, null);
                } else {
                    run_plan (installation, plan, report_progress);
                    report_progress (_("Removing the source…"), 1);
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
            if (!removable) {
                apply_filter (remote, id);
                apply_gpg_verify (remote, id);
                if (is_known_remote (name)) {
                    remote.set_prio (priority (id));
                }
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
        if (uses_filter (id) && FileUtils.test (filter_path ?? FILTER_PATH, FileTest.EXISTS)) {
            remote.set_filter (filter_path ?? FILTER_PATH);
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
        description = hidden.length > 0
            ? _("Choose where apps come from, and see the ones you've hidden.")
            : _("Choose where apps come from.");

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
        public Flatpak.Installation installation { get; construct; }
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

        public SourceRow (string id, string icon, string title, string subtitle, bool removable, Flatpak.Installation installation) {
            Object (
                installation: installation,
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
