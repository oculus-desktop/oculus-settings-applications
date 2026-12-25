/* SPDX-License-Identifier: GPL-3.0-or-later */
// The whole settings page: the sidebar, and what each app may reach, as written to Flatpak and the permission store

Services services;
Applications.Plug plug;
Gtk.Widget page;
Gtk.Window window;

Gtk.ListBox sidebar () {
    var sidebar = Common.find (page, typeof (Applications.Sidebar))[0];
    return (Gtk.ListBox) Common.find (sidebar, typeof (Gtk.ListBox))[0];
}

Gtk.Stack stack () {
    return (Gtk.Stack) ((Gtk.Paned) page).end_child;
}

Permissions.Widgets.AppSettingsView view () {
    return (Permissions.Widgets.AppSettingsView) stack ().get_child_by_name (Applications.Plug.PERMISSIONS);
}

Permissions.SidebarRow app_row (string name) {
    foreach (var widget in Common.find (sidebar (), typeof (Permissions.SidebarRow))) {
        if (((Permissions.SidebarRow) widget).app.name == name) {
            return (Permissions.SidebarRow) widget;
        }
    }
    assert_not_reached ();
}

void open_app (string name) {
    sidebar ().select_row (app_row (name));
}

Permissions.Widgets.PermissionSettingsWidget? permission (string label) {
    foreach (var widget in Common.find (view (), typeof (Permissions.Widgets.PermissionSettingsWidget))) {
        if (((Permissions.Widgets.PermissionSettingsWidget) widget).primary_text == label) {
            return (Permissions.Widgets.PermissionSettingsWidget) widget;
        }
    }
    return null;
}

Gtk.Button reset_button () {
    foreach (var widget in Common.find (view (), typeof (Gtk.Button))) {
        if (((Gtk.Button) widget).label == "Reset to Defaults") {
            return (Gtk.Button) widget;
        }
    }
    assert_not_reached ();
}

string overrides (string id) {
    var path = Common.root + "/flatpak-user/overrides/" + id;
    return FileUtils.test (path, FileTest.EXISTS) ? Common.read (path) : "";
}

string secondary (Permissions.SidebarRow row) {
    return ((Granite.HeaderLabel) Common.find (row, typeof (Granite.HeaderLabel))[0]).secondary_text ?? "";
}

void settle () {
    var deadline = get_monotonic_time () + 200 * TimeSpan.MILLISECOND;
    Common.spin_until (() => get_monotonic_time () > deadline);
}

void test_sidebar () {
    string[] names = {};
    foreach (var widget in Common.find (sidebar (), typeof (Permissions.SidebarRow))) {
        names += ((Permissions.SidebarRow) widget).app.name;
    }
    // Every app and, with two graphics cards, every game
    assert_cmpint (names.length, CompareOperator.EQ, 3);
    assert_true ("Alpha App" in names && "org.example.Beta" in names && "A Game" in names);
    assert_cmpstr (secondary (app_row ("A Game")), CompareOperator.EQ, "Game");
    assert_true ("Network" in secondary (app_row ("Alpha App")));
    assert_true ("Home Folder" in secondary (app_row ("Alpha App")));
    assert_cmpstr (secondary (app_row ("org.example.Beta")), CompareOperator.EQ, "");

    // Typing hides the pages and the apps that do not match
    var search = (Gtk.SearchEntry) Common.find (page, typeof (Gtk.SearchEntry))[0];
    search.text = "alph";
    Common.spin_until (() => !app_row ("A Game").get_child_visible ());
    assert_true (app_row ("Alpha App").get_child_visible ());
    assert_false (sidebar ().get_row_at_index (0).get_child_visible ());

    // Going to a page ends the search
    plug.search_callback (Applications.Plug.STARTUP);
    assert_cmpstr (search.text, CompareOperator.EQ, "");
    assert_cmpstr (stack ().visible_child_name, CompareOperator.EQ, Applications.Plug.STARTUP);
    assert_true (app_row ("A Game").get_child_visible ());
    string[] pages = { Applications.Plug.SOURCES, Applications.Plug.DEFAULTS };
    foreach (unowned var name in pages) {
        plug.search_callback (name);
        assert_cmpstr (stack ().visible_child_name, CompareOperator.EQ, name);
    }
    plug.search_callback (Applications.Plug.SOURCES);
    plug.search_callback ("nonsense");
    assert_cmpstr (stack ().visible_child_name, CompareOperator.EQ, Applications.Plug.DEFAULTS);
    // Permissions opens on the first app
    plug.search_callback (Applications.Plug.PERMISSIONS);
    assert_cmpstr (stack ().visible_child_name, CompareOperator.EQ, Applications.Plug.PERMISSIONS);
    assert_cmpstr (view ().title, CompareOperator.EQ, "A Game");
}

void test_search_results () {
    Gee.TreeMap<string, string>? results = null;
    plug.search.begin ("x", (obj, res) => results = plug.search.end (res));
    Common.spin_until (() => results != null);
    assert_cmpstr (results["Applications → Flathub"], CompareOperator.EQ, Applications.Plug.SOURCES);
    assert_cmpstr (results["Applications → Sandboxing"], CompareOperator.EQ, Applications.Plug.PERMISSIONS);
    assert_cmpstr (results["Applications → Default → Terminal"], CompareOperator.EQ, Applications.Plug.DEFAULTS);
    assert_cmpstr (results["Applications → Startup"], CompareOperator.EQ, Applications.Plug.STARTUP);
}

void test_sandbox_permissions () {
    open_app ("Alpha App");
    assert_cmpstr (view ().title, CompareOperator.EQ, "Alpha App");
    var network = permission ("Network");
    var devices = permission ("Devices");
    assert_true (network.active);
    assert_true (permission ("Home Folder").active);
    assert_false (devices.active);
    assert_false (reset_button ().sensitive);

    // Taking one away is written as a refusal
    network.active = false;
    assert_true ("shared=!network" in overrides ("org.example.Alpha") || "shared=network" in overrides ("org.example.Alpha"));
    assert_true (reset_button ().sensitive);
    assert_false ("Network" in secondary (app_row ("Alpha App")));

    // A row is switched by activating it
    var list = (Gtk.ListBox) devices.parent;
    list.row_activated (devices);
    assert_true (devices.active);
    assert_true ("devices=all" in overrides ("org.example.Alpha"));

    reset_button ().clicked ();
    assert_true (permission ("Network").active);
    assert_false (permission ("Devices").active);
    assert_false (reset_button ().sensitive);
    assert_false ("devices" in overrides ("org.example.Alpha"));
    assert_false ("network" in overrides ("org.example.Alpha"));
}

void test_portal_permissions () {
    services.store.put ("background", "org.example.Alpha", "yes");
    services.store.put ("location", "org.example.Alpha", "NONE,123");
    services.store.put ("notifications", "org.example.Alpha", "no");
    services.store.put ("screenshot", "org.example.Alpha", "yes");
    services.store.put ("wallpaper", "org.example.Alpha", "no");
    open_app ("A Game");
    open_app ("Alpha App");
    Common.spin_until (() => permission ("Wallpaper") != null);
    assert_true (permission ("Background Activity").active);
    assert_false (permission ("Location Services").active);
    assert_false (permission ("Notifications").active);
    assert_true (permission ("Screenshot").active);
    assert_false (permission ("Wallpaper").active);

    var box = (Gtk.ListBox) permission ("Wallpaper").parent;
    box.row_activated (permission ("Wallpaper"));
    permission ("Background Activity").active = false;
    permission ("Location Services").active = true;
    permission ("Notifications").active = true;
    permission ("Screenshot").active = false;
    Common.spin_until (() => services.store.wrote ("wallpaper wallpaper org.example.Alpha yes")
        && services.store.wrote ("background background org.example.Alpha no")
        && services.store.wrote ("location location org.example.Alpha EXACT,123")
        && services.store.wrote ("notifications notification org.example.Alpha yes")
        && services.store.wrote ("screenshot screenshot org.example.Alpha no"));
}

void test_refused_permission () {
    services.store.put ("background", "org.example.Beta", "no");
    open_app ("org.example.Beta");
    Common.spin_until (() => permission ("Background Activity") != null);
    assert_null (permission ("Wallpaper"));
    Test.expect_message ("com.oculusdesktop.settings.applications", LogLevelFlags.LEVEL_CRITICAL, "*read only*");
    permission ("Background Activity").active = true;

    Granite.MessageDialog? dialog = null;
    Common.spin_until (() => {
        var toplevels = Gtk.Window.get_toplevels ();
        for (uint i = 0; i < toplevels.get_n_items (); i++) {
            var candidate = toplevels.get_item (i) as Granite.MessageDialog;
            if (candidate != null) {
                dialog = candidate;
            }
        }
        return dialog != null;
    });
    Test.assert_expected_messages ();
    assert_cmpstr (dialog.primary_text, CompareOperator.EQ, "Couldn't set permission");
    dialog.response (Gtk.ResponseType.CLOSE);
}

Adw.ComboRow combo (string title) {
    foreach (var widget in Common.find (view (), typeof (Adw.ComboRow))) {
        if (((Adw.ComboRow) widget).title == title) {
            return (Adw.ComboRow) widget;
        }
    }
    assert_not_reached ();
}

string choice (Adw.ComboRow row, uint index) {
    return ((Gtk.StringList) row.model).get_string (index);
}

void test_graphics () {
    var gpu = Permissions.Backend.GpuSettings.get_default ();
    open_app ("A Game");
    // A game has a graphics card to choose and nothing else
    assert_null (permission ("Network"));
    assert_false (reset_button ().visible);
    var plugged = combo ("When Plugged In");
    var battery = combo ("On Battery");
    // It asks for the discrete card itself
    assert_cmpstr (choice (plugged, 0), CompareOperator.EQ, "Default (NVIDIA)");
    assert_cmpstr (choice (plugged, 1), CompareOperator.EQ, "Intel");
    var current = (Adw.ActionRow) Common.find (view (), typeof (Adw.ActionRow))[0];
    assert_cmpstr (current.subtitle, CompareOperator.EQ, "NVIDIA, because the computer is plugged in");

    plugged.selected = 1;
    battery.selected = 2;
    assert_cmpstr (string.joinv (",", gpu.get_choices ("net.lutris.game-1")), CompareOperator.EQ, "integrated,discrete");
    assert_cmpstr (current.subtitle, CompareOperator.EQ, "Intel, because the computer is plugged in");

    open_app ("Alpha App");
    assert_cmpstr (choice (combo ("When Plugged In"), 0), CompareOperator.EQ, "Default (Intel)");
    assert_cmpuint (combo ("When Plugged In").selected, CompareOperator.EQ, 0);
    open_app ("A Game");
    assert_cmpuint (combo ("When Plugged In").selected, CompareOperator.EQ, 1);
    assert_cmpuint (combo ("On Battery").selected, CompareOperator.EQ, 2);

    // NVIDIA drawing everything leaves nothing to choose
    var section = combo ("On Battery").get_ancestor (typeof (Gtk.ListBox)).parent;
    assert_true (section.visible);
    Common.put (Permissions.Backend.GpuSettings.status_path, "{\"gpu_choice\":false}");
    Common.spin_until (() => !section.visible);
    Common.put (Permissions.Backend.GpuSettings.status_path, "{\"gpu_choice\":true}");
    Common.spin_until (() => section.visible);
}

// A page of its own for each case, with nothing remembered from the one before
void set_up_page (void* fixture) {
    plug = new Applications.Plug ();
    page = plug.get_widget ();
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
    plug = null;
    services.store.clear ();
    FileUtils.remove (Common.root + "/flatpak-user/overrides/org.example.Alpha");
    new Settings ("io.elementary.settings-daemon.graphics").reset ("app-gpu");
}

int main (string[] args) {
    Common.sandbox ();
    Fixtures.sandbox ();
    if (Environment.find_program_in_path ("flatpak") == null) {
        return 77;
    }

    var repo = Common.root + "/repo";
    Fixtures.export (repo, "org.example.Platform", true);
    Fixtures.export (repo, "org.example.Alpha", false, "\n[Context]\nshared=network;\nfilesystems=home;\n");
    Fixtures.export (repo, "org.example.Beta", false);
    Fixtures.flatpak ({ "--user", "remote-add", "--no-gpg-verify", "test", repo });
    Fixtures.flatpak ({ "--user", "install", "-y", "--noninteractive", "--no-deps", "test", "org.example.Alpha",
                        "org.example.Beta" });
    Common.put (Common.root + "/data/applications/org.example.Alpha.desktop", Common.desktop ("Alpha App"));
    Common.put (Common.root + "/data/applications/net.lutris.game-1.desktop",
                Common.desktop ("A Game", "PrefersNonDefaultGPU=true\n"));
    Permissions.Backend.GpuSettings.status_path = Common.root + "/gpu-mode.json";

    services = new Services ();
    Test.init (ref args);
    var suite = new TestSuite ("apps");
    Common.add_case (suite, "sidebar", set_up_page, (fixture) => test_sidebar (), tear_down_page);
    Common.add_case (suite, "search", set_up_page, (fixture) => test_search_results (), tear_down_page);
    Common.add_case (suite, "sandbox-permissions", set_up_page, (fixture) => test_sandbox_permissions (),
                     tear_down_page);
    Common.add_case (suite, "portal-permissions", set_up_page, (fixture) => test_portal_permissions (),
                     tear_down_page);
    Common.add_case (suite, "refused-permission", set_up_page, (fixture) => test_refused_permission (),
                     tear_down_page);
    Common.add_case (suite, "graphics", set_up_page, (fixture) => test_graphics (), tear_down_page);
    TestSuite.get_root ().add_suite ((owned) suite);

    Log.set_always_fatal (LogLevelFlags.LEVEL_ERROR | LogLevelFlags.LEVEL_CRITICAL);
    if (!Gtk.init_check ()) {
        services.stop ();
        return 77;
    }
    Granite.init ();
    // Messages are shown over the application's window
    var application = new Gtk.Application ("com.oculusdesktop.AppsTest", ApplicationFlags.NON_UNIQUE);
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
