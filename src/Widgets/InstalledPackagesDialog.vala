/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Searchable list of the packages (and versions) in the running image, read from the rpm database.
 */

public class About.PackageItem : Object {
    public string name { get; construct; }
    public string version { get; construct; }
    public string arch { get; construct; }

    public PackageItem (string name, string version, string arch) {
        Object (name: name, version: version, arch: arch);
    }
}

public class About.InstalledPackagesDialog : Granite.Dialog {
    private GLib.ListStore store;
    private Gtk.Label count_label;

    construct {
        title = _("Installed Packages");
        modal = true;
        default_width = 640;
        default_height = 560;

        store = new GLib.ListStore (typeof (PackageItem));

        var search_entry = new Gtk.SearchEntry () {
            placeholder_text = _("Search packages"),
            hexpand = true
        };

        var filter = new Gtk.StringFilter (new Gtk.PropertyExpression (typeof (PackageItem), null, "name")) {
            ignore_case = true,
            match_mode = SUBSTRING
        };
        var filtered = new Gtk.FilterListModel (store, filter);

        var sort_model = new Gtk.SortListModel (filtered, null);
        var selection = new Gtk.NoSelection (sort_model);

        var column_view = new Gtk.ColumnView (selection) {
            show_row_separators = true,
            vexpand = true
        };
        sort_model.sorter = column_view.sorter;

        add_column (column_view, _("Name"), "name", true);
        add_column (column_view, _("Version"), "version", false);
        add_column (column_view, _("Architecture"), "arch", false);

        var scrolled = new Gtk.ScrolledWindow () {
            child = column_view,
            hscrollbar_policy = NEVER,
            vexpand = true
        };

        var frame = new Gtk.Frame (null) {
            child = scrolled,
            vexpand = true
        };

        count_label = new Gtk.Label (_("Loading…")) {
            halign = START
        };
        count_label.add_css_class (Granite.CssClass.DIM);

        var title_label = new Gtk.Label (_("Packages in this system image")) {
            halign = START
        };
        title_label.add_css_class (Granite.STYLE_CLASS_TITLE_LABEL);

        var box = new Gtk.Box (VERTICAL, 12) {
            vexpand = true
        };
        box.append (title_label);
        box.append (search_entry);
        box.append (frame);
        box.append (count_label);

        get_content_area ().append (box);

        add_button (_("Close"), Gtk.ResponseType.CLOSE);
        response.connect (() => close ());

        search_entry.search_changed.connect (() => {
            filter.search = search_entry.text;
        });

        filtered.items_changed.connect (() => update_count (filtered.get_n_items ()));

        load.begin ();
    }

    private void update_count (uint shown) {
        var total = store.get_n_items ();
        count_label.label = shown == total
            ? dngettext (GETTEXT_PACKAGE, "%u package", "%u packages", total).printf (total)
            : _("%u of %u packages").printf (shown, total);
    }

    private static void add_column (Gtk.ColumnView view, string heading, string property, bool expand) {
        var factory = new Gtk.SignalListItemFactory ();
        factory.setup.connect ((obj) => {
            ((Gtk.ListItem) obj).child = new Gtk.Label (null) {
                xalign = 0,
                ellipsize = END,
                selectable = true
            };
        });
        factory.bind.connect ((obj) => {
            var item = (Gtk.ListItem) obj;
            var label = (Gtk.Label) item.child;
            ((PackageItem) item.item).bind_property (property, label, "label", SYNC_CREATE);
        });

        var column = new Gtk.ColumnViewColumn (heading, factory) {
            expand = expand,
            resizable = true,
            sorter = new Gtk.StringSorter (new Gtk.PropertyExpression (typeof (PackageItem), null, property))
        };
        view.append_column (column);
    }

    private async void load () {
        try {
            var process = new Subprocess (
                STDOUT_PIPE,
                "rpm", "-qa", "--qf", "%{NAME}\\t%{EVR}\\t%{ARCH}\\n"
            );

            string? output;
            yield process.communicate_utf8_async (null, null, out output, null);

            var items = new GenericArray<PackageItem> ();
            foreach (unowned var line in (output ?? "").split ("\n")) {
                var parts = line.split ("\t");
                if (parts.length == 3 && !parts[0].has_prefix ("gpg-pubkey")) {
                    items.add (new PackageItem (parts[0], parts[1], parts[2]));
                }
            }

            items.sort ((a, b) => strcmp (a.name, b.name));
            store.splice (0, 0, (Object[]) items.data);
            update_count (store.get_n_items ());
        } catch (Error e) {
            count_label.label = _("Couldn't read the package list");
            warning ("Failed to list packages: %s", e.message);
        }
    }
}
