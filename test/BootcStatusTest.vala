/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Fixture tests for the About plug's bootc status parser.
 */

string fixtures_dir;

string read_fixture (string name) {
    string contents;
    try {
        FileUtils.get_contents (Path.build_filename (fixtures_dir, name), out contents);
    } catch (Error e) {
        error ("Cannot read fixture %s: %s", name, e.message);
    }
    return contents;
}

void test_up_to_date () {
    try {
        var status = About.BootcStatus.parse (read_fixture ("status-up-to-date.json"));
        assert (status.spec_image == "ghcr.io/oculus-desktop/os-image:latest");
        assert (status.booted.version == "45.20261201.0");
        assert (status.booted.image_ref == "ghcr.io/oculus-desktop/os-image:latest");
        assert (status.booted.short_digest == "aaaaaaaaaaaa");
        assert (status.staged == null);
        assert (status.rollback == null);
    } catch (Error e) {
        error (e.message);
    }
}

void test_staged_with_rollback () {
    try {
        var status = About.BootcStatus.parse (read_fixture ("status-staged-with-rollback.json"));
        assert (status.staged != null);
        assert (status.staged.version == "45.20261203.0");
        assert (status.rollback != null);
        assert (status.rollback.version == "45.20261120.0");
    } catch (Error e) {
        error (e.message);
    }
}

void test_bad_input () {
    try {
        About.BootcStatus.parse ("{}");
        assert_not_reached ();
    } catch (Error e) {
        // expected: no "status" member
    }
}

int main (string[] args) {
    Test.init (ref args);
    fixtures_dir = args.length > 1 ? args[1] : "fixtures";

    Test.add_func ("/bootc/up-to-date", test_up_to_date);
    Test.add_func ("/bootc/staged-with-rollback", test_staged_with_rollback);
    Test.add_func ("/bootc/bad-input", test_bad_input);

    return Test.run ();
}
