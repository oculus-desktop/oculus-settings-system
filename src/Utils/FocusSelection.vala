/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

namespace About {
    /**
     * GTK selects all of a selectable label or an entry when it gets focus, so whichever one comes
     * first on a page opens selected. Undo that once GTK is done; selecting by hand still works.
     */
    public void unselect_on_focus (Gtk.Widget widget) {
        var controller = new Gtk.EventControllerFocus ();
        controller.enter.connect (() => {
            // Held until the idle has run: the page may be gone by then
            var target = controller.get_widget ();
            Idle.add (() => {
                int start, end;
                if (target is Gtk.Label) {
                    var label = (Gtk.Label) target;
                    if (label.get_selection_bounds (out start, out end) && start == 0 && end == label.get_text ().char_count ()) {
                        label.select_region (0, 0);
                    }
                } else if (target is Gtk.Editable) {
                    var editable = (Gtk.Editable) target;
                    if (editable.get_selection_bounds (out start, out end) && start == 0 && end == editable.text.char_count ()) {
                        editable.select_region (0, 0);
                    }
                }

                return Source.REMOVE;
            });
        });
        widget.add_controller (controller);
    }
}
