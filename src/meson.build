plug_files = files(
    'Plug.vala',
    'DBus' / 'SystemUpdate.vala',
    'Interfaces/FirmwareClient.vala',
    'Interfaces/LoginManager.vala',
    'Utils/ARMPartDecoder.vala',
    'Utils/BootcStatus.vala',
    'Utils/FirmwareLogo.vala',
    'Utils/FocusSelection.vala',
    'Views/FirmwareReleaseView.vala',
    'Views/FirmwareView.vala',
    'Views/HardwareView.vala',
    'Views/OperatingSystemView.vala',
    'Widgets/FirmwareUpdateRow.vala',
    'Widgets' / 'BlockedApps.vala',
    'Widgets' / 'BootcUpdateDialog.vala',
    'Widgets' / 'GraphicsDetails.vala',
    'Widgets' / 'InstalledPackagesDialog.vala',
    'Widgets' / 'NvidiaSecureBoot.vala',
    'Widgets' / 'UpdateDetailsDialog.vala'
)

switchboard_dep = dependency('switchboard-3')
switchboard_plugsdir = switchboard_dep.get_variable('plugsdir', pkgconfig_define: ['libdir', libdir])

config_data = configuration_data()
config_data.set('GETTEXT_PACKAGE', gettext_name)
config_data.set('LOCALEDIR', join_paths(get_option('prefix'), get_option('localedir')))
config_vala = configure_file(
    input: 'Config.vala.in',
    output: '@BASENAME@',
    configuration: config_data
)

plug_deps = [
    fwupd_dep,
    glib_dep,
    dependency('gio-2.0'),
    dependency('gobject-2.0'),
    dependency('granite-7'),
    dependency('marble-7'),
    dependency('marble-core-1'),  # for the types in Marble's vapi
    dependency('gtk4'),
    dependency('libadwaita-1'),
    dependency('libgtop-2.0'),
    dependency('libsoup-3.0'),
    dependency('gudev-1.0'),
    dependency('udisks2'),
    dependency('polkit-gobject-1'),
    dependency('json-glib-1.0'),
    dependency('flatpak'),
    appstream_dep,
    meson.get_compiler('vala').find_library('posix'),
    switchboard_dep
]

shared_module(
    meson.project_name(),
    plug_files,
    config_vala,
    css_gresource,
    dependencies: plug_deps,
    install: true,
    install_dir : join_paths(switchboard_plugsdir, 'hardware')
)

# Parser sources shared with the unit tests (no GUI dependencies)
bootc_status_dep = declare_dependency(sources: files('Utils/BootcStatus.vala'))
