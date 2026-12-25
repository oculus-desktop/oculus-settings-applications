/* SPDX-License-Identifier: GPL-3.0-or-later */
// Flatpak installations of the test's own, filled by the real flatpak tool from apps made here

namespace Fixtures {
    // Before anything uses libflatpak
    void sandbox () {
        Environment.set_variable ("FLATPAK_USER_DIR", Common.root + "/flatpak-user", true);
        Environment.set_variable ("FLATPAK_SYSTEM_DIR", Common.root + "/flatpak-system", true);
        Environment.set_variable ("FLATPAK_CONFIG_DIR", Common.root + "/flatpak-config", true);
        Environment.set_variable ("FLATPAK_SYSTEM_CACHE_DIR", Common.root + "/flatpak-cache", true);
    }

    void flatpak (string[] args) {
        string[] argv = { "flatpak" };
        foreach (unowned var arg in args) {
            argv += arg;
        }
        try {
            string output, errors;
            int status;
            Process.spawn_sync (null, argv, null, SpawnFlags.SEARCH_PATH, null, out output, out errors, out status);
            if (status != 0) {
                error ("%s failed: %s", string.joinv (" ", argv), errors);
            }
        } catch (Error e) {
            error (e.message);
        }
    }

    // Puts an app or a runtime into a repository
    void export (string repo, string id, bool runtime, string extra = "") {
        var dir = "%s/build/%s".printf (Common.root, id);
        var group = runtime ? "Runtime" : "Application";
        Common.put (dir + "/metadata", "[%s]\nname=%s\nruntime=org.example.Platform/%s/1\n%s".printf (
            group, id, Flatpak.get_default_arch (), extra));
        Common.put (dir + (runtime ? "/usr/readme" : "/files/readme"), id);
        DirUtils.create_with_parents (dir + "/files", 0700);
        DirUtils.create_with_parents (dir + "/export", 0700);
        if (runtime) {
            flatpak ({ "build-export", "--runtime", "--disable-sandbox", repo, dir, "1" });
        } else {
            flatpak ({ "build-export", "--disable-sandbox", repo, dir, "1" });
        }
    }
}
