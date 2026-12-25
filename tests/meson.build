# Built only for `meson test`
test_schemas = custom_target('test-schemas',
    input: 'test.gschema.xml',
    output: 'gschemas.compiled',
    command: [find_program('glib-compile-schemas'), '--targetdir=@OUTDIR@', meson.current_source_dir()],
    build_by_default: false
)

test_env = [
    'GSETTINGS_SCHEMA_DIR=' + meson.current_build_dir(),
    'GSETTINGS_BACKEND=memory',
    'DBUS_SYSTEM_BUS_ADDRESS=unix:path=/nonexistent',
    'XDG_CURRENT_DESKTOP=Pantheon',
    'LANGUAGE=C'
]

foreach name : ['startup', 'defaults', 'permissions', 'vr']
    test(name,
        executable(
            'test-' + name,
            name + '.vala', 'common.vala', plug_files, conf_file,
            dependencies: plug_deps,
            build_by_default: false
        ),
        depends: test_schemas,
        env: test_env
    )
endforeach
