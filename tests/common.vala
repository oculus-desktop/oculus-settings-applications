/* SPDX-License-Identifier: GPL-3.0-or-later */
// A home of its own for each test program, and what they share. Nothing of the person's is read or written.

/* Granite asks the accounts service about the person, and calls its absence a critical */
[DBus (name = "org.freedesktop.Accounts")]
public class FakeAccounts : Object {
    public ObjectPath find_user_by_name (string name) throws Error {
        return new ObjectPath ("/org/freedesktop/Accounts/User1000");
    }
}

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

    /* A private bus standing in for both the session and the system one. Nothing without dbus-daemon. */
    TestDBus? private_bus () {
        if (Environment.find_program_in_path ("dbus-daemon") == null) {
            return null;
        }
        // Starting the bus unsets what GTK needs to reach the display server
        var display = Environment.get_variable ("DISPLAY");
        var runtime = Environment.get_variable ("XDG_RUNTIME_DIR");
        var bus = new TestDBus (TestDBusFlags.NONE);
        bus.up ();
        if (display != null) {
            Environment.set_variable ("DISPLAY", display, true);
        }
        if (runtime != null) {
            Environment.set_variable ("XDG_RUNTIME_DIR", runtime, true);
        }
        Environment.set_variable ("DBUS_SYSTEM_BUS_ADDRESS", bus.get_bus_address (), true);
        return bus;
    }

    /* Answering from a connection and thread of its own, so a call that blocks the test is still answered */
    void serve_accounts (string address) {
        var ready = new AsyncQueue<bool> ();
        new Thread<void> ("accounts", () => {
            var context = new MainContext ();
            context.push_thread_default ();
            try {
                var connection = new DBusConnection.for_address_sync (
                    address, DBusConnectionFlags.AUTHENTICATION_CLIENT | DBusConnectionFlags.MESSAGE_BUS_CONNECTION
                );
                connection.exit_on_close = false;
                connection.register_object ("/org/freedesktop/Accounts", new FakeAccounts ());
                connection.call_sync (
                    "org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "RequestName",
                    new Variant ("(su)", "org.freedesktop.Accounts", 0), null, DBusCallFlags.NONE, -1
                );
                ready.push (true);
                new MainLoop (context).run ();
            } catch (Error e) {
                error (e.message);
            }
        });
        ready.pop ();
    }

    int run (string[] args) {
        Log.set_always_fatal (LogLevelFlags.LEVEL_ERROR | LogLevelFlags.LEVEL_CRITICAL);
        var bus = private_bus ();
        if (bus == null || !Gtk.init_check ()) {
            return 77;
        }
        serve_accounts (bus.get_bus_address ());
        Granite.init ();
        var status = Test.run ();
        // Leaving without waiting for the connections, which the libraries keep
        bus.stop ();
        Process.exit (status);
    }
}
