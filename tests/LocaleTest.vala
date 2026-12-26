// Language & Region against stand-ins for localed and AccountsService on a private bus that doubles as the system bus

[DBus (name = "org.freedesktop.Accounts.User")]
public class FakeUser : Object {
    public string language { owned get { return current_language; } }
    public string formats_locale { owned get { return current_format; } }

    private string current_language = "en_GB";
    private string current_format = "";

    [DBus (visible = false)]
    public DBusConnection bus;

    public void set_language (string language) throws Error {
        current_language = language;
        changed ("Language", language);
    }

    public void set_formats_locale (string formats_locale) throws Error {
        current_format = formats_locale;
        changed ("FormatsLocale", formats_locale);
    }

    private void changed (string name, string value) throws Error {
        var properties = new VariantBuilder (new VariantType ("a{sv}"));
        properties.add ("{sv}", name, new Variant.string (value));
        bus.emit_signal (
            null, "/org/freedesktop/Accounts/User%u".printf ((uint) Posix.getuid ()),
            "org.freedesktop.DBus.Properties", "PropertiesChanged",
            new Variant ("(sa{sv}as)", "org.freedesktop.Accounts.User", properties, null)
        );
    }
}

[DBus (name = "org.freedesktop.locale1")]
public class FakeLocaled : Object {
    public string[] locale { owned get; default = { "LANG=de_DE.UTF-8" }; }

    [DBus (visible = false)]
    public string applied = "";
    [DBus (visible = false)]
    public string keyboard = "";
    [DBus (visible = false)]
    public string refuse = "";

    public void set_locale (string[] locale, bool interactive) throws Error {
        if (refuse == "denied") {
            throw new DBusError.ACCESS_DENIED ("Not allowed");
        } else if (refuse != "") {
            throw new DBusError.FAILED (refuse);
        }
        applied = string.joinv (" ", locale);
    }

    public void set_x11_keyboard (
        string layout, string model, string variant, string options, bool convert, bool interactive
    ) throws Error {
        keyboard = layout + "|" + variant;
    }
}

// Granite's dialogs ask AccountsService about the look
[DBus (name = "org.freedesktop.Accounts")]
public class FakeAccounts : Object {
    public ObjectPath find_user_by_name (string name) throws Error {
        return new ObjectPath ("/org/freedesktop/Accounts/User%u".printf ((uint) Posix.getuid ()));
    }
}

private FakeUser user;
private FakeLocaled localed;

// The proxies are made with blocking calls, so the stand-ins answer from a thread of their own
private void start_services (string address) {
    var ready = new AsyncQueue<string> ();
    new Thread<void*> ("fake-services", () => {
        var context = new MainContext ();
        context.push_thread_default ();
        try {
            var bus = new DBusConnection.for_address_sync (
                address,
                DBusConnectionFlags.AUTHENTICATION_CLIENT | DBusConnectionFlags.MESSAGE_BUS_CONNECTION
            );
            user = new FakeUser ();
            user.bus = bus;
            localed = new FakeLocaled ();
            bus.register_object ("/org/freedesktop/Accounts/User%u".printf ((uint) Posix.getuid ()), user);
            bus.register_object ("/org/freedesktop/locale1", localed);
            bus.register_object ("/org/freedesktop/Accounts", new FakeAccounts ());
            foreach (unowned var name in new string[] { "org.freedesktop.Accounts", "org.freedesktop.locale1" }) {
                bus.call_sync (
                    "org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "RequestName",
                    new Variant ("(su)", name, (uint32) 4), null, DBusCallFlags.NONE, -1
                );
            }
        } catch (Error e) {
            error ("%s", e.message);
        }
        ready.push ("ready");
        new MainLoop (context).run ();
        return null;
    });
    ready.pop ();
}

private SwitchboardPlugLocale.LocaleManager manager () {
    return SwitchboardPlugLocale.LocaleManager.get_default ();
}

private void reset_user (string language, string format) {
    try {
        manager ();
        // Change notices arrive in order: once the marker shows, nothing older is still on its way
        user.set_language ("xx_XX");
        wait_for (() => manager ().get_user_language () == "xx_XX.UTF-8");
        user.set_formats_locale (format);
        user.set_language (language);
    } catch (Error e) {
        error ("%s", e.message);
    }
    var seen = language.contains (".UTF-8") ? language : language + ".UTF-8";
    wait_for (() => manager ().get_user_language () == seen);
}

private void user_language_gets_its_codeset_back () {
    reset_user ("fr_FR", "");
    assert_true (manager ().is_connected);
    assert_cmpstr (manager ().get_user_language (), EQ, "fr_FR.UTF-8");
    reset_user ("fr_CA.UTF-8", "");
    assert_cmpstr (manager ().get_user_language (), EQ, "fr_CA.UTF-8");
    assert_cmpstr (manager ().get_system_locale (), EQ, "de_DE.UTF-8");
}

private void format_prefers_accounts_then_settings () {
    var region = new Settings ("org.gnome.system.locale");
    reset_user ("en_GB", "nl_NL.UTF-8");
    region.set_string ("region", "it_IT.UTF-8");
    wait_for (() => manager ().get_user_format () == "nl_NL.UTF-8");

    reset_user ("en_GB", "");
    wait_for (() => manager ().get_user_format () == "it_IT.UTF-8");

    // With neither set, the format is the one this process runs under
    region.set_string ("region", "");
    assert_cmpstr (manager ().get_user_format (), EQ, Intl.setlocale (LocaleCategory.MONETARY, null));

    manager ().set_user_format ("es_ES.UTF-8");
    assert_cmpstr (region.get_string ("region"), EQ, "es_ES.UTF-8");
    wait_for (() => manager ().get_user_format () == "es_ES.UTF-8");
    assert_cmpstr (user.formats_locale, EQ, "es_ES.UTF-8");
}

private void system_language_takes_the_keyboard_layouts_along () {
    var sources = new Settings ("org.gnome.desktop.input-sources");
    sources.set_value ("sources", new Variant.parsed ("[('xkb', 'us'), ('xkb', 'de+nodeadkeys')]"));
    var done = false;
    manager ().apply_to_system.begin ("pt_BR.UTF-8", "pt_PT.UTF-8", (obj, res) => {
        try {
            manager ().apply_to_system.end (res);
        } catch (Error e) {
            error ("%s", e.message);
        }
        done = true;
    });
    wait_for (() => done);
    assert_cmpstr (
        localed.applied, EQ,
        "LANG=pt_BR.UTF-8 LC_TIME=pt_PT.UTF-8 LC_NUMERIC=pt_PT.UTF-8 " +
        "LC_MONETARY=pt_PT.UTF-8 LC_MEASUREMENT=pt_PT.UTF-8"
    );
    assert_cmpstr (localed.keyboard, EQ, "us,de|,nodeadkeys");
}

private Gtk.DropDown[] dropdowns (Gtk.Widget page) {
    // The page builds the region dropdown first
    Gtk.DropDown[] found = {};
    var widgets = all (page, typeof (Gtk.DropDown));
    for (int i = 0; i < widgets.length; i++) {
        found += (Gtk.DropDown) widgets[i];
    }
    assert_cmpint (found.length, EQ, 2);
    return found;
}

private string locales_in (Gtk.DropDown dropdown) {
    string[] locales = {};
    for (uint i = 0; i < dropdown.model.get_n_items (); i++) {
        string locale;
        dropdown.model.get_item (i).get ("locale", out locale);
        locales += locale;
    }
    return string.joinv (",", locales);
}

private bool restart_notice (Gtk.Widget page) {
    return ((Gtk.InfoBar) all (page, typeof (Gtk.InfoBar))[0]).revealed;
}

private SwitchboardPlugLocale.Widgets.LocaleSetting english_page () {
    var page = new SwitchboardPlugLocale.Widgets.LocaleSetting ();
    var locales = new Gee.HashSet<string> ();
    locales.add ("en_US.UTF-8");
    locales.add ("en_GB.UTF-8");
    var loaded = false;
    page.reload_locales.begin ("en", locales, () => loaded = true);
    wait_for (() => loaded);
    var formats = new Gee.ArrayList<string> ();
    formats.add ("en_US.UTF-8");
    formats.add ("en_GB.UTF-8");
    page.reload_formats (formats);
    return page;
}

private void region_and_format_start_on_what_the_user_has () {
    reset_user ("en_GB", "en_US.UTF-8");
    wait_for (() => manager ().get_user_format () == "en_US.UTF-8");
    var page = english_page ();
    // Sorted by country name: United Kingdom before United States
    assert_cmpstr (locales_in (dropdowns (page)[0]), EQ, "en_GB.UTF-8,en_US.UTF-8");
    assert_cmpstr (page.get_selected_locale (), EQ, "en_GB.UTF-8");
    assert_cmpstr (page.get_format (), EQ, "en_US.UTF-8");
    assert_false (button_labelled (page, "Set Language").sensitive);

    page.reload_labels ("English");
    assert_cmpstr (page.title, EQ, "English");
}

private void choosing_a_region_and_setting_it () {
    reset_user ("en_GB", "en_GB.UTF-8");
    wait_for (() => manager ().get_user_format () == "en_GB.UTF-8");
    var page = english_page ();
    dropdowns (page)[0].selected = 1;
    var set = button_labelled (page, "Set Language");
    assert_true (set.sensitive);
    assert_false (restart_notice (page));

    set.clicked ();
    assert_cmpstr (user.language, EQ, "en_US.UTF-8");
    assert_cmpstr (user.formats_locale, EQ, "en_GB.UTF-8");
    assert_true (restart_notice (page));
}

private Granite.MessageDialog? error_dialog () {
    foreach (var window in Gtk.Window.list_toplevels ()) {
        if (window is Granite.MessageDialog && window.visible) {
            return (Granite.MessageDialog) window;
        }
    }
    return null;
}

private void system_language_reports_only_real_failures () {
    reset_user ("en_GB", "en_GB.UTF-8");
    wait_for (() => manager ().get_user_format () == "en_GB.UTF-8");
    var page = english_page ();
    var system = button_labelled (page, "Set System Language");

    localed.refuse = "Disk is full";
    system.clicked ();
    wait_for (() => error_dialog () != null);
    var dialog = error_dialog ();
    assert_true (dialog.secondary_text.contains ("Disk is full"));
    assert_false (restart_notice (page));
    dialog.response (Gtk.ResponseType.CLOSE);

    // Cancelling the password prompt is not an error to show
    localed.refuse = "denied";
    system.clicked ();
    for (int i = 0; i < 100; i++) {
        MainContext.default ().iteration (false);
        Thread.usleep (5000);
    }
    assert_null (error_dialog ());

    localed.refuse = "";
    system.clicked ();
    wait_for (() => restart_notice (page));
    assert_cmpstr (localed.applied.split (" ")[0], EQ, "LANG=en_GB.UTF-8");
}

private void temperature_choice_is_saved () {
    var weather = new Settings ("org.gnome.GWeather4");
    weather.set_string ("temperature-unit", "fahrenheit");
    var page = new SwitchboardPlugLocale.Widgets.LocaleSetting ();
    var checks = all (page, typeof (Gtk.CheckButton));
    Gtk.CheckButton? celsius = null, fahrenheit = null, automatic = null;
    for (int i = 0; i < checks.length; i++) {
        var check = (Gtk.CheckButton) checks[i];
        if (check.label == "Celsius") {
            celsius = check;
        } else if (check.label == "Fahrenheit") {
            fahrenheit = check;
        } else {
            automatic = check;
        }
    }
    assert_true (fahrenheit.active);
    celsius.active = true;
    assert_cmpstr (weather.get_string ("temperature-unit"), EQ, "centigrade");
    automatic.active = true;
    assert_cmpstr (weather.get_string ("temperature-unit"), EQ, "default");
    fahrenheit.active = true;
    assert_cmpstr (weather.get_string ("temperature-unit"), EQ, "fahrenheit");
}

private void language_list_marks_the_current_one () {
    reset_user ("fr_FR", "");
    var list = new SwitchboardPlugLocale.Widgets.LanguageListBox ();
    var locales = new Gee.ArrayList<string> ();
    locales.add ("fr_FR.UTF-8");
    locales.add ("en_US.UTF-8");
    locales.add ("en_GB.UTF-8");
    list.reload_languages (locales);

    // One row per language, however many countries speak it, with the person's own selected
    assert_nonnull (list.listbox.get_row_at_index (1));
    assert_null (list.listbox.get_row_at_index (2));
    assert_cmpstr (list.get_selected_language_code (), EQ, "fr");
    assert_nonnull (list.get_selected_language_name ());
    assert_cmpint (all (list.listbox.get_selected_row (), typeof (Gtk.CheckButton)).length, EQ, 1);

    list.listbox.unselect_all ();
    assert_null (list.get_selected_language_code ());
    assert_null (list.get_selected_language_name ());
}

private void preview_leaves_the_locale_as_it_was () {
    var preview = new SwitchboardPlugLocale.Widgets.Preview ();
    var before = Intl.setlocale (LocaleCategory.ALL, null);
    preview.reload_languages ("C");
    assert_cmpstr (Intl.setlocale (LocaleCategory.ALL, null), EQ, before);
    assert_true (has_text (preview, "1234.56"));
    assert_true (has_text (preview, new DateTime.now_local ().format ("%x")));
}

private class Fixture {
    private unowned TestFunc body;
    private bool ready = false;

    public Fixture (TestFunc body) {
        this.body = body;
    }

    public void set_up () {
        localed.refuse = "";
        localed.applied = "";
        localed.keyboard = "";
        ready = true;
    }

    public void run () {
        body ();
    }

    // GLib also calls this when it frees a case that never ran
    public void tear_down () {
        if (!ready) {
            return;
        }
        ready = false;
        foreach (var window in Gtk.Window.list_toplevels ()) {
            window.destroy ();
        }
        foreach (unowned var id in new string[] {
            "org.gnome.system.locale", "org.gnome.desktop.input-sources", "org.gnome.GWeather4"
        }) {
            var settings = new Settings (id);
            foreach (unowned var key in settings.settings_schema.list_keys ()) {
                settings.reset (key);
            }
        }
        // Back to what the stand-in starts with
        reset_user ("en_GB", "");
    }
}

private GenericArray<Fixture> fixtures;

private void add (TestSuite suite, string name, TestFunc body) {
    var fixture = new Fixture (body);
    fixtures.add (fixture);
    suite.add (new TestCase (name, fixture.set_up, (TestFixtureFunc) fixture.run, fixture.tear_down));
}

public static int main (string[] args) {
    if (!start_display_and_bus ()) {
        return 77;
    }
    // Everything the panel reads from the system bus is a stand-in
    Environment.set_variable ("DBUS_SYSTEM_BUS_ADDRESS", test_bus.get_bus_address (), true);

    Intl.setlocale (LocaleCategory.ALL, "C.UTF-8");
    Test.init (ref args);
    Log.set_always_fatal (LogLevelFlags.LEVEL_ERROR | LogLevelFlags.LEVEL_CRITICAL);
    start_services (test_bus.get_bus_address ());
    SwitchboardPlugLocale.Utils.init ();
    Gtk.Application app;
    try {
        app = new Gtk.Application ("com.oculusdesktop.settings.locale.test", ApplicationFlags.NON_UNIQUE);
        app.register ();
    } catch (Error e) {
        error ("%s", e.message);
    }

    fixtures = new GenericArray<Fixture> ();
    var manager_suite = new TestSuite ("manager");
    add (manager_suite, "language", user_language_gets_its_codeset_back);
    add (manager_suite, "format", format_prefers_accounts_then_settings);
    add (manager_suite, "system", system_language_takes_the_keyboard_layouts_along);
    TestSuite.get_root ().add_suite ((owned) manager_suite);
    var page_suite = new TestSuite ("page");
    add (page_suite, "current", region_and_format_start_on_what_the_user_has);
    add (page_suite, "set-language", choosing_a_region_and_setting_it);
    add (page_suite, "system-language", system_language_reports_only_real_failures);
    add (page_suite, "temperature", temperature_choice_is_saved);
    TestSuite.get_root ().add_suite ((owned) page_suite);
    var list_suite = new TestSuite ("list");
    add (list_suite, "current", language_list_marks_the_current_one);
    TestSuite.get_root ().add_suite ((owned) list_suite);
    var preview_suite = new TestSuite ("preview");
    add (preview_suite, "restores-locale", preview_leaves_the_locale_as_it_was);
    TestSuite.get_root ().add_suite ((owned) preview_suite);
    var result = Test.run ();
    test_bus.stop ();
    return result;
}
