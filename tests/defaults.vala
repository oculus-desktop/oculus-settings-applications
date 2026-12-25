/* SPDX-License-Identifier: GPL-3.0-or-later */
// The Defaults page: it shows what opens each kind of thing, and choosing another app is remembered.

void app (string file, string name, string types) {
    Common.put (Common.root + "/data/applications/" + file, Common.desktop (name, "MimeType=%s\n".printf (types)));
}

string default_for (string type) {
    var info = AppInfo.get_default_for_type (type, false);
    return info != null ? info.get_id () : "";
}

Defaults.Plug page;
Gtk.Window window;

void set_up_page (void* fixture) {
    page = new Defaults.Plug ();
    window = new Gtk.Window () { child = page };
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
}

void test_page () {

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

    Value name = {};
    assert_true (browser.expression.evaluate (browser.model.get_item (0), ref name));
    assert_cmpstr (name.get_string (), CompareOperator.EQ, "First Browser");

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
    var suite = new TestSuite ("defaults");
    Common.add_case (suite, "page", set_up_page, (fixture) => test_page (), tear_down_page);
    TestSuite.get_root ().add_suite ((owned) suite);
    return Common.run_suites ();
}
