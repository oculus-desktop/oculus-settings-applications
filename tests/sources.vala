/* SPDX-License-Identifier: GPL-3.0-or-later */
// Software Sources, against a Flatpak system installation of the test's own: what the switches and the delete button
// do to the remotes and to what is installed from them

Services services;
SoftwareSources.Plug page;
Gtk.Window window;

Flatpak.Installation system_installation () {
    try {
        return new Flatpak.Installation.system ();
    } catch (Error e) {
        error (e.message);
    }
}

Flatpak.Remote? remote (string name) {
    try {
        foreach (var candidate in system_installation ().list_remotes ()) {
            if (candidate.get_name () == name) {
                return candidate;
            }
        }
    } catch (Error e) {
        error (e.message);
    }
    return null;
}

// "name@origin" of everything installed, in order
string installed () {
    string[] found = {};
    try {
        foreach (var item in system_installation ().list_installed_refs ()) {
            found += "%s@%s".printf (item.get_name (), item.get_origin ());
        }
    } catch (Error e) {
        error (e.message);
    }
    var names = new Gee.ArrayList<string>.wrap (found);
    names.sort ();
    return string.joinv (",", names.to_array ());
}

// The row of a source, found by its title
Gtk.Widget source_row (string title) {
    foreach (var widget in Common.find (page, typeof (Granite.HeaderLabel))) {
        var label = (Granite.HeaderLabel) widget;
        if (label.label == title && label.mnemonic_widget is Gtk.Switch) {
            return label.parent;
        }
    }
    assert_not_reached ();
}

bool has_source (string title) {
    foreach (var widget in Common.find (page, typeof (Granite.HeaderLabel))) {
        var label = (Granite.HeaderLabel) widget;
        if (label.label == title && label.mnemonic_widget is Gtk.Switch) {
            return true;
        }
    }
    return false;
}

Gtk.Switch toggle (string title) {
    return (Gtk.Switch) Common.find (source_row (title), typeof (Gtk.Switch))[0];
}

// A change is done when the row can be used again
void wait_for (string title) {
    Common.spin_until (() => toggle (title).sensitive);
}

Gtk.Label? label_with (string text) {
    foreach (var widget in Common.find (page, typeof (Gtk.Label))) {
        if (text in ((Gtk.Label) widget).label) {
            return (Gtk.Label) widget;
        }
    }
    return null;
}

Granite.MessageDialog question () {
    Granite.MessageDialog? dialog = null;
    Common.spin_until (() => {
        var toplevels = Gtk.Window.get_toplevels ();
        for (uint i = 0; i < toplevels.get_n_items (); i++) {
            var candidate = toplevels.get_item (i) as Granite.MessageDialog;
            if (candidate != null && candidate.visible) {
                dialog = candidate;
            }
        }
        return dialog != null;
    });
    return dialog;
}

string text_of (Gtk.Widget from) {
    string[] texts = {};
    foreach (var widget in Common.find (from, typeof (Gtk.Label))) {
        texts += ((Gtk.Label) widget).label;
    }
    return string.joinv ("|", texts);
}

void test_listing () {
    assert_true (has_source ("Oculus Apps"));
    assert_true (has_source ("Fedora Flatpaks"));
    assert_true (has_source ("Flathub (filtered)"));
    assert_true (has_source ("Flathub (all apps)"));
    assert_true (has_source ("Extra Apps"));
    // No definition and not configured: not offered
    assert_false (has_source ("FlatPark"));

    assert_true (toggle ("Oculus Apps").active);
    assert_true (toggle ("Fedora Flatpaks").active);
    assert_true (toggle ("Extra Apps").active);
    assert_false (toggle ("Flathub (filtered)").active);
    assert_false (toggle ("Flathub (all apps)").active);
    assert_true (label_with ("aren't reviewed or supported").visible);
}

void test_flathub () {
    toggle ("Flathub (filtered)").active = true;
    wait_for ("Flathub (filtered)");
    var flathub = remote ("flathub");
    assert_cmpstr (flathub.get_filter (), CompareOperator.EQ, SoftwareSources.Plug.filter_path);
    assert_true (flathub.get_gpg_verify ());
    assert_cmpint (flathub.get_prio (), CompareOperator.EQ, -1);
    assert_true (toggle ("Flathub (filtered)").active);
    assert_false (toggle ("Flathub (all apps)").active);

    // The same remote without the filter: the two rows are never both on
    toggle ("Flathub (all apps)").active = true;
    wait_for ("Flathub (all apps)");
    assert_cmpstr (remote ("flathub").get_filter () ?? "", CompareOperator.EQ, "");
    assert_true (toggle ("Flathub (all apps)").active);
    assert_false (toggle ("Flathub (filtered)").active);

    // Nothing is installed from it: it goes without a question
    toggle ("Flathub (all apps)").active = false;
    wait_for ("Flathub (all apps)");
    Common.spin_until (() => remote ("flathub") == null);
    assert_false (toggle ("Flathub (all apps)").active);
}

void test_disable_and_enable () {
    // The image's own source and the person's are only disabled
    string[] titles = { "Oculus Apps", "Extra Apps" };
    string[] names = { "oculus", "extra" };
    for (int i = 0; i < titles.length; i++) {
        toggle (titles[i]).active = false;
        wait_for (titles[i]);
        assert_true (remote (names[i]).get_disabled ());
        assert_false (toggle (titles[i]).active);
        toggle (titles[i]).active = true;
        wait_for (titles[i]);
        assert_false (remote (names[i]).get_disabled ());
    }
    assert_cmpstr (installed (), CompareOperator.EQ,
                   "org.example.Alpha@fedora,org.example.Only@extra,org.example.Platform@fedora,"
                   + "org.example.Sdk@extra,org.example.Uses@oculus,org.example.Zed@extra");
}

void test_turn_off_with_apps () {
    var before = installed ();
    toggle ("Fedora Flatpaks").active = false;
    var dialog = question ();
    assert_cmpstr (dialog.primary_text, CompareOperator.EQ, "Turn off “Fedora Flatpaks”?");
    assert_cmpstr (dialog.secondary_text, CompareOperator.EQ, "1 app installed from this source will be uninstalled first.");
    var text = text_of (dialog.custom_bin);
    assert_true ("org.example.Alpha" in text);
    // The runtime that another source's app needs is moved to a source that has it
    assert_true ("will be moved to Oculus Apps" in text);

    // Saying no changes nothing
    dialog.response (Gtk.ResponseType.CANCEL);
    wait_for ("Fedora Flatpaks");
    assert_true (toggle ("Fedora Flatpaks").active);
    assert_cmpstr (installed (), CompareOperator.EQ, before);

    toggle ("Fedora Flatpaks").active = false;
    question ().response (Gtk.ResponseType.ACCEPT);
    Common.spin_until (() => remote ("fedora") == null && toggle ("Fedora Flatpaks").sensitive);
    assert_false (toggle ("Fedora Flatpaks").active);
    assert_cmpstr (installed (), CompareOperator.EQ,
                   "org.example.Only@extra,org.example.Platform@oculus,"
                   + "org.example.Sdk@extra,org.example.Uses@oculus,org.example.Zed@extra");
}

void test_delete_source () {
    var button = (Gtk.Button) Common.find (source_row ("Extra Apps"), typeof (Gtk.Button))[0];
    button.clicked ();
    var dialog = question ();
    assert_cmpstr (dialog.primary_text, CompareOperator.EQ, "Remove “Extra Apps”?");
    var text = text_of (dialog.custom_bin);
    // What only this source has goes, along with the other source's app that needs it
    assert_true ("so they will be uninstalled too" in text);
    assert_true ("org.example.Uses" in text);
    assert_true ("nothing else needs will be removed" in text);
    dialog.response (Gtk.ResponseType.CANCEL);
    wait_for ("Extra Apps");
    assert_nonnull (remote ("extra"));

    button.clicked ();
    question ().response (Gtk.ResponseType.ACCEPT);
    Common.spin_until (() => !has_source ("Extra Apps"));
    assert_null (remote ("extra"));
    assert_cmpstr (installed (), CompareOperator.EQ, "org.example.Alpha@fedora,org.example.Platform@fedora");
}

void test_failure () {
    // A definition that cannot be read as one
    Common.put (SoftwareSources.Plug.definitions_dir + "/flathub.flatpakrepo", "not a repository file");
    Test.expect_message ("com.oculusdesktop.settings.applications", LogLevelFlags.LEVEL_WARNING, "*Couldn't change flathub:*");
    toggle ("Flathub (filtered)").active = true;
    wait_for ("Flathub (filtered)");
    Test.assert_expected_messages ();
    assert_true (label_with ("Couldn't change “Flathub (filtered)”").visible);
    assert_false (toggle ("Flathub (filtered)").active);
    assert_null (remote ("flathub"));
}

void test_hidden_apps () {
    var settings = new Settings ("io.elementary.appcenter.settings");
    var heading = (Granite.HeaderLabel) null;
    foreach (var widget in Common.find (page, typeof (Granite.HeaderLabel))) {
        if (((Granite.HeaderLabel) widget).label == "Hidden Apps") {
            heading = (Granite.HeaderLabel) widget;
        }
    }
    assert_false (heading.parent.visible);

    settings.set_strv ("hidden-apps", { "org.example.One", "org.example.Two" });
    Common.spin_until (() => heading.parent.visible);
    var rows = Common.find (heading.parent, typeof (Adw.ActionRow));
    assert_cmpint (rows.length, CompareOperator.EQ, 2);
    ((Gtk.Button) Common.find (rows[0], typeof (Gtk.Button))[0]).clicked ();
    Common.spin_until (() => Common.find (heading.parent, typeof (Adw.ActionRow)).length == 1);
    assert_cmpstr (string.joinv (",", settings.get_strv ("hidden-apps")), CompareOperator.EQ, "org.example.Two");
}

void add_remote (string name, string title, string repo) {
    Fixtures.flatpak ({ "--system", "remote-add", "--no-gpg-verify", "--title=" + title, name, repo });
}

void install (string from, string id) {
    Fixtures.flatpak ({ "--system", "install", "-y", "--noninteractive", "--no-deps", "--no-related", from, id });
}

// Each case changes the installation, so each gets a new one and a new page
void set_up_page (void* fixture) {
    make_installation ();
    page = new SoftwareSources.Plug ();
    window = new Gtk.Window () { child = page, application = (Gtk.Application) GLib.Application.get_default () };
    window.present ();
}

void tear_down_page (void* fixture) {
    // Also called for a case that a filtered run leaves out, which was never set up
    if (window == null) {
        return;
    }
    window.destroy ();
    window = null;
    page = null;
    new Settings ("io.elementary.appcenter.settings").reset ("hidden-apps");
    try {
        Process.spawn_sync (null, { "rm", "-rf", Common.root + "/flatpak-system", Common.root + "/flatpak-cache",
                                    Common.root + "/build", Common.root + "/repo-oculus",
                                    Common.root + "/repo-fedora", Common.root + "/repo-extra" },
                            null, SpawnFlags.SEARCH_PATH, null);
    } catch (Error e) {
        error (e.message);
    }
}

void make_installation () {
    var oculus = Common.root + "/repo-oculus";
    var fedora = Common.root + "/repo-fedora";
    var extra = Common.root + "/repo-extra";
    Fixtures.export (oculus, "org.example.Platform", true);
    // An app of the image's source that needs what only the extra source has
    Fixtures.export (oculus, "org.example.Uses", false, "sdk=org.example.Sdk/%s/1\n".printf (Flatpak.get_default_arch ()));
    Fixtures.export (fedora, "org.example.Platform", true);
    Fixtures.export (fedora, "org.example.Alpha", false);
    Fixtures.export (extra, "org.example.Sdk", true);
    Fixtures.export (extra, "org.example.Only", false);
    Fixtures.export (extra, "org.example.Zed", true);

    add_remote ("oculus", "Oculus Apps", oculus);
    add_remote ("fedora", "Fedora Flatpaks", fedora);
    add_remote ("extra", "Extra Apps", extra);
    install ("fedora", "org.example.Platform");
    install ("fedora", "org.example.Alpha");
    install ("oculus", "org.example.Uses");
    install ("extra", "org.example.Sdk");
    install ("extra", "org.example.Only");
    install ("extra", "org.example.Zed");

    var definitions = Common.root + "/definitions";
    Common.put (definitions + "/flathub.flatpakrepo",
                "[Flatpak Repo]\nTitle=Flathub\nUrl=file://%s\n".printf (extra));
    SoftwareSources.Plug.definitions_dir = definitions;
    SoftwareSources.Plug.filter_path = Common.root + "/in-image-apps.filter";
    Common.put (SoftwareSources.Plug.filter_path, "deny org.example.Hidden\n");
}

int main (string[] args) {
    Common.sandbox ();
    Fixtures.sandbox ();
    // Changing a system installation without the system helper needs root, as in CI's container
    if (Environment.get_user_name () != "root" || Environment.find_program_in_path ("flatpak") == null) {
        return 77;
    }
    services = new Services ();
    Test.init (ref args);
    var suite = new TestSuite ("sources");
    Common.add_case (suite, "listing", set_up_page, (fixture) => test_listing (), tear_down_page);
    Common.add_case (suite, "flathub", set_up_page, (fixture) => test_flathub (), tear_down_page);
    Common.add_case (suite, "disable", set_up_page, (fixture) => test_disable_and_enable (), tear_down_page);
    Common.add_case (suite, "turn-off", set_up_page, (fixture) => test_turn_off_with_apps (), tear_down_page);
    Common.add_case (suite, "delete", set_up_page, (fixture) => test_delete_source (), tear_down_page);
    Common.add_case (suite, "failure", set_up_page, (fixture) => test_failure (), tear_down_page);
    Common.add_case (suite, "hidden", set_up_page, (fixture) => test_hidden_apps (), tear_down_page);
    TestSuite.get_root ().add_suite ((owned) suite);

    Log.set_always_fatal (LogLevelFlags.LEVEL_ERROR | LogLevelFlags.LEVEL_CRITICAL);
    if (!Gtk.init_check ()) {
        services.stop ();
        return 77;
    }
    Granite.init ();
    var application = new Gtk.Application ("com.oculusdesktop.SourcesTest", ApplicationFlags.NON_UNIQUE);
    try {
        application.register ();
    } catch (Error e) {
        error (e.message);
    }
    GLib.Application.set_default (application);
    var result = Test.run ();
    services.stop ();
    return result;
}
