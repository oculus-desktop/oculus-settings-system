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
