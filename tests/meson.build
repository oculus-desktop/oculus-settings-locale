# Built only for `meson test`
src = meson.project_source_root() / 'src'

foreach schema : [meson.project_source_root() / 'data' / 'locale.gschema.xml', 'org.gnome.GWeather4.gschema.xml']
    configure_file(input: schema, output: '@PLAINNAME@', copy: true)
endforeach

schemas = custom_target(
    'test-schemas',
    output: 'gschemas.compiled',
    command: [find_program('glib-compile-schemas'), '--strict', '--targetdir=@OUTDIR@', meson.current_build_dir()],
    build_by_default: false,
)

test('locale', executable(
    'test-locale',
    'LocaleTest.vala',
    'Helpers.vala',
    src / 'Utils.vala',
    src / 'LocaleManager.vala',
    src / 'Widgets' / 'LanguageListBox.vala',
    src / 'Widgets' / 'LocaleView.vala',
    src / 'Widgets' / 'LocaleSetting.vala',
    src / 'Widgets' / 'Preview.vala',
    constants,
    css_gresource,
    dependencies: [
        dependency('accountsservice'),
        dependency('gio-2.0'),
        dependency('gnome-desktop-4'),
        dependency('granite-9'),
        dependency('gtk4'),
        dependency('ibus-1.0'),
        adw_dep,
        polkit_dep,
        switchboard_dep,
        meson.get_compiler('vala').find_library('monetary', dirs: meson.project_source_root() / 'vapi'),
        meson.get_compiler('vala').find_library('posix'),
    ],
    build_by_default: false,
), env: {'GSETTINGS_SCHEMA_DIR': meson.current_build_dir(), 'GSETTINGS_BACKEND': 'memory'}, depends: schemas)
