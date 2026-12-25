/* SPDX-License-Identifier: GPL-3.0-or-later */
// Stand-ins for the services the pages talk to, answering from a thread of their own on private buses

[DBus (name = "org.freedesktop.Accounts")]
public class FakeAccounts : Object {
    public ObjectPath find_user_by_name (string name) throws DBusError, IOError {
        return new ObjectPath ("/org/freedesktop/Accounts/User1000");
    }

    public ObjectPath find_user_by_id (int64 uid) throws DBusError, IOError {
        return new ObjectPath ("/org/freedesktop/Accounts/User1000");
    }
}

[DBus (name = "net.hadess.SwitcherooControl")]
public class FakeSwitcheroo : Object {
    public bool has_dual_gpu {
        get { return true; }
    }

    [DBus (name = "GPUs")]
    public HashTable<string, Variant>[] gpus {
        owned get {
            HashTable<string, Variant>[] result = {};
            string[] names = { "Intel Corporation UHD Graphics", "NVIDIA Corporation GeForce" };
            for (int i = 0; i < names.length; i++) {
                var gpu = new HashTable<string, Variant> (str_hash, str_equal);
                gpu["Name"] = new Variant.string (names[i]);
                gpu["Default"] = new Variant.boolean (i == 0);
                result += gpu;
            }
            return result;
        }
    }
}

[DBus (name = "org.freedesktop.UPower")]
public class FakeUPower : Object {
    public bool on_battery {
        get { return false; }
    }
}

[DBus (name = "org.freedesktop.impl.portal.PermissionStore")]
public class FakePermissionStore : Object {
    private HashTable<string, string> stored = new HashTable<string, string> (str_hash, str_equal);
    private GenericArray<string> writes = new GenericArray<string> ();

    public signal void changed (string table, string id, bool deleted, Variant data,
                                [DBus (signature = "a{sas}")] Variant permissions);

    public void set_permission (string table, bool create, string id, string app, string[] permissions)
    throws DBusError, IOError {
        lock (stored) {
            if (app == "org.example.Beta") {
                throw new DBusError.ACCESS_DENIED ("The store is read only");
            }
            stored[table + "/" + app] = string.joinv (",", permissions);
            writes.add ("%s %s %s %s".printf (table, id, app, string.joinv (",", permissions)));
        }
    }

    public string[] get_permission (string table, string id, string app) throws DBusError, IOError {
        lock (stored) {
            var value = stored[table + "/" + app];
            if (value == null) {
                throw new DBusError.FAILED ("No such entry");
            }
            return value.split (",");
        }
    }

    [DBus (visible = false)]
    public void put (string table, string app, string value) {
        lock (stored) {
            stored[table + "/" + app] = value;
        }
    }

    [DBus (visible = false)]
    public void clear () {
        lock (stored) {
            stored.remove_all ();
            writes.remove_range (0, writes.length);
        }
    }

    [DBus (visible = false)]
    public bool wrote (string line) {
        lock (stored) {
            foreach (unowned var write in writes.data) {
                if (write == line) {
                    return true;
                }
            }
        }
        return false;
    }
}

public class Services {
    public FakePermissionStore store = new FakePermissionStore ();
    private TestDBus system_bus = new TestDBus (TestDBusFlags.NONE);
    private TestDBus session_bus = new TestDBus (TestDBusFlags.NONE);
    private int ready = 0;

    // Before GTK: it must not find the person's buses. A private bus hides the display, so that is put back
    public Services (bool graphics_cards = true) {
        var display = Environment.get_variable ("DISPLAY");
        var wayland = Environment.get_variable ("WAYLAND_DISPLAY");
        system_bus.up ();
        var system = system_bus.get_bus_address ();
        session_bus.up ();
        var session = session_bus.get_bus_address ();
        Environment.set_variable ("DBUS_SYSTEM_BUS_ADDRESS", system, true);
        Environment.set_variable ("DBUS_SESSION_BUS_ADDRESS", session, true);
        if (display != null) {
            Environment.set_variable ("DISPLAY", display, true);
        }
        if (wayland != null) {
            Environment.set_variable ("WAYLAND_DISPLAY", wayland, true);
        }

        new Thread<void> ("fake-services", () => {
            var context = new MainContext ();
            context.push_thread_default ();
            try {
                var bus = connect_to (system);
                bus.register_object ("/org/freedesktop/Accounts", new FakeAccounts ());
                own (bus, "org.freedesktop.Accounts");
                if (graphics_cards) {
                    bus.register_object ("/net/hadess/SwitcherooControl", new FakeSwitcheroo ());
                    bus.register_object ("/org/freedesktop/UPower", new FakeUPower ());
                    own (bus, "net.hadess.SwitcherooControl");
                    own (bus, "org.freedesktop.UPower");
                }

                var portal = connect_to (session);
                portal.register_object ("/org/freedesktop/impl/portal/PermissionStore", store);
                own (portal, "org.freedesktop.impl.portal.PermissionStore");
            } catch (Error e) {
                error (e.message);
            }
            AtomicInt.set (ref ready, 1);
            new MainLoop (context).run ();
        });
        while (AtomicInt.get (ref ready) == 0) {
            Thread.usleep (1000);
        }
    }

    private static DBusConnection connect_to (string address) throws Error {
        var bus = new DBusConnection.for_address_sync (address,
            DBusConnectionFlags.AUTHENTICATION_CLIENT | DBusConnectionFlags.MESSAGE_BUS_CONNECTION);
        bus.exit_on_close = false;
        return bus;
    }

    private static void own (DBusConnection bus, string name) throws Error {
        bus.call_sync ("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "RequestName",
                       new Variant ("(su)", name, 0), null, DBusCallFlags.NONE, -1);
    }

    public void stop () {
        session_bus.stop ();
        system_bus.stop ();
    }
}
