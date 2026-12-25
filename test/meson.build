bootc_test = executable(
    'bootc-status-test',
    files('BootcStatusTest.vala'),
    dependencies: [
        bootc_status_dep,
        glib_dep,
        dependency('gio-2.0'),
        dependency('json-glib-1.0'),
        meson.get_compiler('vala').find_library('posix')
    ],
)

test('bootc-status', bootc_test, args: [meson.current_source_dir() / 'fixtures'])

# The page and its dialogs, against stand-ins for the settings daemon and logind on a private bus
schemas = gnome.compile_schemas(build_by_default: false, depend_files: 'plug.gschema.xml')

test(
    'plug',
    executable(
        'plug-test',
        'PlugTest.vala',
        plug_files,
        config_vala,
        css_gresource,
        dependencies: plug_deps,
        build_by_default: false,
    ),
    env: ['GSETTINGS_BACKEND=memory', 'GSETTINGS_SCHEMA_DIR=' + meson.current_build_dir()],
    depends: schemas,
    timeout: 120,
)
