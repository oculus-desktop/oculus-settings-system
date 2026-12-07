/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Details of a pending image update. The daemon sends one fact per line ("key: value"):
 *   version / image / digest, download|total|removed "<bytes> <layers>",
 *   and package changes "up: name old -> new", "add: name evr", "rm: name evr".
 */

public class About.BootcUpdateDialog : Granite.Dialog {
    public Gtk.StringList details { get; construct; }

    public BootcUpdateDialog (Gtk.StringList details) {
        Object (details: details);
    }

    construct {
        title = _("Update Details");
        modal = true;
        default_width = 520;

        var facts = new HashTable<string, string> (str_hash, str_equal);
        string[] upgraded = {};
        string[] added = {};
        string[] removed = {};

        for (uint i = 0; i < details.get_n_items (); i++) {
            var line = details.get_string (i);
            var colon = line.index_of_char (':');
            if (colon < 1) {
                continue;
            }

            var key = line.substring (0, colon);
            var value = line.substring (colon + 1).strip ();
            switch (key) {
                case "up": upgraded += value; break;
                case "add": added += value; break;
                case "rm": removed += value; break;
                default: facts[key] = value; break;
            }
        }

        var title_label = new Gtk.Label (_("System Update")) {
            halign = START
        };
        title_label.add_css_class (Granite.STYLE_CLASS_TITLE_LABEL);

        var grid = new Gtk.Grid () {
            column_spacing = 12,
            row_spacing = 6
        };
        int row = 0;

        add_row (grid, ref row, _("Version"), facts["version"]);
        add_row (grid, ref row, _("Image"), facts["image"]);
        add_row (grid, ref row, _("Download"), describe_layers (facts["download"], _("%s in %u new layers")));
        add_row (grid, ref row, _("Full image"), describe_layers (facts["total"], _("%s in %u layers")));
        add_row (grid, ref row, _("Replaced"), describe_layers (facts["removed"], _("%s in %u layers")));

        var digest = facts["digest"];
        if (digest != null) {
            add_row (grid, ref row, _("Digest"), digest.has_prefix ("sha256:") ? digest.substring (7, 12) : digest);
        }

        var note = new Gtk.Label (
            _("The update installs the next time this device restarts. Your files and apps are not affected, and you can roll back to the previous version.")
        ) {
            wrap = true,
            xalign = 0
        };
        note.add_css_class (Granite.CssClass.DIM);

        var box = new Gtk.Box (VERTICAL, 12);
        box.append (title_label);
        box.append (grid);
        box.append (note);

        var total_changes = upgraded.length + added.length + removed.length;
        if (total_changes > 0) {
            var changes_title = new Gtk.Label (
                dngettext (GETTEXT_PACKAGE, "%u package changes", "%u package changes", total_changes).printf (total_changes)
            ) {
                halign = START,
                margin_top = 6
            };
            changes_title.add_css_class (Granite.STYLE_CLASS_H4_LABEL);

            var list = new Gtk.ListBox () {
                selection_mode = NONE
            };
            list.add_css_class (Granite.STYLE_CLASS_RICH_LIST);

            add_group (list, _("Upgraded"), "go-up-symbolic", upgraded);
            add_group (list, _("Added"), "list-add-symbolic", added);
            add_group (list, _("Removed"), "list-remove-symbolic", removed);

            var scrolled = new Gtk.ScrolledWindow () {
                child = list,
                hscrollbar_policy = NEVER,
                min_content_height = 160,
                max_content_height = 320,
                propagate_natural_height = true
            };

            var frame = new Gtk.Frame (null) {
                child = scrolled
            };

            box.append (changes_title);
            box.append (frame);
        }

        get_content_area ().append (box);

        add_button (_("Close"), Gtk.ResponseType.CLOSE);
        response.connect (() => close ());
    }

    private static string? describe_layers (string? value, string format) {
        if (value == null) {
            return null;
        }

        var parts = value.split (" ");
        if (parts.length != 2) {
            return null;
        }

        return format.printf (GLib.format_size (uint64.parse (parts[0])), (uint) uint64.parse (parts[1]));
    }

    private static void add_row (Gtk.Grid grid, ref int row, string name, string? value) {
        if (value == null || value == "") {
            return;
        }

        var name_label = new Gtk.Label (name) {
            xalign = 1,
            yalign = 0
        };
        name_label.add_css_class (Granite.CssClass.DIM);

        var value_label = new Gtk.Label (value) {
            xalign = 0,
            selectable = true,
            wrap = true,
            hexpand = true
        };

        grid.attach (name_label, 0, row);
        grid.attach (value_label, 1, row);
        row++;
    }

    private static void add_group (Gtk.ListBox list, string heading, string icon_name, string[] items) {
        foreach (var item in items) {
            var icon = new Gtk.Image.from_icon_name (icon_name);

            var label = new Gtk.Label ("%s  <small>%s</small>".printf (
                Markup.escape_text (item.split (" ")[0]),
                Markup.escape_text (item.substring (item.index_of_char (' ') + 1))
            )) {
                use_markup = true,
                xalign = 0,
                hexpand = true,
                ellipsize = MIDDLE
            };

            var kind = new Gtk.Label (heading) {
                xalign = 1
            };
            kind.add_css_class (Granite.CssClass.DIM);
            kind.add_css_class (Granite.CssClass.SMALL);

            var row = new Gtk.Box (HORIZONTAL, 6);
            row.append (icon);
            row.append (label);
            row.append (kind);
            list.append (row);
        }
    }
}
