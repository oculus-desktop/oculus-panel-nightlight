/* The indicator and its popover against a fake gnome-settings-daemon colour service */

[CCode (cname = "g_assert_cmpint", cheader_filename = "glib.h")]
extern void assert_cmpint64 (int64 n1, CompareOperator cmp, int64 n2);

[DBus (name = "org.gnome.SettingsDaemon.Color")]
public class FakeColor : Object {
    private bool _disabled = false;
    private bool _active = true;
    [DBus (visible = false)]
    public DBusConnection connection;
    [DBus (visible = false)]
    public int writes = 0;

    public bool disabled_until_tomorrow {
        get { return _disabled; }
        set {
            _disabled = value;
            writes++;
        }
    }

    public bool night_light_active {
        get { return _active; }
    }

    /* The daemon changing something by itself */
    [DBus (visible = false)]
    public void change (string property, bool value) {
        if (property == "NightLightActive") {
            _active = value;
        } else {
            _disabled = value;
        }
        var changed = new VariantBuilder (VariantType.VARDICT);
        changed.add ("{sv}", property, new Variant.boolean (value));
        try {
            connection.emit_signal (null, "/org/gnome/SettingsDaemon/Color", "org.freedesktop.DBus.Properties",
                                    "PropertiesChanged",
                                    new Variant ("(s@a{sv}@as)", "org.gnome.SettingsDaemon.Color", changed.end (),
                                                 new Variant.strv ({})));
        } catch (Error e) {
            error (e.message);
        }
    }
}

FakeColor color;

void wait_for (owned SourceFunc done) {
    var until = get_monotonic_time () + 5 * TimeSpan.SECOND;
    while (!done ()) {
        assert_cmpint64 (get_monotonic_time (), CompareOperator.LT, until);
        if (!MainContext.default ().iteration (false)) {
            Thread.usleep (1000);
        }
    }
}

Gtk.Widget? find (Gtk.Widget root, Type type) {
    if (root.get_type ().is_a (type)) {
        return root;
    }
    for (var child = root.get_first_child (); child != null; child = child.get_next_sibling ()) {
        var found = find (child, type);
        if (found != null) {
            return found;
        }
    }
    return null;
}

void test_indicator_follows_the_daemon () {
    var indicator = new Nightlight.Indicator ();
    var icon = (NightlightIndicator.Symbol) indicator.get_display_widget ();
    assert_true (indicator.get_display_widget () == icon);
    // Once the proxy is there, the icon is shown because Night Light is running
    wait_for (() => indicator.visible);
    assert_cmpstr (icon.state, CompareOperator.EQ, "active");
    assert_true (icon.tooltip_markup.has_prefix ("Night Light is on"));
    var popover = indicator.get_widget ();
    var snooze = (Granite.SwitchModelButton) find (popover, typeof (Granite.SwitchModelButton));
    var scale = (Gtk.Scale) find (popover, typeof (Gtk.Scale));
    assert_false (snooze.active);

    color.change ("DisabledUntilTomorrow", true);
    wait_for (() => icon.state == "disabled");
    assert_true (icon.tooltip_markup.has_prefix ("Night Light is snoozed"));
    assert_true (snooze.active);
    assert_false (scale.get_parent ().sensitive);

    // Turning snooze off in the popover reaches the daemon
    color.writes = 0;
    snooze.active = false;
    wait_for (() => color.writes == 1);
    assert_false (color.disabled_until_tomorrow);
    wait_for (() => icon.state == "active" && scale.get_parent ().sensitive);

    // As does a middle click
    var controllers = icon.observe_controllers ();
    for (var i = 0; i < controllers.get_n_items (); i++) {
        var click = controllers.get_item (i) as Gtk.GestureClick;
        if (click != null && click.button == Gdk.BUTTON_MIDDLE) {
            click.pressed (1, 0, 0);
        }
    }
    wait_for (() => color.disabled_until_tomorrow);
    wait_for (() => icon.state == "disabled");

    color.change ("NightLightActive", false);
    wait_for (() => !indicator.visible);
}

void test_popover_follows_settings () {
    var settings = new Settings ("org.gnome.settings-daemon.plugins.color");
    settings.set_uint ("night-light-temperature", 3000);
    var popover = new Nightlight.Widgets.PopoverWidget ();
    var snooze = (Granite.SwitchModelButton) find (popover, typeof (Granite.SwitchModelButton));
    var scale = (Gtk.Scale) find (popover, typeof (Gtk.Scale));
    assert_cmpfloat (scale.get_value (), CompareOperator.EQ, 3000);
    assert_cmpstr (snooze.description, CompareOperator.EQ, "Disabled until sunrise");

    // Granite appends its description label again on every change after the first, which GTK reports
    var fatal = Log.set_always_fatal (LogLevelFlags.LEVEL_ERROR);
    settings.set_boolean ("night-light-schedule-automatic", false);
    assert_cmpstr (snooze.description, CompareOperator.EQ, "Disabled until tomorrow");
    Log.set_always_fatal (fatal);

    // Dragging is written once, after a pause, with where it ended
    var writes = 0;
    settings.changed["night-light-temperature"].connect (() => writes++);
    scale.set_value (4000);
    scale.set_value (4500);
    assert_cmpuint (settings.get_uint ("night-light-temperature"), CompareOperator.NE, 4500);
    wait_for (() => settings.get_uint ("night-light-temperature") == 4500);
    assert_cmpint (writes, CompareOperator.EQ, 1);
}

public int main (string[] args) {
    // The panel's schema, compiled where only this test looks
    string schemas;
    try {
        schemas = DirUtils.make_tmp ("nightlight-test-XXXXXX");
        uint8[] xml;
        File.new_for_path (Environment.get_variable ("SCHEMA_SOURCE")).get_child ("test.gschema.xml")
            .load_contents (null, out xml, null);
        FileUtils.set_data (Path.build_filename (schemas, "test.gschema.xml"), xml);
        new Subprocess (SubprocessFlags.NONE, "glib-compile-schemas", schemas).wait_check ();
    } catch (Error e) {
        error (e.message);
    }
    Environment.set_variable ("GSETTINGS_SCHEMA_DIR", schemas, true);
    Environment.set_variable ("GSETTINGS_BACKEND", "memory", true);
    Environment.set_variable ("GDK_DEBUG", "no-portals", true);

    Test.init (ref args);
    Log.set_always_fatal (LogLevelFlags.LEVEL_ERROR | LogLevelFlags.LEVEL_CRITICAL);
    if (!Gtk.init_check () || Environment.get_variable ("DBUS_SESSION_BUS_ADDRESS") == null) {
        return 77;
    }
    Granite.init ();

    color = new FakeColor ();
    try {
        color.connection = Bus.get_sync (BusType.SESSION);
        color.connection.register_object ("/org/gnome/SettingsDaemon/Color", color);
    } catch (Error e) {
        error (e.message);
    }
    var owned_name = false;
    Bus.own_name (BusType.SESSION, "org.gnome.SettingsDaemon.Color", BusNameOwnerFlags.NONE, null,
                  () => owned_name = true, () => error ("the name was lost"));
    wait_for (() => owned_name);

    Test.add_func ("/nightlight/indicator", test_indicator_follows_the_daemon);
    Test.add_func ("/nightlight/popover", test_popover_follows_settings);
    return Test.run ();
}
