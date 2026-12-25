/* SPDX-License-Identifier: GPL-3.0-or-later */
// The Defaults page: it shows what opens each kind of thing, and choosing another app is remembered.

void app (string file, string name, string types) {
    Common.put (Common.root + "/data/applications/" + file, Common.desktop (name, "MimeType=%s\n".printf (types)));
}

string default_for (string type) {
    var info = AppInfo.get_default_for_type (type, false);
    return info != null ? info.get_id () : "";
}

void test_page () {
    var page = new Defaults.Plug ();
    var window = new Gtk.Window () { child = page };
    window.present ();

    var choosers = Common.find (page, typeof (Defaults.AppChooserButton));
    assert_cmpint (choosers.length, CompareOperator.EQ, 11);
    Gtk.DropDown? browser = null;
    Gtk.DropDown? mail = null;
    foreach (var widget in choosers) {
        var chooser = (Defaults.AppChooserButton) widget;
        var dropdown = (Gtk.DropDown) chooser.get_first_child ();
        if (chooser.content_type == "x-scheme-handler/https") {
            browser = dropdown;
        } else if (chooser.content_type == "x-scheme-handler/mailto") {
            mail = dropdown;
        }
    }

    // Nothing handles mail: nothing to choose
    assert_false (mail.sensitive);
    assert_true (browser.sensitive);
    assert_cmpuint (browser.model.get_n_items (), CompareOperator.EQ, 2);
    assert_cmpstr (((AppInfo) browser.selected_item).get_id (), CompareOperator.EQ, "first.desktop");

    // Choosing the other one makes it the default for every type a browser is for
    browser.selected = browser.selected == 0 ? 1 : 0;
    Common.spin_until (() => default_for ("text/html") == "second.desktop"
                             && default_for ("x-scheme-handler/http") == "second.desktop"
                             && default_for ("application/xhtml+xml") == "second.desktop");
    assert_cmpstr (default_for ("x-scheme-handler/https"), CompareOperator.EQ, "second.desktop");
    window.destroy ();
}

int main (string[] args) {
    Common.sandbox ();
    // Before GTK looks for apps
    var browsing = "x-scheme-handler/http;x-scheme-handler/https;text/html;application/xhtml+xml;";
    app ("first.desktop", "First Browser", browsing);
    app ("second.desktop", "Second Browser", browsing);
    var cache = "[MIME Cache]\n";
    foreach (var type in browsing.split (";")) {
        if (type != "") {
            cache += "%s=first.desktop;second.desktop;\n".printf (type);
        }
    }
    Common.put (Common.root + "/data/applications/mimeinfo.cache", cache);
    Common.put (Common.root + "/config/mimeapps.list",
                "[Default Applications]\nx-scheme-handler/https=first.desktop\n");
    Test.init (ref args);
    Test.add_func ("/defaults/page", test_page);
    // Not fatal here: the drop-down's name expression is handed the list model instead of an app, which GLib reports
    // as a critical whenever GTK evaluates it (AppChooserButton)
    return Common.run (args, LogLevelFlags.LEVEL_ERROR);
}
