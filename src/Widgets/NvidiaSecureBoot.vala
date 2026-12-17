/*
 * Copyright 2025 Oculus Desktop
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

/**
 * Shown under the graphics information when bundled kernel modules (NVIDIA, Razer, Xbox adapter) cannot load because
 * the machine uses Secure Boot and the Universal Blue module-signing key (the one Easy Anti-Cheat accepts) is not
 * enrolled yet. /usr/libexec/oculus-nvidia-mok
 * (os-image) writes the state to /run/oculus/mok-status.json at every boot and when such hardware appears.
 */
public class About.NvidiaSecureBoot : Gtk.Box {
    private const string STATUS_PATH = "/run/oculus/mok-status.json";
    private const string HELPER = "/usr/libexec/oculus-nvidia-mok";
    // Fixed and public on purpose (Universal Blue does the same): MokManager only needs proof that someone is at the
    // keyboard during boot. Keep in sync with os-image's oculus-nvidia-mok and oculus-initial-setup.
    private const string MOK_PASSWORD = "universalblue";

    private Gtk.Label message_label;
    private Gtk.Button action_button;
    private GLib.FileMonitor? monitor = null;
    private string status = "not-needed";

    construct {
        orientation = HORIZONTAL;
        spacing = 12;
        visible = false;
        margin_top = 6;

        message_label = new Gtk.Label ("") {
            wrap = true,
            xalign = 0,
            hexpand = true
        };

        action_button = new Gtk.Button ();
        action_button.add_css_class (Granite.CssClass.SUGGESTED);
        action_button.valign = CENTER;
        action_button.clicked.connect (on_action);

        append (new Gtk.Image.from_icon_name ("dialog-warning-symbolic"));
        append (message_label);
        append (action_button);

        var file = GLib.File.new_for_path (STATUS_PATH);
        try {
            monitor = file.monitor_file (NONE);
            monitor.changed.connect (() => refresh.begin ());
        } catch (Error e) {
            debug ("Cannot monitor %s: %s", STATUS_PATH, e.message);
        }

        refresh.begin ();
    }

    private async void refresh () {
        status = "not-needed";
        try {
            uint8[] contents;
            yield GLib.File.new_for_path (STATUS_PATH).load_contents_async (null, out contents, null);
            var parser = new Json.Parser ();
            parser.load_from_data ((string) contents);
            status = parser.get_root ().get_object ().get_string_member_with_default ("status", "not-needed");
        } catch (Error e) {
            debug ("No Secure Boot status: %s", e.message);
        }

        switch (status) {
            case "needs-enrollment":
                message_label.label = _("Some hardware on this computer needs a one-time Secure Boot approval before it can be used.");
                action_button.label = _("Set Up…");
                action_button.visible = true;
                visible = true;
                break;
            case "pending-reboot":
                message_label.label = _("Restart to finish the Secure Boot approval. On the blue screen, choose “Enroll MOK” and enter the password %s. If “Delete MOK” is offered too, do the same for it: it removes the earlier Oculus key.").printf (MOK_PASSWORD);
                action_button.label = _("Restart…");
                action_button.visible = true;
                visible = true;
                break;
            default:
                visible = false;
                break;
        }
    }

    private void on_action () {
        if (status == "pending-reboot") {
            restart ();
        } else {
            enroll.begin ();
        }
    }

    private async void enroll () {
        try {
            var process = new GLib.Subprocess (
                GLib.SubprocessFlags.STDERR_MERGE | GLib.SubprocessFlags.STDOUT_PIPE,
                "pkexec", HELPER, "enroll"
            );
            string? output;
            yield process.communicate_utf8_async (null, null, out output, null);
            if (!process.get_successful ()) {
                throw new GLib.IOError.FAILED ("%s", output ?? "");
            }
        } catch (Error e) {
            critical ("Could not queue key enrollment: %s", e.message);
            show_dialog (_("Couldn’t Start Setup"), _("The Secure Boot approval could not be prepared. Try again."), false);
            return;
        }

        yield refresh ();
        show_dialog (
            _("Restart to Finish"),
            _("After restarting, a blue screen appears. Choose “Enroll MOK”, then “Continue”, enter this password, and choose “Reboot”:\n\n<b>%s</b>")
                .printf (MOK_PASSWORD),
            true
        );
    }

    private void show_dialog (string heading, string body, bool offer_restart) {
        var dialog = new Adw.AlertDialog (heading, body) {
            body_use_markup = true
        };
        dialog.add_response ("later", offer_restart ? _("Restart Later") : _("Close"));
        if (offer_restart) {
            dialog.add_response ("restart", _("Restart Now"));
            dialog.set_response_appearance ("restart", Adw.ResponseAppearance.SUGGESTED);
        }
        dialog.choose.begin (this, null, (obj, res) => {
            if (dialog.choose.end (res) == "restart") {
                restart ();
            }
        });
    }

    private void restart () {
        try {
            new GLib.Subprocess (GLib.SubprocessFlags.NONE, "systemctl", "reboot");
        } catch (Error e) {
            critical ("Could not restart: %s", e.message);
        }
    }
}
