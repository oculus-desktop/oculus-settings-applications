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
    'XDG_CURRENT_DESKTOP=Pantheon',
    'LANGUAGE=C'
]

foreach name : ['startup', 'defaults', 'permissions', 'vr']
    test(name,
        executable(
            'test-' + name,
            name + '.vala', 'common.vala', 'services.vala', plug_files, conf_file,
            dependencies: plug_deps,
            build_by_default: false
        ),
        depends: test_schemas,
        env: test_env
    )
endforeach

# The whole page, against private buses with stand-in services and Flatpak installations of its own
test('apps',
    executable(
        'test-apps',
        'apps.vala', 'common.vala', 'services.vala', 'flatpak.vala', plug_files, conf_file,
        dependencies: plug_deps,
        build_by_default: false
    ),
    depends: test_schemas,
    env: test_env
)

# Changes a system installation of its own; needs root, as CI has, and skips otherwise
test('sources',
    executable(
        'test-sources',
        'sources.vala', 'common.vala', 'services.vala', 'flatpak.vala', plug_files, conf_file,
        dependencies: plug_deps,
        build_by_default: false
    ),
    depends: test_schemas,
    env: test_env
)
