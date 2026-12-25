/* SPDX-License-Identifier: GPL-3.0-or-later */
// The graphics card choices, and the sidebar rows of the apps page.

void test_gpu_choices () {
    var gpu = Permissions.Backend.GpuSettings.get_default ();
    // No second graphics card to be had: there is nothing to choose between
    assert_false (gpu.available);
    assert_cmpstr (gpu.get_gpu_name (true), CompareOperator.EQ, "Default");

    assert_cmpstr (string.joinv (",", gpu.get_choices ("a.b")), CompareOperator.EQ, "default,default");
    // Left alone, an app gets the card it asks for
    assert_true (gpu.use_default_gpu ("a.b", false));
    assert_false (gpu.use_default_gpu ("a.b", true));

    gpu.set_choices ("a.b", "discrete", "integrated");
    gpu.set_choices ("c.d", "integrated", "default");
    assert_cmpstr (string.joinv (",", gpu.get_choices ("a.b")), CompareOperator.EQ, "discrete,integrated");
    assert_false (gpu.use_default_gpu ("a.b", false));
    assert_true (gpu.use_default_gpu ("c.d", true));

    // Going back to the default drops that app's entry and no other
    gpu.set_choices ("a.b", "default", "default");
    var settings = new Settings ("io.elementary.settings-daemon.graphics");
    assert_cmpuint ((uint) settings.get_value ("app-gpu").n_children (), CompareOperator.EQ, 1);
    assert_cmpstr (gpu.get_choices ("c.d")[0], CompareOperator.EQ, "integrated");
}

void test_game_row () {
    Common.put (Common.root + "/data/applications/net.lutris.game-1.desktop",
                Common.desktop ("A Game", "PrefersNonDefaultGPU=true\n"));
    var launcher = new DesktopAppInfo ("net.lutris.game-1.desktop");
    assert_nonnull (launcher);
    var app = new Permissions.Backend.App.game (launcher);
    assert_true (app.is_game);
    assert_cmpstr (app.id, CompareOperator.EQ, "net.lutris.game-1");
    assert_cmpstr (app.name, CompareOperator.EQ, "A Game");
    assert_true (app.prefers_nondefault_gpu);

    var row = new Permissions.SidebarRow (app);
    var header = (Granite.HeaderLabel) Common.find (row, typeof (Granite.HeaderLabel))[0];
    assert_cmpstr (header.label, CompareOperator.EQ, "A Game");
    assert_cmpstr (header.secondary_text, CompareOperator.EQ, "Game");
}

int main (string[] args) {
    Common.sandbox ();
    Test.init (ref args);
    Test.add_func ("/permissions/gpu-choices", test_gpu_choices);
    Test.add_func ("/permissions/game-row", test_game_row);
    return Common.run (args);
}
