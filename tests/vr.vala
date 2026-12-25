/* SPDX-License-Identifier: GPL-3.0-or-later */
// The VR permission and what the apps page writes when a permission is turned off or back on, for small apps installed
// for real into the test's own home.

public class VrPermissionTest : Object {
    private const string VR = "hidraw=vr";
    private const string GPU = "devices=dri";
    private const string WITH = "test.vr.With";
    private const string WITHOUT = "test.vr.Without";

    private static void flatpak (string[] args) {
        string[] argv = { "flatpak" };
        foreach (unowned var arg in args) {
            argv += arg;
        }
        try {
            var process = new Subprocess.newv (argv, SubprocessFlags.STDOUT_SILENCE);
            process.wait_check ();
        } catch (Error e) {
            error ("flatpak %s: %s", args[0], e.message);
        }
    }

    public static void install (string id, string context) {
        var build = Common.root + "/build/" + id;
        Common.put (build + "/metadata",
                    "[Application]\nname=%s\nruntime=test.Platform/x86_64/1\n\n[Context]\n%s".printf (id, context));
        Common.put (build + "/files/bin/true", "");
        DirUtils.create_with_parents (build + "/export", 0755);
        flatpak ({ "build-export", Common.root + "/repo", build, "stable" });
        flatpak ({ "remote-add", "--user", "--if-not-exists", "--no-gpg-verify", "vr", "file://" + Common.root + "/repo" });
        flatpak ({ "install", "--user", "-y", "--noninteractive", "--no-deps", "vr", id });
    }

    private static string overrides (string id) {
        return Common.root + "/data/flatpak/overrides/" + id;
    }

    public void set_up () {
        FileUtils.unlink (overrides (WITH));
        FileUtils.unlink (overrides (WITHOUT));
    }

    public void tear_down () {
    }

    private static Permissions.Backend.App app (string id) {
        try {
            return new Permissions.Backend.App (new Flatpak.Installation.user ().get_current_installed_app (id));
        } catch (Error e) {
            error ("%s", e.message);
        }
    }

    private static Permissions.Backend.PermissionSettings? setting (Permissions.Backend.App app, string context) {
        for (var i = 0; i < app.settings.length; i++) {
            if (app.settings[i].context == context) {
                return app.settings[i];
            }
        }
        return null;
    }

    /* The values of one key in an app's overrides, sorted */
    private static string written (string id, string key) {
        var file = new KeyFile ();
        try {
            file.load_from_file (overrides (id), NONE);
            if (!file.has_group ("Context") || !file.has_key ("Context", key)) {
                return "";
            }
            var values = new GenericArray<string> ();
            foreach (var value in file.get_string_list ("Context", key)) {
                values.add (value);
            }
            values.sort (strcmp);
            return string.joinv (",", values.data);
        } catch (Error e) {
            return "";
        }
    }

    public void offered_only_to_apps_made_for_it () {
        var with = setting (app (WITH), VR);
        assert_nonnull (with);
        assert_true (with.standard);
        assert_true (with.enabled);
        assert_null (setting (app (WITHOUT), VR));
        // The others are a switch on every app
        assert_nonnull (setting (app (WITHOUT), GPU));
    }

    public void offered_where_someone_gave_it () {
        Common.put (overrides (WITHOUT), "[Context]\nhidraw=vr;\n");
        var given = setting (app (WITHOUT), VR);
        assert_nonnull (given);
        assert_false (given.standard);
        assert_true (given.enabled);
    }

    public void turning_off_takes_away () {
        var with = app (WITH);
        setting (with, VR).enabled = false;
        with.save_overrides ();
        assert_cmpstr (written (WITH, "hidraw"), CompareOperator.EQ, "!vr");
        assert_false (setting (app (WITH), VR).enabled);

        with = app (WITH);
        setting (with, VR).enabled = true;
        with.save_overrides ();
        assert_cmpstr (written (WITH, "hidraw"), CompareOperator.EQ, "");
        assert_true (setting (app (WITH), VR).enabled);
    }

    public void leaves_the_other_values_alone () {
        Common.put (overrides (WITH), "[Context]\ndevices=input;\n");
        var with = app (WITH);
        setting (with, GPU).enabled = false;
        with.save_overrides ();
        assert_cmpstr (written (WITH, "devices"), CompareOperator.EQ, "!dri,input");
        // Saving again changes nothing
        with.save_overrides ();
        assert_cmpstr (written (WITH, "devices"), CompareOperator.EQ, "!dri,input");

        setting (with, GPU).enabled = true;
        with.save_overrides ();
        assert_cmpstr (written (WITH, "devices"), CompareOperator.EQ, "input");
    }

    public void gives_and_takes_back_what_an_app_lacks () {
        var without = app (WITHOUT);
        setting (without, GPU).enabled = true;
        without.save_overrides ();
        assert_cmpstr (written (WITHOUT, "devices"), CompareOperator.EQ, "dri");
        setting (without, GPU).enabled = false;
        without.save_overrides ();
        assert_cmpstr (written (WITHOUT, "devices"), CompareOperator.EQ, "");
    }

    public void reset_returns_to_the_app_s_own () {
        var with = app (WITH);
        setting (with, VR).enabled = false;
        with.save_overrides ();
        with.reset_settings_to_standard ();
        assert_true (setting (with, VR).enabled);
        assert_cmpstr (written (WITH, "hidraw"), CompareOperator.EQ, "");
    }

    public void has_a_row_with_a_switch () {
        var view = new Permissions.Widgets.AppSettingsView ();
        var window = new Gtk.Window () { child = view };
        window.present ();
        view.selected_app = app (WITH);

        Permissions.Widgets.PermissionSettingsWidget? row = null;
        foreach (var candidate in Common.find (view, typeof (Permissions.Widgets.PermissionSettingsWidget))) {
            foreach (var label in Common.find (candidate, typeof (Gtk.Label))) {
                if (((Gtk.Label) label).label == "VR Controllers and Trackers") {
                    row = (Permissions.Widgets.PermissionSettingsWidget) candidate;
                }
            }
        }
        assert_nonnull (row);
        var described = false;
        foreach (var label in Common.find (row, typeof (Gtk.Label))) {
            described |= ((Gtk.Label) label).label == "Use the controllers, trackers and dongles of VR hardware.";
        }
        assert_true (described);

        var toggle = (Gtk.Switch) Common.find (row, typeof (Gtk.Switch))[0];
        assert_true (toggle.active);
        toggle.active = false;
        Common.spin_until (() => written (WITH, "hidraw") == "!vr");
        window.destroy ();
    }
}

int main (string[] args) {
    Common.sandbox ();
    if (Environment.find_program_in_path ("flatpak") == null) {
        return 77;
    }
    VrPermissionTest.install ("test.vr.With", "devices=dri;\nhidraw=vr;\n");
    VrPermissionTest.install ("test.vr.Without", "shared=network;\n");

    Test.init (ref args);
    var test = new VrPermissionTest ();
    var suite = new TestSuite ("vr-permission");
    suite.add (new TestCase ("offered-to-apps-made-for-it", test.set_up,
                             (TestFixtureFunc) test.offered_only_to_apps_made_for_it, test.tear_down));
    suite.add (new TestCase ("offered-where-given", test.set_up,
                             (TestFixtureFunc) test.offered_where_someone_gave_it, test.tear_down));
    suite.add (new TestCase ("turning-off-takes-away", test.set_up,
                             (TestFixtureFunc) test.turning_off_takes_away, test.tear_down));
    suite.add (new TestCase ("leaves-other-values", test.set_up,
                             (TestFixtureFunc) test.leaves_the_other_values_alone, test.tear_down));
    suite.add (new TestCase ("gives-and-takes-back", test.set_up,
                             (TestFixtureFunc) test.gives_and_takes_back_what_an_app_lacks, test.tear_down));
    suite.add (new TestCase ("reset", test.set_up,
                             (TestFixtureFunc) test.reset_returns_to_the_app_s_own, test.tear_down));
    suite.add (new TestCase ("row", test.set_up, (TestFixtureFunc) test.has_a_row_with_a_switch, test.tear_down));
    TestSuite.get_root ().add_suite ((owned) suite);
    return Common.run (args);
}
