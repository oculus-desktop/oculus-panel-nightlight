# Built only for `meson test`
nightlight_test = executable(
    'test-nightlight',
    'NightlightTest.vala',
    'Stall.vala',
    program_sources,
    gresource,
    config_file,
    dependencies: [
        dependency('glib-2.0'),
        dependency('gobject-2.0'),
        dependency('granite-7'),
        dependency('gtk4', version: '>= 4.22'),
        wingpanel_dep,
    ],
    build_by_default: false,
)

# The test starts a bus of its own, where it stands in for gnome-settings-daemon
if find_program('dbus-daemon', required: false).found()
    test('nightlight', nightlight_test, timeout: 60, env: ['SCHEMA_SOURCE=' + meson.current_source_dir()])
endif
