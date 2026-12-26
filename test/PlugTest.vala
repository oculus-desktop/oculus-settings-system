/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

// The real page and its dialogs. The update daemon and logind are stand-ins on a private bus the test owns; rpm is a fake
// program on the PATH.

[DBus (name = "io.elementary.settings_daemon.SystemUpdate")]
public class FakeUpdates : Object {
    public signal void state_changed ();

    internal SystemUpdate.State state = SystemUpdate.State.UP_TO_DATE;
    internal string message = "";
    internal uint percentage = 0;
    internal uint64 remaining = 0;
    internal string[] packages = {};
    internal int updates = 0;
    internal int cancels = 0;
    internal int checks = 0;

    public SystemUpdate.CurrentState get_current_state () throws GLib.Error {
        return { state, message, percentage, remaining };
    }

    public SystemUpdate.UpdateDetails get_update_details () throws GLib.Error {
        return { packages, 2000000, { SystemUpdate.UpdateInfo.SECURITY } };
    }

    public void cancel () throws GLib.Error {
        AtomicInt.inc (ref cancels);
    }

    public void check_for_updates (bool force, bool notify) throws GLib.Error {
        AtomicInt.inc (ref checks);
    }

    public void update () throws GLib.Error {
        AtomicInt.inc (ref updates);
    }

    public int64 get_last_refresh_time () throws GLib.Error {
        return new DateTime.now_utc ().to_unix () - 7200;
    }
}

[DBus (name = "org.freedesktop.login1.Manager")]
public class FakeLogin : Object {
    internal int reboots = 0;
    internal int shutdowns = 0;
    internal int firmware = 0;

    public void reboot (bool interactive) throws GLib.Error {
        AtomicInt.inc (ref reboots);
    }

    public void power_off (bool interactive) throws GLib.Error {
        AtomicInt.inc (ref shutdowns);
    }

    public void set_reboot_to_firmware_setup (bool interactive) throws GLib.Error {
        AtomicInt.inc (ref firmware);
    }

    public string can_reboot_to_firmware_setup () throws GLib.Error {
        return "yes";
    }
}

[DBus (name = "org.gnome.SessionManager")]
public class FakeSessionManager : Object {
    public string renderer { owned get; set; default = "NVIDIA Corporation TU117M [GeForce GTX 1650]"; }
}

// The appearance settings Granite asks for at start, which the private bus has nobody else to answer
[DBus (name = "org.freedesktop.portal.Settings")]
public class FakePortal : Object {
    public Variant read (string name_space, string key) throws DBusError, IOError {
        // No preference: a colour out of range for the accent, zero for the rest
        var value = key == "accent-color"
            ? new Variant ("(ddd)", -1.0, -1.0, -1.0)
            : new Variant.uint32 (0);
        return new Variant.variant (value);
    }
}

// Stand-ins on a connection and thread of their own, because the page calls some of them synchronously. The "system
// bus" is the same private bus.
class Services {
    public DBusConnection connection;
    private MainContext context = new MainContext ();
    private MainLoop loop;
    private Thread<void> thread;

    public Services (string[] names, string[] paths, Object[] objects) {
        loop = new MainLoop (context);
        var ready = new AsyncQueue<string> ();
        thread = new Thread<void> ("services", () => {
            context.push_thread_default ();
            try {
                connection = new DBusConnection.for_address_sync (
                    Environment.get_variable ("DBUS_SESSION_BUS_ADDRESS"),
                    DBusConnectionFlags.AUTHENTICATION_CLIENT | DBusConnectionFlags.MESSAGE_BUS_CONNECTION);
                for (int i = 0; i < objects.length; i++) {
                    register (paths[i], objects[i]);
                }
                foreach (unowned var name in names) {
                    connection.call_sync ("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
                        "RequestName", new Variant ("(su)", name, 0), null, DBusCallFlags.NONE, -1);
                }
            } catch (Error e) {
                error ("%s", e.message);
            }
            ready.push ("ready");
            loop.run ();
            context.pop_thread_default ();
        });
        ready.pop ();
    }

    // register_object needs the static type to know which interface to publish
    private void register (string path, Object object) throws Error {
        if (object is FakeUpdates) {
            connection.register_object (path, (FakeUpdates) object);
        } else if (object is FakeLogin) {
            connection.register_object (path, (FakeLogin) object);
        } else if (object is FakeSessionManager) {
            connection.register_object (path, (FakeSessionManager) object);
        } else {
            connection.register_object (path, (FakePortal) object);
        }
    }

    public void quit () {
        try {
            connection.close_sync ();
        } catch (Error e) {
            error ("%s", e.message);
        }
        loop.quit ();
        thread.join ();
    }
}

// Fresh stand-ins for each case that talks to the services
FakeUpdates updates;
FakeLogin login;
FakeSessionManager session_manager;
Services services;

void set_up_services (void* fixture) {
    updates = new FakeUpdates ();
    login = new FakeLogin ();
    session_manager = new FakeSessionManager ();
    services = new Services (
        { "com.oculusdesktop.settings-daemon", "org.freedesktop.login1", "org.gnome.SessionManager" },
        { "/com/oculusdesktop/settings_daemon", "/org/freedesktop/login1", "/org/gnome/SessionManager" },
        { updates, login, session_manager });
}

void tear_down_services (void* fixture) {
    services.quit ();
}

// An rpm of the test's own at the front of the PATH
string rpm_dir;
string old_path;

void set_up_rpm (void* fixture) {
    old_path = Environment.get_variable ("PATH");
    try {
        rpm_dir = DirUtils.make_tmp ("system-test-XXXXXX");
        var rpm = Path.build_filename (rpm_dir, "rpm");
        FileUtils.set_contents (rpm, "#!/bin/sh\nprintf 'zsh\\t5.9\\tx86_64\\nbash\\t5.3\\tx86_64\\n" +
            "gpg-pubkey\\t1\\tnoarch\\nglibc\\t2.44\\tx86_64\\n'\n");
        FileUtils.chmod (rpm, 0755);
    } catch (Error e) {
        error ("%s", e.message);
    }
    Environment.set_variable ("PATH", rpm_dir + ":" + old_path, true);
}

void tear_down_rpm (void* fixture) {
    Environment.set_variable ("PATH", old_path, true);
    FileUtils.remove (Path.build_filename (rpm_dir, "rpm"));
    DirUtils.remove (rpm_dir);
}

delegate bool Condition ();

void wait_until (Condition condition) {
    var timer = new Timer ();
    while (!condition ()) {
        assert_cmpfloat (timer.elapsed (), CompareOperator.LT, 15);
        if (!MainContext.default ().iteration (false)) {
            Thread.usleep (2000);
        }
    }
}

void collect (Gtk.Widget root, Type type, GenericArray<Gtk.Widget> into) {
    if (root.get_type ().is_a (type)) {
        into.add (root);
    }
    for (var child = root.get_first_child (); child != null; child = child.get_next_sibling ()) {
        collect (child, type, into);
    }
}

GenericArray<Gtk.Widget> all (Gtk.Widget root, Type type) {
    var found = new GenericArray<Gtk.Widget> ();
    collect (root, type, found);
    return found;
}

// Every label's text, in order, joined for searching
string texts (Gtk.Widget root) {
    var result = new StringBuilder ();
    var labels = all (root, typeof (Gtk.Label));
    foreach (unowned var label in labels.data) {
        result.append (((Gtk.Label) label).label).append_c ('\n');
    }
    return result.str;
}

Gtk.Button button (Gtk.Widget root, string text) {
    var buttons = all (root, typeof (Gtk.Button));
    foreach (unowned var widget in buttons.data) {
        if (((Gtk.Button) widget).label == text) {
            return (Gtk.Button) widget;
        }
    }
    error ("no button “%s”", text);
}

T? toplevel<T> () {
    var toplevels = Gtk.Window.get_toplevels ();
    for (uint i = 0; i < toplevels.get_n_items (); i++) {
        var window = (Gtk.Window) toplevels.get_item (i);
        if (window.get_type ().is_a (typeof (T)) && window.visible) {
            return (T) window;
        }
    }
    return null;
}

void test_update_details () {
    var facts = new Gtk.StringList ({
        "version: 45.20261220", "image: ghcr.io/oculus-desktop/os-image:latest", "digest: sha256:0123456789ab",
        "download: 1500000 3", "total: 4000000000 60", "removed: nonsense", "no colon here",
        "up: kernel 7.1 -> 7.2", "add: htop 3.4-1", "rm: <old> 1.0"
    });
    var dialog = new About.BootcUpdateDialog (facts);
    var shown = texts (dialog);
    assert_true ("45.20261220" in shown);
    assert_true ("ghcr.io/oculus-desktop/os-image:latest" in shown);
    assert_true ("%s in 3 new layers".printf (format_size (1500000)) in shown);
    assert_true ("%s in 60 layers".printf (format_size (4000000000)) in shown);
    // A malformed size gets no row rather than a wrong one
    assert_false ("Replaced" in shown);
    assert_true ("0123456789ab\n" in shown);
    assert_false ("sha256:" in shown);
    assert_true ("3 package changes" in shown);
    assert_true ("kernel  <small>7.1 -&gt; 7.2</small>" in shown);
    assert_true ("&lt;old&gt;  <small>1.0</small>" in shown);
    dialog.destroy ();

    var empty = new About.BootcUpdateDialog (new Gtk.StringList (null));
    assert_false ("package changes" in texts (empty));
    assert_false ("Version" in texts (empty));
    empty.destroy ();

    var list = new About.UpdateDetailsDialog (new Gtk.StringList ({ "bash", "glibc" }));
    list.present ();
    assert_true ("2 packages will be upgraded" in texts (list));
    wait_until (() => "glibc" in texts (list));
    list.response (Gtk.ResponseType.CLOSE);
    assert_false (list.visible);
}

void test_installed_packages (void* fixture) {
    var dialog = new About.InstalledPackagesDialog ();
    dialog.present ();
    // The signing keys rpm also lists are not packages
    wait_until (() => "3 packages" in texts (dialog));
    wait_until (() => "zsh" in texts (dialog));
    assert_false ("gpg-pubkey" in texts (dialog));
    var entries = all (dialog, typeof (Gtk.SearchEntry));
    var search = (Gtk.SearchEntry) entries[0];
    search.text = "BA";
    wait_until (() => "1 of 3 packages" in texts (dialog));
    dialog.response (Gtk.ResponseType.CLOSE);
    assert_false (dialog.visible);
}

void test_blocked_apps () {
    var blocked = new About.BlockedApps ();
    blocked.set_facts ({ "up: bash 1 -> 2", "blocked: org.example.Old\torg.example.Runtime//1", "blocked: broken" });
    assert_true (blocked.any);
    var shown = texts (blocked);
    // An app with no desktop file is named by its ID
    assert_true ("org.example.Old\n" in shown);
    assert_true ("Needs org.example.Runtime//1, which the new version doesn't have" in shown);
    assert_false ("broken" in shown);

    var window = new Gtk.Window () { child = blocked };
    window.present ();
    button (blocked, "Uninstall").clicked ();
    var dialog = toplevel<Granite.MessageDialog> ();
    assert_nonnull (dialog);
    assert_cmpstr (dialog.primary_text, CompareOperator.EQ, "Uninstall org.example.Old?");
    dialog.response (Gtk.ResponseType.CANCEL);
    assert_true (button (blocked, "Uninstall").sensitive);

    blocked.set_facts ({});
    assert_false (blocked.any);
    assert_null (blocked.get_first_child ());
    window.destroy ();
}

void test_firmware () {
    var device = new Fwupd.Device ();
    device.set_name ("Dock");
    device.set_version ("1.0");
    var release = new Fwupd.Release ();
    release.set_version ("1.2");
    release.set_summary ("Fixes charging");
    release.set_vendor ("Acme");
    release.set_size (3000000);
    release.set_install_duration (150);
    release.set_description ("<p>Better</p>");
    release.add_flag (Fwupd.ReleaseFlags.IS_UPGRADE);

    var row = new About.Widgets.FirmwareUpdateRow (device, release);
    assert_true (row.is_updatable);
    assert_true ("1.0 → 1.2" in texts (row));
    bool asked = false;
    row.update.connect (() => asked = true);
    button (row, "Update").clicked ();
    assert_true (asked);
    assert_false (new About.Widgets.FirmwareUpdateRow (device, null).is_updatable);

    var view = new About.FirmwareReleaseView ();
    view.update_view (device, release);
    var shown = texts (view);
    assert_cmpstr (view.title, CompareOperator.EQ, "Dock");
    assert_true ("Fixes charging" in shown);
    assert_true ("Acme" in shown);
    assert_true ("Better\n" in shown);
    assert_true ("2 minutes" in shown);
    assert_true (format_size (3000000) in shown);
    assert_true (button (view, "Update").sensitive);

    device.set_version ("1.2");
    release.set_install_duration (10);
    view.update_view (device, release);
    assert_false (button (view, "Up to date").sensitive);
    assert_true ("less than a minute" in texts (view));

    view.update_view (device, null);
    var stacks = all (view, typeof (Gtk.Stack));
    assert_true (((Gtk.Stack) stacks[0]).visible_child is Granite.Placeholder);
}

void test_helpers (void* fixture) {
    assert_cmpstr (About.ARMPartDecoder.decode_arm_model ("0x41", "0xd03"), CompareOperator.EQ, "ARM Cortex-A53");
    assert_null (About.ARMPartDecoder.decode_arm_model ("0x41", "nonsense"));
    assert_null (About.ARMPartDecoder.decode_arm_model ("0", "0xd03"));

    // Text selected by gaining focus is unselected again; a selection made by hand is left alone
    var label = new Gtk.Label ("Device name") { selectable = true };
    var other = new Gtk.Button ();
    About.unselect_on_focus (label);
    var box = new Gtk.Box (VERTICAL, 0);
    box.append (other);
    box.append (label);
    var window = new Gtk.Window () { child = box };
    window.present ();
    wait_until (() => window.is_active);
    other.grab_focus ();
    label.grab_focus ();
    int start = 0, end = 0;
    wait_until (() => !label.get_selection_bounds (out start, out end));
    window.destroy ();

    // The page can go before GTK is done with the focus: what is left to undo keeps the widget until then
    var gone = false;
    var doomed = new Gtk.Label ("Model") { selectable = true };
    doomed.weak_ref (() => gone = true);
    About.unselect_on_focus (doomed);
    var before_it = new Gtk.Button ();
    var page = new Gtk.Box (VERTICAL, 0);
    page.append (before_it);
    page.append (doomed);
    var short_lived = new Gtk.Window () { child = page };
    short_lived.present ();
    wait_until (() => short_lived.is_active);
    before_it.grab_focus ();
    doomed.grab_focus ();
    short_lived.destroy ();
    short_lived = null;
    page = null;
    doomed = null;
    assert_false (gone);
    wait_until (() => gone);

    var manager = About.LoginManager.get_instance ();
    assert_true (manager.can_reboot_to_firmware_setup ());
    assert_no_error (manager.set_reboot_to_firmware_setup ());
    assert_true (manager.reboot ());
    assert_true (manager.shutdown ());
    assert_cmpint (AtomicInt.get (ref login.firmware), CompareOperator.EQ, 1);
    assert_cmpint (AtomicInt.get (ref login.reboots), CompareOperator.EQ, 1);
    assert_cmpint (AtomicInt.get (ref login.shutdowns), CompareOperator.EQ, 1);
}

void change (SystemUpdate.State state) {
    updates.state = state;
    updates.state_changed ();
}

void test_update_states (void* fixture) {
    var plug = new About.Plug ();
    var page = plug.get_widget ();
    assert_true (plug.get_widget () == page);
    var window = new Gtk.Window () {
        child = page,
        default_width = 800,
        default_height = 700
    };
    window.present ();
    plug.shown ();

    var pages = ((Marble.SettingsView) all (page, typeof (Marble.SettingsView))[0]).stack;
    plug.search_callback ("firmware");
    assert_cmpstr (pages.visible_child_name, CompareOperator.EQ, "firmware");
    plug.search_callback ("nowhere");
    assert_cmpstr (pages.visible_child_name, CompareOperator.EQ, "operating-system");

    var views = all (page, typeof (About.OperatingSystemView));
    var view = views[0];
    wait_until (() => "Up To Date" in texts (view));
    wait_until (() => "Last checked" in texts (view));

    updates.packages = { "bash", "glibc" };
    change (AVAILABLE);
    wait_until (() => "Updates Available" in texts (view));
    wait_until (() => "2 updates available (%s)".printf (format_size (2000000)) in texts (view));
    var update = button (view, "Download");
    assert_true (update.sensitive);
    update.clicked ();
    wait_until (() => AtomicInt.get (ref updates.updates) == 1);

    // An app the update would stop holds the download back
    updates.packages = { "blocked: org.example.Old\torg.example.Runtime" };
    change (AVAILABLE);
    wait_until (() => "Update Waiting for Your Apps" in texts (view));
    assert_false (update.sensitive);

    updates.packages = {};
    updates.message = "Fetching";
    updates.percentage = 40;
    updates.remaining = 1000000;
    change (DOWNLOADING);
    wait_until (() => "Downloading Updates" in texts (view));
    var bars = all (view, typeof (Gtk.ProgressBar));
    var bar = (Gtk.ProgressBar) bars[0];
    assert_cmpfloat (bar.fraction, CompareOperator.EQ, 0.4);
    updates.remaining = 250000;
    change (DOWNLOADING);
    wait_until (() => "%s of %s".printf (format_size (750000), format_size (1000000)) in texts (view));
    button (view, "Cancel").clicked ();
    wait_until (() => AtomicInt.get (ref updates.cancels) == 1);

    change (CHECKING);
    wait_until (() => "Checking for Updates" in texts (view));

    updates.message = "disk full";
    change (ERROR);
    wait_until (() => "Failed to download updates" in texts (view));

    change (RESTART_REQUIRED);
    wait_until (() => "Restart to Apply Update" in texts (view));
    var before = AtomicInt.get (ref login.reboots);
    button (view, "Restart").clicked ();
    wait_until (() => AtomicInt.get (ref login.reboots) == before + 1);

    // Without switcheroo-control the graphics card is named from the session's renderer, tidied up
    plug.search_callback ("hardware");
    wait_until (() => "NVIDIA® GeForce® GTX® 1650" in texts (page));

    var done = false;
    plug.search.begin ("firmware", (obj, res) => {
        var results = plug.search.end (res);
        assert_cmpstr (results["System → Firmware"], CompareOperator.EQ, "firmware");
        done = true;
    });
    wait_until (() => done);
    window.destroy ();
}

// A session that is not GNOME's has nobody to ask for the renderer
void test_no_session_manager (void* fixture) {
    try {
        services.connection.call_sync ("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
            "ReleaseName",
            new Variant ("(s)", "org.gnome.SessionManager"), null, DBusCallFlags.NONE, -1);
        var view = new About.HardwareView ();
        // The label says "Unknown Graphics" until the lookup ends, and still has to afterwards
        var timer = new Timer ();
        wait_until (() => timer.elapsed () > 0.5);
        assert_true ("Unknown Graphics" in texts (view));
    } catch (Error e) {
        error ("%s", e.message);
    }
}

void add (TestSuite suite, string name, TestFixtureFunc set_up, TestFixtureFunc body, TestFixtureFunc tear_down) {
    suite.add (new TestCase (name, set_up, body, tear_down));
}

int main (string[] args) {
    // A bus of the test's own, doubling as the system bus: the real ones are never touched. GTestDBus clears the
    // display and the runtime folder along with the bus address.
    string?[] saved = {};
    string[] keep = { "DISPLAY", "WAYLAND_DISPLAY", "XDG_RUNTIME_DIR" };
    foreach (unowned var name in keep) {
        saved += Environment.get_variable (name);
    }
    var bus = new TestDBus (TestDBusFlags.NONE);
    bus.up ();
    for (int i = 0; i < keep.length; i++) {
        if (saved[i] != null) {
            Environment.set_variable (keep[i], saved[i], true);
        }
    }
    Environment.set_variable ("DBUS_SYSTEM_BUS_ADDRESS", bus.get_bus_address (), true);

    if (!Gtk.init_check ()) {
        bus.stop ();
        return 77;
    }
    var portal = new Services ({ "org.freedesktop.portal.Desktop" }, { "/org/freedesktop/portal/desktop" },
        { new FakePortal () });
    Adw.init ();
    Granite.init ();
    Test.init (ref args);
    Log.set_always_fatal (LogLevelFlags.LEVEL_ERROR | LogLevelFlags.LEVEL_CRITICAL);

    Test.add_func ("/system/update-details", test_update_details);
    Test.add_func ("/system/blocked-apps", test_blocked_apps);
    Test.add_func ("/system/firmware", test_firmware);

    var packages = new TestSuite ("system-rpm");
    add (packages, "installed-packages", set_up_rpm, test_installed_packages, tear_down_rpm);
    TestSuite.get_root ().add_suite ((owned) packages);
    var daemons = new TestSuite ("system-services");
    add (daemons, "helpers", set_up_services, test_helpers, tear_down_services);
    add (daemons, "update-states", set_up_services, test_update_states, tear_down_services);
    add (daemons, "no-session-manager", set_up_services, test_no_session_manager, tear_down_services);
    TestSuite.get_root ().add_suite ((owned) daemons);

    var result = Test.run ();
    // The shared connections would end the process when the bus goes
    try {
        Bus.get_sync (BusType.SESSION).exit_on_close = false;
        Bus.get_sync (BusType.SYSTEM).exit_on_close = false;
    } catch (IOError e) {
        error ("%s", e.message);
    }
    portal.quit ();
    bus.stop ();
    return result;
}
