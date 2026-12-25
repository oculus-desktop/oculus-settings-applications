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

// The settings are read once per program, so a computer that offers no choice is one of its own
void test_no_gpu_choice () {
    if (Test.subprocess ()) {
        var path = Common.root + "/gpu-mode.json";
        Common.put (path, "{\"gpu_choice\":false}");
        Permissions.Backend.GpuSettings.status_path = path;
        var gpu = Permissions.Backend.GpuSettings.get_default ();
        assert_false (gpu.available);
        // Once there is a choice again, a single graphics card still leaves nothing to choose
        Common.put (path, "{\"gpu_choice\":true}");
        assert_false (gpu.available);
        return;
    }
    Test.trap_subprocess (null, 0, 0);
    Test.trap_assert_passed ();
}

void set_up_choices (void* fixture) {
    new Settings ("io.elementary.settings-daemon.graphics").reset ("app-gpu");
}

void tear_down_choices (void* fixture) {
    set_up_choices (fixture);
}

int main (string[] args) {
    Common.sandbox ();
    Test.init (ref args);
    var suite = new TestSuite ("permissions");
    Common.add_case (suite, "gpu-choices", set_up_choices, (fixture) => test_gpu_choices (), tear_down_choices);
    Common.add_case (suite, "game-row", set_up_choices, (fixture) => test_game_row (), tear_down_choices);
    Common.add_case (suite, "no-gpu-choice", set_up_choices, (fixture) => test_no_gpu_choice (), tear_down_choices);
    TestSuite.get_root ().add_suite ((owned) suite);
    return Common.run_suites ();
}
