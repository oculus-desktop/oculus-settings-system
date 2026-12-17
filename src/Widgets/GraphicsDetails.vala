/*
 * Copyright 2025 Oculus Desktop
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

/**
 * Graphics mode and per-GPU details for computers with NVIDIA graphics: which mode is running (Hybrid, integrated
 * only, NVIDIA only), the driver bound to each GPU and whether it is awake. The mode comes from
 * /run/oculus/gpu-mode.json (/usr/libexec/oculus-gpu-mode); GPUs and drivers are read from sysfs. Nothing here
 * talks to the GPU itself, so showing it never wakes a sleeping NVIDIA GPU.
 */
public class About.GraphicsDetails : Gtk.Box {
    private const string STATUS_PATH = "/run/oculus/gpu-mode.json";
    private const string PCI_IDS = "/usr/share/hwdata/pci.ids";

    private Gtk.Label mode_label;
    private Gtk.Label mode_description;
    private Gtk.Box restart_box;
    private Gtk.Label restart_label;
    private Gtk.Box gpu_box;
    private GLib.FileMonitor? monitor = null;
    private uint refresh_id = 0;

    private string saved_mode = "hybrid";
    private string applied_mode = "hybrid";
    private string panel_gpu = "unknown";
    private string integrated_name = "Intel";
    private string unavailable_reason = "none";
    private bool restart_needed = false;
    private bool nvidia_gpu = false;
    private bool integrated_gpu = false;
    private bool display_on_integrated = true;

    construct {
        orientation = VERTICAL;
        spacing = 6;
        visible = false;
        margin_top = 6;

        mode_label = new Gtk.Label ("") {
            selectable = true,
            use_markup = true,
            xalign = 0
        };

        mode_description = new Gtk.Label ("") {
            selectable = true,
            wrap = true,
            xalign = 0
        };
        mode_description.add_css_class (Granite.CssClass.DIM);

        restart_label = new Gtk.Label ("") {
            wrap = true,
            xalign = 0,
            hexpand = true
        };

        var restart_button = new Gtk.Button.with_label (_("Restart…")) {
            valign = CENTER
        };
        restart_button.add_css_class (Granite.CssClass.SUGGESTED);
        restart_button.clicked.connect (ask_restart);

        restart_box = new Gtk.Box (HORIZONTAL, 12) {
            visible = false
        };
        restart_box.append (new Gtk.Image.from_icon_name ("dialog-information-symbolic"));
        restart_box.append (restart_label);
        restart_box.append (restart_button);

        gpu_box = new Gtk.Box (VERTICAL, 6) {
            margin_top = 6
        };

        append (mode_label);
        append (mode_description);
        append (restart_box);
        append (gpu_box);

        try {
            monitor = GLib.File.new_for_path (STATUS_PATH).monitor_file (NONE);
            monitor.changed.connect (() => refresh.begin ());
        } catch (Error e) {
            debug ("Cannot monitor %s: %s", STATUS_PATH, e.message);
        }

        // GPU sleep state changes without any file event, so look again now and then while the page is visible
        map.connect (() => {
            refresh.begin ();
            refresh_id = GLib.Timeout.add_seconds (5, () => {
                refresh.begin ();
                return Source.CONTINUE;
            });
        });
        unmap.connect (() => {
            if (refresh_id != 0) {
                GLib.Source.remove (refresh_id);
                refresh_id = 0;
            }
        });

        refresh.begin ();
    }

    private async void refresh () {
        try {
            uint8[] contents;
            yield GLib.File.new_for_path (STATUS_PATH).load_contents_async (null, out contents, null);
            var parser = new Json.Parser ();
            parser.load_from_data ((string) contents);
            var root = parser.get_root ().get_object ();

            saved_mode = root.get_string_member_with_default ("mode", "hybrid");
            applied_mode = root.get_string_member_with_default ("applied", "hybrid");
            restart_needed = root.get_boolean_member_with_default ("restart_needed", false);
            unavailable_reason = root.get_string_member_with_default ("reason", "none");
            panel_gpu = root.get_string_member_with_default ("panel_gpu", "unknown");
            integrated_name = root.get_string_member_with_default ("integrated_vendor", "intel") == "amd" ? "AMD" : "Intel";
            nvidia_gpu = root.get_boolean_member_with_default ("nvidia_gpu", false);
            integrated_gpu = root.get_boolean_member_with_default ("integrated_gpu", false);
            display_on_integrated = root.get_boolean_member_with_default ("display_on_integrated", true);
        } catch (Error e) {
            debug ("No graphics mode status: %s", e.message);
            nvidia_gpu = false;
        }

        visible = nvidia_gpu;
        if (!nvidia_gpu) {
            return;
        }

        update_mode ();
        update_gpus ();
    }

    private void update_mode () {
        // Without an integrated GPU (a desktop with only an NVIDIA card) there is nothing to choose between
        if (!integrated_gpu) {
            mode_label.label = "<b>%s</b>".printf (_("Graphics mode: NVIDIA only"));
            mode_description.label = _("This computer has only NVIDIA graphics.");
            restart_box.visible = false;
            return;
        }

        string name, description;
        switch (applied_mode) {
            case "intel":
                name = _("%s only").printf (integrated_name);
                description = _("%s graphics draw the screen. NVIDIA graphics are switched off to save power, and apps cannot use them.").printf (integrated_name);
                break;
            case "nvidia":
                if (panel_gpu == "nvidia") {
                    name = _("NVIDIA only, connected directly");
                    description = _("NVIDIA graphics draw everything and are connected straight to the display.");
                } else if (panel_gpu == "unknown") {
                    name = _("NVIDIA only");
                    description = _("NVIDIA graphics draw everything.");
                } else {
                    name = _("NVIDIA only, through %s").printf (integrated_name);
                    description = _("NVIDIA graphics draw everything, but the built-in display is wired to %s graphics, so each frame is handed over to them. Some laptops can connect the display straight to NVIDIA graphics from the BIOS or firmware settings.").printf (integrated_name);
                }
                if (!display_on_integrated) {
                    description += " " + _("No monitor is connected to the %s graphics, so they can't be used.").printf (integrated_name);
                }
                break;
            default:
                name = _("Hybrid");
                description = _("%s graphics draw the screen. NVIDIA graphics turn on only for apps that ask for them, and sleep when idle.").printf (integrated_name);
                break;
        }

        mode_label.label = "<b>%s</b>".printf (_("Graphics mode: %s").printf (name));
        mode_description.label = description;

        restart_box.visible = restart_needed;
        if (restart_needed) {
            restart_label.label = _("Restart to switch to %s.").printf (mode_name (saved_mode));
        } else if (unavailable_reason == "secure-boot") {
            restart_box.visible = false;
        }
    }

    private string mode_name (string mode) {
        switch (mode) {
            case "intel":
                return _("%s graphics only").printf (integrated_name);
            case "nvidia":
                return _("NVIDIA graphics only");
            default:
                return _("Hybrid graphics");
        }
    }

    private void update_gpus () {
        Gtk.Widget? child = gpu_box.get_first_child ();
        while (child != null) {
            var next = child.get_next_sibling ();
            gpu_box.remove (child);
            child = next;
        }

        try {
            var dir = Dir.open ("/sys/bus/pci/devices");
            string? entry;
            string[] entries = {};
            while ((entry = dir.read_name ()) != null) {
                entries += entry;
            }
            // Stable order: the order the PCI bus lists them in
            for (int i = 0; i < entries.length; i++) {
                for (int j = i + 1; j < entries.length; j++) {
                    if (strcmp (entries[j], entries[i]) < 0) {
                        var tmp = entries[i];
                        entries[i] = entries[j];
                        entries[j] = tmp;
                    }
                }
            }

            foreach (var e in entries) {
                var path = "/sys/bus/pci/devices/" + e;
                if (!read_sysfs (path + "/class").has_prefix ("0x03")) {
                    continue;
                }
                add_gpu_rows (path);
            }
        } catch (Error e) {
            debug ("Cannot list GPUs: %s", e.message);
        }

        if (applied_mode == "intel" && nvidia_gpu) {
            var off = new Gtk.Label (_("NVIDIA graphics: switched off")) {
                xalign = 0
            };
            gpu_box.append (off);
        }
    }

    private void add_gpu_rows (string path) {
        var vendor = read_sysfs (path + "/vendor").replace ("0x", "");
        var device = read_sysfs (path + "/device").replace ("0x", "");

        var title = new Gtk.Label ("<b>%s</b>".printf (Markup.escape_text (gpu_name (vendor, device)))) {
            selectable = true,
            use_markup = true,
            xalign = 0
        };

        var driver_label = new Gtk.Label (_("Driver: %s").printf (driver_description (path))) {
            selectable = true,
            ellipsize = MIDDLE,
            xalign = 0
        };
        driver_label.add_css_class (Granite.CssClass.DIM);

        var state_label = new Gtk.Label (state_description (path, vendor)) {
            ellipsize = MIDDLE,
            xalign = 0
        };
        state_label.add_css_class (Granite.CssClass.DIM);

        gpu_box.append (title);
        gpu_box.append (driver_label);
        gpu_box.append (state_label);
    }

    private string driver_description (string path) {
        string driver;
        try {
            driver = Path.get_basename (FileUtils.read_link (path + "/driver"));
        } catch (Error e) {
            return _("No driver loaded");
        }

        switch (driver) {
            case "nvidia":
                var version = read_sysfs ("/sys/module/nvidia/version");
                return version != "" ? _("NVIDIA %s (open kernel module)").printf (version) : _("NVIDIA (open kernel module)");
            case "nouveau":
                return _("Nouveau (open-source, limited 3D performance)");
            case "i915":
                return _("Intel (i915)");
            case "xe":
                return _("Intel (Xe)");
            case "amdgpu":
                return _("AMD (amdgpu)");
            case "radeon":
                return _("AMD (radeon)");
            case "vfio-pci":
                return _("Reserved for virtual machines");
            default:
                return driver;
        }
    }

    private string state_description (string path, string vendor) {
        // The card that owns a connected screen is the one drawing it
        if (drives_a_screen (vendor, path)) {
            return _("Drawing the screen");
        }

        switch (read_sysfs (path + "/power/runtime_status")) {
            case "suspended":
                return _("Powered off to save energy");
            case "active":
                return vendor == "10de" ? _("On, ready for apps") : _("Active");
            default:
                return _("Active");
        }
    }

    private bool drives_a_screen (string vendor, string path) {
        try {
            var dir = Dir.open ("/sys/class/drm");
            string? name;
            while ((name = dir.read_name ()) != null) {
                // Connector entries look like card1-eDP-1
                if (!name.contains ("-")) {
                    continue;
                }

                var connector = "/sys/class/drm/" + name;
                if (read_sysfs (connector + "/status") != "connected") {
                    continue;
                }

                string target;
                try {
                    target = FileUtils.read_link (connector + "/device");
                } catch (Error e) {
                    continue;
                }

                if (Path.get_basename (target) == Path.get_basename (path)) {
                    return true;
                }
            }
        } catch (Error e) {
            debug ("Cannot list screens: %s", e.message);
        }

        return false;
    }

    private string read_sysfs (string path) {
        string contents;
        try {
            FileUtils.get_contents (path, out contents);
        } catch (Error e) {
            return "";
        }

        return contents.strip ();
    }

    private string gpu_name (string vendor, string device) {
        string short_vendor = vendor == "10de" ? "NVIDIA" : vendor == "8086" ? "Intel" : vendor == "1002" ? "AMD" : "";
        var name = lookup_pci_name (vendor, device);
        if (name == null) {
            return short_vendor != "" ? _("%s graphics").printf (short_vendor) : _("Unknown graphics");
        }

        // pci.ids writes "AD106M [GeForce RTX 4070 Max-Q / Mobile]": the marketing name is in the brackets
        int open = name.last_index_of_char ('[');
        int close = name.last_index_of_char (']');
        if (open >= 0 && close > open) {
            name = name.substring (open + 1, close - open - 1);
        }

        return short_vendor != "" && !name.has_prefix (short_vendor) ? "%s %s".printf (short_vendor, name) : name;
    }

    private string? lookup_pci_name (string vendor, string device) {
        try {
            var stream = new DataInputStream (GLib.File.new_for_path (PCI_IDS).read ());
            string? line;
            bool in_vendor = false;
            while ((line = stream.read_line ()) != null) {
                if (line.length == 0 || line[0] == '#') {
                    continue;
                }

                if (line[0] != '\t') {
                    if (in_vendor) {
                        return null;
                    }

                    in_vendor = line.has_prefix (vendor + "  ");
                    continue;
                }

                if (in_vendor && line.has_prefix ("\t" + device + "  ")) {
                    return line.substring (device.length + 3).strip ();
                }
            }
        } catch (Error e) {
            debug ("Cannot read %s: %s", PCI_IDS, e.message);
        }

        return null;
    }

    private void ask_restart () {
        var dialog = new Adw.AlertDialog (
            _("Restart to switch to %s?").printf (mode_name (saved_mode)),
            _("Save your work first. The computer restarts straight away.")
        );
        dialog.add_response ("cancel", _("Cancel"));
        dialog.add_response ("restart", _("Restart"));
        dialog.set_response_appearance ("restart", Adw.ResponseAppearance.SUGGESTED);
        dialog.default_response = "cancel";
        dialog.close_response = "cancel";
        dialog.choose.begin (this, null, (obj, res) => {
            if (dialog.choose.end (res) != "restart") {
                return;
            }

            try {
                var connection = Bus.get_sync (BusType.SYSTEM);
                connection.call_sync (
                    "org.freedesktop.login1", "/org/freedesktop/login1", "org.freedesktop.login1.Manager",
                    "Reboot", new Variant ("(b)", true), null, DBusCallFlags.NONE, -1
                );
            } catch (Error e) {
                warning ("Could not restart: %s", e.message);
            }
        });
    }
}
