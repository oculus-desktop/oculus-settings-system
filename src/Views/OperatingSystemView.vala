/*
* Copyright 2020–2021 elementary, Inc. (https://elementary.io)
*           2015 Ivo Nunes, Akshay Shekher
*
* This program is free software; you can redistribute it and/or
* modify it under the terms of the GNU General Public
* License as published by the Free Software Foundation; either
* version 3 of the License, or (at your option) any later version.
*
* This program is distributed in the hope that it will be useful,
* but WITHOUT ANY WARRANTY; without even the implied warranty of
* MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
* General Public License for more details.
*
* You should have received a copy of the GNU General Public
* License along with this program; if not, write to the
* Free Software Foundation, Inc., 51 Franklin Street, Fifth Floor,
* Boston, MA 02110-1301 USA
*/

public class About.OperatingSystemView : Gtk.Box {
    private static string _bug_url;
    private static string bug_url {
        get {
            if (_bug_url == null) {
                _bug_url = Environment.get_os_info (GLib.OsInfoKey.BUG_REPORT_URL);

                if (_bug_url == null) {
                    _bug_url = "https://github.com/oculus-desktop/os-image/issues";
                }
            }

            return _bug_url;
        }
    }

    private static string _documentation_url;
    private static string documentation_url {
        get {
            if (_documentation_url == null) {
                _documentation_url = Environment.get_os_info (GLib.OsInfoKey.DOCUMENTATION_URL);

                if (_documentation_url == null) {
                    _documentation_url = "https://oculusdesktop.com/basics";
                }
            }

            return _documentation_url;
        }
    }

    private static string _website_url;
    private static string website_url {
        get {
            if (_website_url == null) {
                _website_url = Environment.get_os_info (GLib.OsInfoKey.HOME_URL);

                if (_website_url == null) {
                    _website_url = "https://oculusdesktop.com";
                }
            }

            return _website_url;
        }
    }


    private static string _support_url;
    private static string support_url {
        get {
            if (_support_url == null) {
                _support_url = Environment.get_os_info (GLib.OsInfoKey.SUPPORT_URL);

                if (_support_url == null) {
                    _support_url = "https://oculusdesktop.com/help";
                }
            }

            return _support_url;
        }
    }

    private uint64 download_size_remaining = 0;
    private uint64 download_size_max = 0;

    private File? logo_file;
    private Adw.Avatar? logo;
    private Gtk.StringList packages;
    private SystemUpdate? update_proxy = null;
    private SystemUpdate.CurrentState? current_state = null;
    private Gtk.Grid software_grid;
    private Gtk.Box remix_box;
    private Gtk.Picture remix_logo;
    private Adw.Clamp clamp;
    private Gtk.ScrolledWindow scrolled_window;
    private Gtk.Image updates_image;
    private Gtk.Label updates_title;
    private Gtk.ProgressBar update_progress_bar;
    private Gtk.Revealer update_progress_revealer;
    private Gtk.Label updates_description;
    private Gtk.Revealer details_button_revealer;
    private Gtk.Stack button_stack;
    private Gtk.Button update_button;
    private About.BlockedApps blocked_apps;
    private Gtk.Label image_label;
    private Gtk.ListBoxRow rollback_row;
    private Gtk.Label rollback_description;
    private BootcStatus? bootc_status = null;

    construct {
        add_css_class ("operating-system-view");

        var style_provider = new Gtk.CssProvider ();
        style_provider.load_from_resource ("/com/oculusdesktop/settings/system/OperatingSystemView.css");

        Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), style_provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION);

        var uts_name = Posix.utsname ();

        var logo_icon_name = Environment.get_os_info ("LOGO");
        if (logo_icon_name == "" || logo_icon_name == null) {
            logo_icon_name = "distributor-logo";
        }

        var icon = new Gtk.Image () {
            icon_name = logo_icon_name,
        };

        var logo_overlay = new Gtk.Overlay () {
            valign = START
        };

        if (Gtk.IconTheme.get_for_display (Gdk.Display.get_default ()).has_icon (logo_icon_name + "-symbolic")) {
            foreach (unowned var path in Environment.get_system_data_dirs ()) {
                var file = File.new_for_path (
                    Path.build_path (Path.DIR_SEPARATOR_S, path, "backgrounds", "elementaryos-default")
                );

                if (file.query_exists ()) {
                    logo_file = file;
                    logo = new Adw.Avatar (48, "", false) {
                        custom_image = Gdk.Paintable.empty (48, 48)
                    };

                    logo_overlay.child = logo;
                    logo_overlay.add_overlay (icon);

                    // 48 minus 3px padding on each side
                    icon.pixel_size = 48 - 6;
                    icon.add_css_class ("logo");

                    break;
                }
            }
        }

        if (icon.parent == null) {
            icon.pixel_size = 48;
            logo_overlay.child = icon;
        }

        // Intentionally not using GLib.OsInfoKey.PRETTY_NAME here because we
        // want more granular control over text formatting
        var pretty_name = "<b>%s</b> %s".printf (
            Environment.get_os_info (GLib.OsInfoKey.NAME),
            Environment.get_os_info (GLib.OsInfoKey.VERSION) ?? ""
        );

        var title = new Gtk.Label (pretty_name) {
            ellipsize = Pango.EllipsizeMode.END,
            selectable = true,
            use_markup = true,
            xalign = 0,
            hexpand = true
        };
        title.add_css_class (Granite.STYLE_CLASS_H2_LABEL);

        unselect_on_focus (title);

        var kernel_version_label = new Gtk.Label ("%s %s".printf (uts_name.sysname, uts_name.release)) {
            selectable = true,
            xalign = 0,
            hexpand = true
        };
        kernel_version_label.add_css_class (Granite.CssClass.SMALL);
        kernel_version_label.add_css_class (Granite.CssClass.DIM);

        // Image-based OS: show the booted image reference and digest (filled in once bootc answers)
        image_label = new Gtk.Label (null) {
            selectable = true,
            xalign = 0,
            hexpand = true,
            ellipsize = MIDDLE,
            visible = false
        };
        image_label.add_css_class (Granite.CssClass.SMALL);
        image_label.add_css_class (Granite.CssClass.DIM);

        packages = new Gtk.StringList (null);

        updates_image = new Gtk.Image () {
            icon_size = LARGE
        };

        updates_title = new Gtk.Label (null) {
            hexpand = true,
            margin_end = 6,
            xalign = 0
        };

        update_progress_bar = new Gtk.ProgressBar () {
            margin_top = 3
        };

        update_progress_revealer = new Gtk.Revealer () {
            child = update_progress_bar
        };

        updates_description = new Gtk.Label (null) {
            xalign = 0,
            use_markup = true,
            wrap = true
        };
        updates_description.add_css_class (Granite.CssClass.SMALL);
        updates_description.add_css_class (Granite.CssClass.DIM);

        var progress_description_box = new Gtk.Box (VERTICAL, 3);
        progress_description_box.append (update_progress_revealer);
        progress_description_box.append (updates_description);

        update_button = new Gtk.Button.with_label (_("Download"));
        update_button.add_css_class (Granite.CssClass.SUGGESTED);

        // Lets the user re-check while an update is already listed (a newer one may exist by now).
        var available_refresh_button = new Gtk.Button.with_label (_("Refresh"));

        var available_box = new Gtk.Box (HORIZONTAL, 6);
        available_box.append (available_refresh_button);
        available_box.append (update_button);

        var cancel_button = new Gtk.Button.with_label (_("Cancel"));

        var refresh_button = new Gtk.Button.with_label (_("Refresh"));

        var restart_button = new Gtk.Button.with_label (_("Restart"));
        restart_button.add_css_class (Granite.CssClass.SUGGESTED);

        button_stack = new Gtk.Stack () {
            hhomogeneous = false,
            transition_type = CROSSFADE,
            valign = CENTER
        };
        button_stack.add_named (new Gtk.Grid (), "blank");
        button_stack.add_named (available_box, "update");
        button_stack.add_named (cancel_button, "cancel");
        button_stack.add_named (refresh_button, "refresh");
        button_stack.add_named (restart_button, "restart");

        var details_button = new Gtk.Button.with_label (_("Learn More…")) {
            halign = START,
            has_frame = false,
            margin_top = 6
        };
        details_button.add_css_class ("link");
        details_button.add_css_class (Granite.CssClass.SMALL);

        details_button_revealer = new Gtk.Revealer () {
            child = details_button
        };

        var automatic_updates_button = new Granite.SwitchModelButton (_("Automatic Updates")) {
            description = _("Updates will be automatically downloaded. They will be installed when this device is restarted.")
        };

        var updates_grid = new Gtk.Grid () {
            column_spacing = 6,
            margin_top = 6,
            margin_end = 6,
            margin_bottom = 6,
            margin_start = 6
        };
        updates_grid.attach (updates_image, 0, 0, 1, 2);
        updates_grid.attach (updates_title, 1, 0);
        updates_grid.attach (progress_description_box, 1, 1);
        updates_grid.attach (button_stack, 2, 0, 1, 2);
        updates_grid.attach (details_button_revealer, 1, 2, 2);

        var updates_list = new Gtk.ListBox () {
            valign = CENTER,
            show_separators = true,
            selection_mode = NONE,
            hexpand = true
        };
        updates_list.add_css_class ("boxed-list");
        updates_list.add_css_class (Granite.STYLE_CLASS_RICH_LIST);
        updates_list.append (updates_grid);
        updates_list.append (automatic_updates_button);

        // Installed apps an update would stop: it waits until they are updated or uninstalled
        blocked_apps = new About.BlockedApps ();
        var blocked_row = new Gtk.ListBoxRow () {
            activatable = false,
            child = blocked_apps,
            visible = false
        };
        blocked_apps.bind_property ("any", blocked_row, "visible", BindingFlags.SYNC_CREATE);
        blocked_apps.uninstalled.connect (() => refresh_clicked.begin ());
        updates_list.append (blocked_row);

        // Roll back to the previous deployment (only shown when bootc reports one)
        rollback_description = new Gtk.Label (null) {
            xalign = 0,
            hexpand = true,
            wrap = true
        };
        rollback_description.add_css_class (Granite.CssClass.SMALL);
        rollback_description.add_css_class (Granite.CssClass.DIM);

        var rollback_title = new Gtk.Label (_("Roll Back Previous Update")) {
            xalign = 0
        };

        var rollback_labels = new Gtk.Box (VERTICAL, 3) {
            hexpand = true,
            valign = CENTER
        };
        rollback_labels.append (rollback_title);
        rollback_labels.append (rollback_description);

        var rollback_button = new Gtk.Button.with_label (_("Roll Back…")) {
            valign = CENTER
        };

        var rollback_box = new Gtk.Box (HORIZONTAL, 6) {
            margin_top = 6,
            margin_end = 6,
            margin_bottom = 6,
            margin_start = 6
        };
        rollback_box.append (rollback_labels);
        rollback_box.append (rollback_button);

        rollback_row = new Gtk.ListBoxRow () {
            child = rollback_box,
            activatable = false,
            focusable = false,
            visible = false
        };

        updates_list.get_first_child ().focusable = false;
        updates_list.get_last_child ().focusable = false;

        if (BootcStatus.is_bootc ()) {
            // bootc stages updates in the background (systemd timer); the daemon does not auto-download.
            // Hide the list row wrapping the switch; hiding only the switch leaves an empty bordered row.
            automatic_updates_button.get_parent ().visible = false;
            updates_list.append (rollback_row);
        }

        var thebasics_link = new LinkRow (
            documentation_url,
            _("Basics Guide"),
            "text-x-generic-symbolic",
            "green"
        );

        var support_link = new LinkRow (
            support_url,
            _("Get Help"),
            "help-contents-symbolic",
            "blue"
        );

        var website_link = new LinkRow (
            website_url,
            _("Our Website"),
            "view-reader-symbolic",
            "slate"
        );

        var getinvolved_link = new LinkRow (
            "https://oculusdesktop.com/get-involved",
            _("Get Involved"),
            "applications-development-symbolic",
            "purple"
        );

        var links_list = new Gtk.ListBox () {
            valign = CENTER,
            show_separators = true,
            selection_mode = NONE,
            hexpand = true
        };
        links_list.add_css_class ("boxed-list");
        links_list.add_css_class (Granite.STYLE_CLASS_RICH_LIST);
        links_list.append (thebasics_link);
        links_list.append (support_link);
        links_list.append (website_link);
        links_list.append (getinvolved_link);

        var settings_restore_button = new Gtk.Button.with_label (_("Restore Default Settings"));

        var bug_button = new Gtk.Button.with_label (_("Send Feedback")) {
            halign = END,
            hexpand = true
        };

        var button_grid = new Gtk.Box (HORIZONTAL, 6) {
            margin_start = 12,
            margin_end = 12,
            margin_bottom = 12
        };
        button_grid.append (settings_restore_button);
        button_grid.append (bug_button);

        software_grid = new Gtk.Grid () {
            column_spacing = 12,
            valign = Gtk.Align.START,
            vexpand = true,
            hexpand = true
        };
        software_grid.attach (logo_overlay, 0, 0, 1, 3);
        software_grid.attach (title, 1, 0);
        software_grid.attach (kernel_version_label, 1, 2);
        software_grid.attach (image_label, 1, 3);

        var packages_button = new Gtk.Button.with_label (_("Installed Packages…")) {
            halign = START,
            has_frame = false,
            margin_top = 3
        };
        packages_button.add_css_class ("link");
        packages_button.add_css_class (Granite.CssClass.SMALL);
        packages_button.clicked.connect (() => {
            new InstalledPackagesDialog () {
                transient_for = (Gtk.Window) get_root ()
            }.present ();
        });
        software_grid.attach (packages_button, 1, 4);

        // Fedora Remix attribution; shown by get_upstream_release () when the image is built from Fedora.
        // Official artwork from the fedora-remix-logos package, used unmodified.
        remix_logo = new Gtk.Picture () {
            content_fit = CONTAIN,
            can_shrink = true,
            width_request = 109,
            height_request = 56,
            valign = START,
            alternative_text = _("Fedora Remix")
        };
        update_remix_logo ();
        Adw.StyleManager.get_default ().notify["dark"].connect (update_remix_logo);

        var remix_notice = new Gtk.Label (
            _("This system includes modified Fedora software and is not provided or supported by the Fedora Project. Unmodified Fedora software is available from the <a href=\"https://fedoraproject.org/\">Fedora Project website</a>.")
        ) {
            use_markup = true,
            wrap = true,
            xalign = 0,
            hexpand = true,
            valign = CENTER
        };
        remix_notice.add_css_class (Granite.CssClass.SMALL);
        remix_notice.add_css_class (Granite.CssClass.DIM);

        remix_box = new Gtk.Box (HORIZONTAL, 12) {
            visible = false
        };
        remix_box.append (remix_logo);
        remix_box.append (remix_notice);

        // Credit for the upstream project this system is derived from (names elementary, Inc. only to refer to it).
        var credit_label = new Gtk.Label (
            _("Based on upstream work by elementary, Inc. <a href=\"https://oculusdesktop.com/credits\">Credits</a>")
        ) {
            use_markup = true,
            wrap = true,
            xalign = 0,
            hexpand = true
        };
        credit_label.add_css_class (Granite.CssClass.SMALL);
        credit_label.add_css_class (Granite.CssClass.DIM);

        var main_box = new Granite.Box (VERTICAL, DOUBLE) {
            margin_top = 12,
            margin_end = 12,
            margin_bottom = 12,
            margin_start = 12,
            valign = START
        };
        main_box.append (software_grid);
        main_box.append (remix_box);
        main_box.append (credit_label);
        main_box.append (updates_list);
        main_box.append (links_list);

        clamp = new Adw.Clamp () {
            child = main_box,
            maximum_size = 600,
            tightening_threshold = 600
        };

        scrolled_window = new Gtk.ScrolledWindow () {
            child = clamp
        };

        scrolled_window.map.connect (update_min_height);

        orientation = Gtk.Orientation.VERTICAL;
        spacing = 12;
        append (scrolled_window);
        append (button_grid);

        var system_updates_settings = new Settings ("io.elementary.settings-daemon.system-update");
        system_updates_settings.bind ("automatic-updates", automatic_updates_button, "active", DEFAULT);

        settings_restore_button.clicked.connect (settings_restore_clicked);

        bug_button.clicked.connect (() => {
            var appinfo = new GLib.DesktopAppInfo ("com.oculusdesktop.feedback.desktop");
            if (appinfo != null) {
                try {
                    appinfo.launch (null, null);
                } catch (Error e) {
                    critical (e.message);
                    launch_uri (bug_url);
                }
            } else {
                launch_uri (bug_url);
            }
        });

        links_list.row_activated.connect ((row) => {
            launch_uri (((LinkRow) row).uri);
        });

        get_upstream_release.begin ();

        Bus.get_proxy.begin<SystemUpdate> (SESSION, "com.oculusdesktop.settings-daemon", "/com/oculusdesktop/settings_daemon", 0, null, (obj, res) => {
            try {
                update_proxy = Bus.get_proxy.end (res);

                update_proxy.state_changed.connect (update_state);
                update_state.begin ();
            } catch (Error e) {
                critical ("Failed to get updates proxy");
            }
        });

        update_button.clicked.connect (() => {
            if (update_proxy != null) {
                update_proxy.update.begin ((obj, res) => {
                    try {
                        update_proxy.update.end (res);
                    } catch (Error e) {
                        critical ("Failed to update: %s", e.message);
                    }
                });
            }
        });

        cancel_button.clicked.connect (() => {
            if (update_proxy != null) {
                update_proxy.cancel.begin ((obj, res) => {
                    try {
                        update_proxy.cancel.end (res);
                    } catch (Error e) {
                        critical ("Failed to cancel update: %s", e.message);
                    }
                });
            }
        });

        refresh_button.clicked.connect (refresh_clicked);
        available_refresh_button.clicked.connect (refresh_clicked);

        restart_button.clicked.connect (() => LoginManager.get_instance ().reboot ());
        rollback_button.clicked.connect (rollback_clicked);

        if (BootcStatus.is_bootc ()) {
            load_bootc_status.begin ();
        }

        details_button.clicked.connect (details_clicked);
    }

    public async void load_logo () {
        if (logo == null || logo_file == null) {
            return;
        }

        try {
            var bytes = yield logo_file.load_bytes_async (null, null);
            logo.custom_image = Gdk.Texture.from_bytes (bytes);
            logo_file = null;
        } catch (Error e) {
            warning ("Failed to load logo file: %s", e.message);
        }
    }

    // Ask for enough height to show the whole page so it does not need a scrollbar
    // (it still scrolls if the screen is too small for that).
    private void update_min_height () {
        int natural_height;
        clamp.measure (Gtk.Orientation.VERTICAL, 600, null, out natural_height, null, null);
        scrolled_window.min_content_height = natural_height;
    }

    private void update_remix_logo () {
        // Fedora blue mark on transparent for light backgrounds, the black-tile mark for dark ones.
        var name = Adw.StyleManager.get_default ().dark ? "Black-Blue" : "Transparent-Blue";
        remix_logo.file = File.new_for_path ("/usr/share/pixmaps/fedora-remix-logos/Fedora-Remix-%s.png".printf (name));
    }

    private async void get_upstream_release () {
        // Fedora release this image is derived from, read from /usr/lib/upstream-os-release
        // (shipped by oculus-release). Shown with the Fedora Remix mark, as Fedora's
        // trademark guidelines require for derived distributions.
        var file = File.new_for_path ("/usr/lib/upstream-os-release");
        string? upstream_id = null;
        string? upstream_version = null;
        try {
            var dis = new DataInputStream (yield file.read_async ());
            string line;
            while ((line = yield dis.read_line_async ()) != null) {
                var parts = line.split ("=", 2);
                if (parts.length != 2) {
                    continue;
                }

                var value = parts[1].strip ();
                if (value.has_prefix ("\"") && value.has_suffix ("\"") && value.length >= 2) {
                    value = value.substring (1, value.length - 2);
                }

                if (parts[0] == "ID") {
                    upstream_id = value;
                } else if (parts[0] == "VERSION_ID") {
                    upstream_version = value;
                }
            }
        } catch (Error e) {
            warning ("Couldn't read upstream-os-release file, assuming none");
            debug ("Error was: %s", e.message);
        }

        if (upstream_id == "fedora" && upstream_version != null) {
            var remix_label = new Gtk.Label (_("Fedora Remix %s").printf (upstream_version)) {
                selectable = true,
                xalign = 0,
                hexpand = true
            };
            remix_label.add_css_class (Granite.CssClass.SMALL);
            remix_label.add_css_class (Granite.CssClass.DIM);
            software_grid.attach (remix_label, 1, 1);
            remix_box.visible = true;
            Idle.add (() => {
                update_min_height ();
                return Source.REMOVE;
            });
        }
    }

    private async void update_state () {
        if (update_proxy == null) {
            return;
        }

        try {
            current_state = yield update_proxy.get_current_state ();
        } catch (Error e) {
            updates_image.icon_name = "dialog-error";
            updates_title.label = _("System updates not available");
            updates_description.label = _("Couldn't connect to the backend. Try logging out to resolve the issue.");
            button_stack.visible_child_name = "blank";

            critical ("Failed to get current state from Updates Backend: %s", e.message);
            return;
        }

        // Skip during DOWNLOADING: progress updates arrive many times per second
        if (BootcStatus.is_bootc () && current_state.state != DOWNLOADING) {
            load_bootc_status.begin ();
        }

        update_progress_revealer.reveal_child = false;
        stop_pulse ();
        if (current_state.state != DOWNLOADING) {
            download_size_max = 0;
        }

        details_button_revealer.reveal_child = current_state.state == AVAILABLE
            || current_state.state == ERROR
            || (current_state.state == RESTART_REQUIRED && BootcStatus.is_bootc ());

        switch (current_state.state) {
            case UP_TO_DATE:
                updates_image.icon_name = "process-completed";
                updates_title.label = _("Up To Date");

                try {
                    var last_refresh_time = yield update_proxy.get_last_refresh_time ();
                    updates_description.label = _("Last checked %s").printf (
                        Granite.DateTime.get_relative_datetime (
                            new DateTime.from_unix_utc (last_refresh_time)
                        )
                    );
                } catch (Error e) {
                    critical ("Failed to get last refresh time from Updates Backend: %s", e.message);
                    updates_description.label = _("Last checked unknown");
                }

                button_stack.visible_child_name = "refresh";
                break;
            case CHECKING:
                updates_image.icon_name = "emblem-synchronized";
                updates_title.label = _("Checking for Updates");
                updates_description.label = current_state.message;
                button_stack.visible_child_name = "blank";
                break;
            case AVAILABLE:
                updates_image.icon_name = "software-update-available";
                updates_title.label = _("Updates Available");
                button_stack.visible_child_name = "update";

                try {
                    var details = yield update_proxy.get_update_details ();
                    if (BootcStatus.is_bootc ()) {
                        // The OS update is a single image, so a package count would always read "1".
                        updates_description.label = details.size > 0
                            ? _("System update available (%s)").printf (GLib.format_size (details.size))
                            : _("System update available");
                    } else {
                        updates_description.label = dngettext (
                            GETTEXT_PACKAGE,
                            "%i update available (%s)",
                            "%i updates available (%s)",
                            details.packages.length
                        ).printf (details.packages.length, GLib.format_size (details.size));
                    }

                    if (SystemUpdate.UpdateInfo.SECURITY in details.info) {
                        updates_image.icon_name = "software-update-urgent";
                    }

                    packages.splice (0, packages.get_n_items (), details.packages);
                } catch (Error e) {
                    updates_description.label = _("Unable to determine number of updates");
                    warning ("Failed to get updates list from backend: %s", e.message);
                }
                break;
            case DOWNLOADING:
                // Always show the bar while downloading; pulse until real progress arrives.
                update_progress_revealer.reveal_child = true;
                if (current_state.percentage > 0) {
                    update_progress_bar.fraction = current_state.percentage / 100.0;
                } else {
                    update_progress_bar.fraction = 0;
                    start_pulse ();
                }

                download_size_remaining = current_state.download_size_remaining;
                if (download_size_remaining > download_size_max) {
                    download_size_max = download_size_remaining;
                }

                updates_image.icon_name = "browser-download";
                updates_title.label = _("Downloading Updates");
                updates_description.label = "%s <span font-features='tnum'>%s</span>".printf (
                    current_state.message,
                    to_progress_text (download_size_remaining, download_size_max)
                );
                button_stack.visible_child_name = "cancel";
                break;
            case RESTART_REQUIRED:
                updates_image.icon_name = "system-reboot";
                updates_title.label = _("Restart to Apply Update");
                updates_description.label = _("Updates have been downloaded. A restart is required to finish installing them.");

                if (BootcStatus.is_bootc ()) {
                    try {
                        var staged_details = yield update_proxy.get_update_details ();
                        packages.splice (0, packages.get_n_items (), staged_details.packages);
                    } catch (Error e) {
                        warning ("Failed to get staged update details: %s", e.message);
                    }
                }
                button_stack.visible_child_name = "restart";
                break;
            case ERROR:
                updates_image.icon_name = "dialog-error";
                updates_title.label = _("Failed to download updates");
                updates_description.label = _("Manually refreshing updates may resolve the issue");
                button_stack.visible_child_name = "refresh";
                break;
        }

        // Listed with an update that is waiting, or that the helper just refused to download
        string[] facts = {};
        if (current_state.state == AVAILABLE || current_state.state == ERROR) {
            try {
                facts = (yield update_proxy.get_update_details ()).packages;
            } catch (Error e) {
                debug ("No update details: %s", e.message);
            }
        }
        blocked_apps.set_facts (facts);
        // The download would only be refused; Refresh looks again once the apps are dealt with
        update_button.sensitive = !blocked_apps.any;
        if (blocked_apps.any) {
            updates_image.icon_name = "dialog-warning";
            updates_title.label = _("Update Waiting for Your Apps");
            updates_description.label = _("These apps would stop working. Update or uninstall them first.");
        }

        Idle.add (() => {
            update_min_height ();
            return Source.REMOVE;
        });
    }

    private async void load_bootc_status () {
        try {
            bootc_status = yield BootcStatus.read ();
        } catch (Error e) {
            warning ("Couldn't read bootc status: %s", e.message);
            return;
        }

        var booted = bootc_status.booted;
        if (booted != null) {
            var version = booted.version != "" ? booted.version : _("unknown version");
            var image = booted.image_ref != "" ? booted.image_ref : bootc_status.spec_image;
            image_label.label = "%s · %s · %s".printf (version, image, booted.short_digest);
            image_label.visible = true;
        }

        var previous = bootc_status.rollback;
        rollback_row.visible = previous != null;
        if (previous != null) {
            rollback_description.label = _("Go back to %s (%s) after restarting.").printf (
                previous.version != "" ? previous.version : _("the previous version"),
                previous.short_digest
            );
        }
    }

    private void rollback_clicked () {
        var dialog = new Granite.MessageDialog (
            _("Roll Back to the Previous Update?"),
            _("Your computer will start from the previous system version the next time it restarts. Your files and apps are not affected."),
            new ThemedIcon ("system-reboot"),
            Gtk.ButtonsType.CANCEL
        ) {
            transient_for = (Gtk.Window) get_root (),
            modal = true
        };
        dialog.add_button (_("Roll Back"), Gtk.ResponseType.ACCEPT);

        dialog.response.connect ((response) => {
            dialog.destroy ();
            if (response == Gtk.ResponseType.ACCEPT) {
                do_rollback.begin ();
            }
        });
        dialog.present ();
    }

    private async void do_rollback () {
        try {
            yield BootcStatus.rollback_to_previous ();
        } catch (Error e) {
            critical ("Failed to roll back: %s", e.message);

            var error_dialog = new Granite.MessageDialog (
                _("Couldn't Roll Back"),
                _("The previous update could not be restored."),
                new ThemedIcon ("dialog-error")
            ) {
                transient_for = (Gtk.Window) get_root (),
                modal = true
            };
            error_dialog.show_error_details (e.message);
            error_dialog.response.connect (error_dialog.destroy);
            error_dialog.present ();
            return;
        }

        var restart_dialog = new Granite.MessageDialog (
            _("Restart to Finish Rolling Back"),
            _("Restart your computer to start from the previous system version."),
            new ThemedIcon ("system-reboot"),
            Gtk.ButtonsType.CANCEL
        ) {
            transient_for = (Gtk.Window) get_root (),
            modal = true
        };
        restart_dialog.add_button (_("Restart"), Gtk.ResponseType.ACCEPT).add_css_class (Granite.CssClass.SUGGESTED);
        restart_dialog.response.connect ((response) => {
            restart_dialog.destroy ();
            if (response == Gtk.ResponseType.ACCEPT) {
                LoginManager.get_instance ().reboot ();
            }
        });
        restart_dialog.present ();

        load_bootc_status.begin ();
    }

    private uint pulse_id = 0;

    private void start_pulse () {
        if (pulse_id != 0) {
            return;
        }

        pulse_id = Timeout.add (150, () => {
            update_progress_bar.pulse ();
            return Source.CONTINUE;
        });
    }

    private void stop_pulse () {
        if (pulse_id != 0) {
            Source.remove (pulse_id);
            pulse_id = 0;
        }
    }

    private string to_progress_text (uint64 remain_size, uint64 total_size) {
        if (total_size == 0) {
            return "";
        }

        uint64 current_size = total_size - remain_size;
        string current_size_str = GLib.format_size (current_size);
        string total_size_str = GLib.format_size (total_size);

        return _("%s of %s").printf (current_size_str, total_size_str);
    }

    private void details_clicked () {
        if (current_state == null) {
            return;
        }

        if (current_state.state == ERROR) {
            var message_dialog = new Granite.MessageDialog (
                _("Failed to download updates"),
                _("This may have been caused by sideloaded or manually compiled software, a third-party software source, or a package manager error. Manually refreshing updates may resolve the issue."),
                new ThemedIcon ("dialog-error")
            ) {
                transient_for = (Gtk.Window) get_root (),
                modal = true
            };

            message_dialog.show_error_details (current_state.message);

            message_dialog.response.connect (message_dialog.destroy);
            message_dialog.present ();
            return;
        }

        if (BootcStatus.is_bootc ()) {
            var bootc_dialog = new BootcUpdateDialog (packages) {
                transient_for = (Gtk.Window) get_root ()
            };
            bootc_dialog.present ();
            return;
        }

        var details_dialog = new UpdateDetailsDialog (packages) {
            transient_for = (Gtk.Window) get_root ()
        };
        details_dialog.present ();
    }

    private async void refresh_clicked () {
        if (update_proxy == null) {
            return;
        }

        try {
            yield update_proxy.check_for_updates (true, false);
        } catch (Error e) {
            critical ("Failed to check for updates: %s", e.message);
        }
    }

    private void launch_uri (string uri) {
        var uri_launcher = new Gtk.UriLauncher (uri);
        uri_launcher.launch.begin (
            ((Gtk.Application) GLib.Application.get_default ()).active_window,
            null
        );
    }

    private void settings_restore_clicked () {
        var dialog = new Granite.MessageDialog (
            _("System Settings Will Be Restored to The Factory Defaults"),
            _("All system settings and data will be reset to the default values. Personal data, such as music and pictures, will be unaffected."),
            new ThemedIcon ("preferences-system"),
            Gtk.ButtonsType.CANCEL
        ) {
            badge_icon = new ThemedIcon ("edit-clear"),
            transient_for = (Gtk.Window) this.get_root ()
        };

        var continue_button = dialog.add_button (_("Restore Settings"), Gtk.ResponseType.ACCEPT);
        continue_button.add_css_class (Granite.CssClass.DESTRUCTIVE);

        dialog.response.connect ((response) => {
            dialog.destroy ();
            if (response == Gtk.ResponseType.ACCEPT) {
                var all_schemas = get_pantheon_schemas ();

                foreach (var schema in all_schemas) {
                    reset_recursively (schema);
                }
            }
        });
        dialog.present ();
    }

    private static void reset_all_keys (GLib.Settings settings) {
        var schema = SettingsSchemaSource.get_default ().lookup (
            settings.schema_id,
            true
        );

        foreach (var key in schema.list_keys ()) {
            settings.reset (key);
        }
    }

    private static string[] get_pantheon_schemas () {
        string[] schemas = {};
        string[] pantheon_schemas = {};
        string[] prefixes = {
            "io.elementary.desktop",
            "com.oculusdesktop.dock",
            "com.oculusdesktop.onboarding",
            "com.oculusdesktop.settings",
            "com.oculusdesktop.settings-daemon",
            "com.oculusdesktop.wingpanel",
            "org.gnome.desktop",
            "org.gnome.settings-daemon",
            "org.pantheon.desktop"
        };

        var sss = SettingsSchemaSource.get_default ();

        sss.list_schemas (true, out schemas, null);

        foreach (var schema in schemas) {
            foreach (var prefix in prefixes) {
                if (schema.has_prefix (prefix)) {
                    pantheon_schemas += schema;
                }
            }
        }
        return pantheon_schemas;
    }

    private static void reset_recursively (string schema) {
        var settings = new GLib.Settings (schema);
        // change into delay mode
        // so changes take place when apply () is called
        settings.delay ();

        reset_all_keys (settings);

        foreach (var child in settings.list_children ()) {
            var child_settings = settings.get_child (child);

            reset_all_keys (child_settings);
        }
        settings.apply ();
        GLib.Settings.sync ();
    }

    private class LinkRow : Gtk.ListBoxRow {
        public string uri { get; construct; }
        public string icon_name { get; construct; }
        public string label_string { get; construct; }
        public string color { get; construct; }

        public LinkRow (string uri, string label_string, string icon_name, string color) {
            Object (
                uri: uri,
                label_string: label_string,
                icon_name: icon_name,
                color: color
            );
        }

        class construct {
            set_accessible_role (LINK);
        }

        construct {

            var image = new Gtk.Image.from_icon_name (icon_name) {
                pixel_size = 16
            };
            image.add_css_class (Granite.CssClass.ACCENT);
            image.add_css_class (color);

            var left_label = new Gtk.Label (label_string) {
                hexpand = true,
                xalign = 0
            };

            var link_image = new Gtk.Image.from_icon_name ("adw-external-link-symbolic");

            var box = new Gtk.Box (HORIZONTAL, 0);
            box.append (image);
            box.append (left_label);
            box.append (link_image);

            child = box;
            add_css_class ("link");
        }
    }
}
