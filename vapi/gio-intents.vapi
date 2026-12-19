/* XDG Intents from GLib 2.91, which valac's gio-unix binding does not cover yet */
[CCode (cheader_filename = "gio/gdesktopappinfo.h", lower_case_cprefix = "g_desktop_app_info_")]
namespace Intents {
    [CCode (array_length_type = "size_t")]
    public GLib.AppInfo[] get_for_intent (string interface_name, string? scope);
    public GLib.AppInfo? get_default_for_intent (string interface_name, string? scope);
    public bool set_as_default_for_intent (GLib.DesktopAppInfo info, string interface_name, string? scope) throws GLib.Error;
}
