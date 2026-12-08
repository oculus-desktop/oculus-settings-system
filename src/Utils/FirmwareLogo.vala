/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

namespace About.FirmwareLogo {
    private const string PATH = "/sys/firmware/acpi/bgrt/image";
    private const int WIDTH = 192;

    /**
     * The boot splash logo the firmware publishes (ACPI BGRT), on the black it is drawn for.
     * Null when this computer has none.
     */
    public Gtk.Widget? create () {
        Gdk.Pixbuf image;
        try {
            image = new Gdk.Pixbuf.from_file (PATH);
        } catch (Error e) {
            debug ("No firmware logo: %s", e.message);
            return null;
        }

        var logo = crop_black_border (image);
        if (logo == null) {
            return null;
        }

        var picture = new Gtk.Picture.for_paintable (Gdk.Texture.for_pixbuf (logo)) {
            can_shrink = true
        };

        var clamp = new Adw.Clamp () {
            child = picture,
            maximum_size = WIDTH,
            tightening_threshold = WIDTH,
            width_request = WIDTH
        };

        var tile = new Adw.Bin () {
            child = clamp,
            valign = CENTER
        };
        tile.add_css_class ("firmware-logo");

        return tile;
    }

    // Some firmware pads the logo with a lot of black, which would leave it tiny
    private Gdk.Pixbuf? crop_black_border (Gdk.Pixbuf image) {
        unowned uint8[] pixels = image.get_pixels_with_length ();
        int channels = image.n_channels;
        int left = image.width, top = image.height, right = -1, bottom = -1;

        for (int y = 0; y < image.height; y++) {
            for (int x = 0; x < image.width; x++) {
                int i = y * image.rowstride + x * channels;
                if (pixels[i] > 32 || pixels[i + 1] > 32 || pixels[i + 2] > 32) {
                    left = int.min (left, x);
                    right = int.max (right, x);
                    top = int.min (top, y);
                    bottom = int.max (bottom, y);
                }
            }
        }

        if (right < 0) {
            return null;
        }

        return new Gdk.Pixbuf.subpixbuf (image, left, top, right - left + 1, bottom - top + 1);
    }
}
