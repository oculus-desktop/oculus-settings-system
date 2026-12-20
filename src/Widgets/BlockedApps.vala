/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/* The apps holding a system update back, from the daemon's "blocked: <app-id>\t<what is missing>" facts */
public class About.BlockedApps : Gtk.Box {
    public signal void uninstalled ();

    public bool any { get; private set; default = false; }

    construct {
        orientation = VERTICAL;
        spacing = 12;
        margin_top = margin_bottom = margin_start = margin_end = 6;
    }

    public void set_facts (string[] facts) {
        Gtk.Widget? child;
        while ((child = get_first_child ()) != null) {
            remove (child);
        }

        var found = false;
        foreach (unowned var fact in facts) {
            var tab = fact.index_of_char ('\t');
            if (!fact.has_prefix ("blocked: ") || tab < 0) {
                continue;
            }
            append (row (fact.substring (9, tab - 9), fact.substring (tab + 1)));
            found = true;
        }
        any = found;
    }

    private Gtk.Widget row (string app_id, string missing) {
        var info = new DesktopAppInfo (app_id + ".desktop");
        var name = info != null ? info.get_display_name () : app_id;

        var image = new Gtk.Image () { icon_size = LARGE };
        if (info != null && info.get_icon () != null) {
            image.gicon = info.get_icon ();
        } else {
            image.icon_name = "application-default-icon";
        }

        var title = new Gtk.Label (name) { xalign = 0, wrap = true };
        var detail = new Gtk.Label (_("Needs %s, which the new version doesn't have").printf (missing)) {
            xalign = 0,
            wrap = true,
            wrap_mode = WORD_CHAR
        };
        detail.add_css_class (Granite.CssClass.DIM);
        detail.add_css_class (Granite.CssClass.SMALL);

        var labels = new Gtk.Box (VERTICAL, 2) { hexpand = true };
        labels.append (title);
        labels.append (detail);

        var button = new Gtk.Button.with_label (_("Uninstall")) { valign = CENTER };
        button.clicked.connect (() => confirm (app_id, name, button));

        var box = new Gtk.Box (HORIZONTAL, 12);
        box.append (image);
        box.append (labels);
        box.append (button);
        return box;
    }

    private void confirm (string app_id, string name, Gtk.Button button) {
        var dialog = new Granite.MessageDialog (
            _("Uninstall %s?").printf (name),
            _("It is removed for everyone who uses this computer. Its data is kept."),
            new ThemedIcon ("edit-delete"),
            Gtk.ButtonsType.CANCEL
        ) {
            transient_for = (Gtk.Window) get_root (),
            modal = true
        };
        dialog.add_button (_("Uninstall"), Gtk.ResponseType.ACCEPT).add_css_class (Granite.CssClass.DESTRUCTIVE);
        dialog.response.connect ((response) => {
            dialog.destroy ();
            if (response == Gtk.ResponseType.ACCEPT) {
                uninstall.begin (app_id, name, button);
            }
        });
        dialog.present ();
    }

    private static async void remove_app (string app_id) throws Error {
        Error? failure = null;
        SourceFunc resume = remove_app.callback;
        new Thread<void> ("uninstall", () => {
            try {
                var installation = new Flatpak.Installation.system ();
                var deployed = installation.get_current_installed_app (app_id);
                var transaction = new Flatpak.Transaction.for_installation (installation);
                transaction.add_uninstall (deployed.format_ref ());
                transaction.run ();
            } catch (Error e) {
                failure = e;
            }
            Idle.add ((owned) resume);
        });
        yield;
        if (failure != null) {
            throw failure;
        }
    }

    private async void uninstall (string app_id, string name, Gtk.Button button) {
        button.sensitive = false;
        try {
            // As Software does it: Flatpak's helper decides who may, and has the password asked for. Not through
            // pkexec, which Software's "flatpak repair" policy lets anyone here run as root without one.
            yield remove_app (app_id);
            uninstalled ();
        } catch (Error e) {
            button.sensitive = true;
            if (e is Flatpak.Error.ABORTED) {
                return;
            }
            warning ("Unable to uninstall %s: %s", app_id, e.message);
            var dialog = new Granite.MessageDialog (
                _("Couldn't Uninstall %s").printf (name),
                _("The app is still installed."),
                new ThemedIcon ("dialog-error")
            ) {
                transient_for = (Gtk.Window) get_root (),
                modal = true
            };
            dialog.show_error_details (e.message);
            dialog.response.connect (dialog.destroy);
            dialog.present ();
        }
    }
}
