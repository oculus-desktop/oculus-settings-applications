/* SPDX-License-Identifier: GPL-3.0-or-later */
// A home of its own for each test program, and what they share. Nothing of the person's is read or written.

namespace Common {
    string root;

    // Before anything asks GLib for a folder: it remembers the first answer
    void sandbox () {
        try {
            root = DirUtils.make_tmp ("applications-test-XXXXXX");
        } catch (Error e) {
            error (e.message);
        }
        Environment.set_variable ("HOME", root, true);
        Environment.set_variable ("XDG_CONFIG_HOME", root + "/config", true);
        Environment.set_variable ("XDG_DATA_HOME", root + "/data", true);
        Environment.set_variable ("XDG_DATA_DIRS", root + "/system", true);
        Environment.set_variable ("XDG_CONFIG_DIRS", root + "/etc", true);
    }

    void put (string path, string contents) {
        try {
            DirUtils.create_with_parents (Path.get_dirname (path), 0700);
            FileUtils.set_contents (path, contents);
        } catch (Error e) {
            error (e.message);
        }
    }

    string desktop (string name, string extra = "") {
        return "[Desktop Entry]\nType=Application\nName=%s\nComment=About %s\nExec=true\n%s".printf (name, name, extra);
    }

    string read (string path) {
        try {
            string contents;
            FileUtils.get_contents (path, out contents);
            return contents;
        } catch (Error e) {
            error (e.message);
        }
    }

    void spin_until (owned SourceFunc done) {
        var deadline = get_monotonic_time () + 20 * TimeSpan.SECOND;
        while (!done ()) {
            assert (get_monotonic_time () < deadline);
            MainContext.default ().iteration (false);
            Thread.usleep (1000);
        }
    }

    // Every widget of one type under a root, in order
    Gtk.Widget[] find (Gtk.Widget from, Type type) {
        Gtk.Widget[] found = {};
        if (from.get_type ().is_a (type)) {
            found += from;
        }
        for (var child = from.get_first_child (); child != null; child = child.get_next_sibling ()) {
            foreach (var widget in find (child, type)) {
                found += widget;
            }
        }
        return found;
    }

    int run (string[] args, LogLevelFlags fatal = LogLevelFlags.LEVEL_ERROR | LogLevelFlags.LEVEL_CRITICAL) {
        Log.set_always_fatal (fatal);
        if (!Gtk.init_check ()) {
            return 77;
        }
        Granite.init ();
        return Test.run ();
    }
}
