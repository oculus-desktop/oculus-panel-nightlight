# Built only for `meson test`
nightlight_test = executable(
    'test-nightlight',
    'NightlightTest.vala',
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

# A bus of its own, where the test stands in for gnome-settings-daemon
dbus_run_session = find_program('dbus-run-session', required: false)
if dbus_run_session.found()
    test('nightlight', dbus_run_session, args: ['--', nightlight_test], timeout: 60,
         env: ['SCHEMA_SOURCE=' + meson.current_source_dir()])
endif
