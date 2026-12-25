/* SPDX-License-Identifier: GPL-3.0-or-later */
// The Startup page: what it lists, and what it writes into the autostart folder.

string autostart (string name) {
    return Common.root + "/config/autostart/" + name;
}

string[] names (Gtk.Widget page) {
    string[] result = {};
    foreach (var row in Common.find (page, typeof (Startup.Widgets.AppRow))) {
        result += ((Startup.Widgets.AppRow) row).app_info.name;
    }
    return result;
}

Startup.Widgets.AppRow row (Gtk.Widget page, string name) {
    foreach (var candidate in Common.find (page, typeof (Startup.Widgets.AppRow))) {
        if (((Startup.Widgets.AppRow) candidate).app_info.name == name) {
            return (Startup.Widgets.AppRow) candidate;
        }
    }
    assert_not_reached ();
}

Startup.Widgets.AppChooser chooser () {
    var toplevels = Gtk.Window.get_toplevels ();
    for (uint i = 0; i < toplevels.get_n_items (); i++) {
        var window = toplevels.get_item (i) as Startup.Widgets.AppChooser;
        if (window != null) {
            return window;
        }
    }
    assert_not_reached ();
}

Gtk.Window? window;

// Each case starts with an empty autostart folder, and closes what it opened
void set_up_folder (void* fixture) {
    Startup.Utils.get_user_startup_dir ();
}

void tear_down_folder (void* fixture) {
    if (window != null) {
        window.destroy ();
        window = null;
    }
    var path = autostart ("");
    try {
        var dir = Dir.open (path);
        string? name;
        while ((name = dir.read_name ()) != null) {
            assert_cmpint (FileUtils.remove (autostart (name)), CompareOperator.EQ, 0);
        }
    } catch (FileError e) {
        error (e.message);
    }
}

void test_key_files () {
    var path = Common.root + "/files/one.desktop";
    Common.put (path, Common.desktop ("One", "Hidden=true\n"));
    var file = new Startup.Backend.KeyFile (path);
    assert_false (file.active);
    file.active = true;
    file.write_to_file ();
    assert_true ("Hidden=false" in Common.read (path));

    // GNOME's own switch, where a file has one, is the one that counts
    Common.put (path, Common.desktop ("One", "X-GNOME-Autostart-enabled=false\n"));
    file = new Startup.Backend.KeyFile (path);
    assert_false (file.active);
    file.active = true;
    file.write_to_file ();
    assert_true ("X-GNOME-Autostart-enabled=true" in Common.read (path));
    assert_false ("Hidden" in Common.read (path));

    string[] extras = {
        "", "NoDisplay=true\n", "OnlyShowIn=GNOME;\n", "OnlyShowIn=Pantheon\n", "OnlyShowIn=Pantheon;\n",
        "OnlyShowIn=GNOME;Pantheon;\n", "NotShowIn=Pantheon;\n", "NotShowIn=GNOME;Pantheon;\n", "NotShowIn=GNOME;\n"
    };
    bool[] shown = { true, false, false, true, true, true, false, false, true };
    for (int i = 0; i < extras.length; i++) {
        Common.put (path, Common.desktop ("One", extras[i]));
        assert_true (new Startup.Backend.KeyFile (path).show == shown[i]);
    }

    assert_true (Startup.Utils.is_desktop_file ("a.desktop"));
    assert_false (Startup.Utils.is_desktop_file ("a.desktop~"));
    assert_false (Startup.Utils.is_desktop_file ("a.txt"));
}

void test_page () {
    Common.put (autostart ("beta.desktop"), Common.desktop ("Beta"));
    Common.put (autostart ("alpha.desktop"), Common.desktop ("Alpha", "Hidden=true\n"));
    Common.put (autostart ("secret.desktop"), Common.desktop ("Secret", "NoDisplay=true\n"));
    Common.put (Common.root + "/system/applications/editor.desktop", Common.desktop ("Editor"));
    Common.put (Common.root + "/data/applications/player.desktop", Common.desktop ("Player"));

    var page = new Startup.Plug ();
    window = new Gtk.Window () { child = page };
    window.present ();

    assert_cmpstr (string.joinv (",", names (page)), CompareOperator.EQ, "Alpha,Beta");

    // The switch writes the choice to the file
    var toggle = (Gtk.Switch) Common.find (row (page, "Alpha"), typeof (Gtk.Switch))[0];
    assert_false (toggle.active);
    toggle.active = true;
    assert_true ("Hidden=false" in Common.read (autostart ("alpha.desktop")));

    // Choosing an installed app copies its file into the autostart folder
    var dialog = chooser ();
    var list = (Gtk.ListBox) Common.find (dialog, typeof (Gtk.ListBox))[0];
    var choices = Common.find (list, typeof (Startup.Widgets.AppChooserRow));
    assert_cmpint (choices.length, CompareOperator.EQ, 2);
    assert_cmpstr (((Startup.Widgets.AppChooserRow) choices[0]).app_info.name, CompareOperator.EQ, "Editor");
    var search = (Gtk.SearchEntry) Common.find (dialog, typeof (Gtk.SearchEntry))[0];
    search.text = "about play";
    Common.spin_until (() => !list.get_row_at_index (0).get_child_visible ());
    assert_true (list.get_row_at_index (1).get_child_visible ());
    list.row_activated (list.get_row_at_index (1));
    assert_true ("Name=Player" in Common.read (autostart ("player.desktop")));
    assert_cmpstr (string.joinv (",", names (page)), CompareOperator.EQ, "Alpha,Beta,Player");

    // A typed command gets a file of its own
    var entry = (Gtk.Entry) Common.find (dialog, typeof (Gtk.Entry))[0];
    entry.text = "sleep 5";
    entry.activate ();
    assert_true ("Exec=sleep 5" in Common.read (autostart ("custom-command0.desktop")));
    assert_cmpint (names (page).length, CompareOperator.EQ, 4);

    // The remove button takes the file with it
    var bin = (Gtk.Button) Common.find (row (page, "Beta"), typeof (Gtk.Button))[0];
    bin.clicked ();
    assert_false (FileUtils.test (autostart ("beta.desktop"), FileTest.EXISTS));
    assert_false ("Beta" in names (page));

    // Writing a listed file again leaves its row alone
    var alpha = row (page, "Alpha");
    toggle.active = false;
    toggle.active = true;

    // Changes made by others are followed while the page is open
    Common.put (autostart ("unlisted.desktop"), Common.desktop ("Unlisted", "NotShowIn=Pantheon;\n"));
    Common.put (autostart ("delta.desktop"), Common.desktop ("Delta"));
    Common.spin_until (() => "Delta" in names (page));
    assert_false ("Unlisted" in names (page));
    assert_true (row (page, "Alpha") == alpha);
    assert_cmpint (names (page).length, CompareOperator.EQ, 4);
    FileUtils.remove (autostart ("delta.desktop"));
    Common.spin_until (() => !("Delta" in names (page)));

    // A file that is filled in after it appears is listed once it is
    var late = FileStream.open (autostart ("late.desktop"), "w");
    var deadline = get_monotonic_time () + TimeSpan.SECOND;
    Common.spin_until (() => get_monotonic_time () > deadline);
    late.puts (Common.desktop ("Late"));
    late = null;
    Common.spin_until (() => "Late" in names (page));
    assert_cmpint (names (page).length, CompareOperator.EQ, 4);

    // A file name used again shows what is in it now
    FileUtils.remove (autostart ("late.desktop"));
    Common.spin_until (() => !("Late" in names (page)));
    Common.put (autostart ("late.desktop"), Common.desktop ("Later"));
    Common.spin_until (() => "Later" in names (page));
}

void test_monitor () {
    var monitor = new Startup.Backend.Monitor ();
    string[] events = {};
    monitor.file_created.connect ((path) => events += "created " + Path.get_basename (path));
    monitor.file_deleted.connect ((path) => events += "deleted " + Path.get_basename (path));

    Common.put (autostart ("notes.txt"), "not an app");
    Common.put (autostart ("gamma.desktop"), Common.desktop ("Gamma"));
    Common.spin_until (() => "created gamma.desktop" in events);
    FileUtils.remove (autostart ("gamma.desktop"));
    Common.spin_until (() => "deleted gamma.desktop" in events);
    assert_false ("created notes.txt" in events);
}

int main (string[] args) {
    Common.sandbox ();
    Test.init (ref args);
    var suite = new TestSuite ("startup");
    Common.add_case (suite, "key-files", set_up_folder, (fixture) => test_key_files (), tear_down_folder);
    Common.add_case (suite, "page", set_up_folder, (fixture) => test_page (), tear_down_folder);
    Common.add_case (suite, "monitor", set_up_folder, (fixture) => test_monitor (), tear_down_folder);
    TestSuite.get_root ().add_suite ((owned) suite);
    return Common.run_suites ();
}
