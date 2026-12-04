/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Parsing and helpers for `bootc status --format=json` (Oculus Desktop is image-based).
 * The parser has no GUI dependencies so it can be unit tested with fixtures.
 */

public class About.BootcDeployment : Object {
    public string image_ref { get; set; default = ""; }
    public string version { get; set; default = ""; }
    public string digest { get; set; default = ""; }

    public string short_digest {
        owned get {
            var d = digest.has_prefix ("sha256:") ? digest.substring (7) : digest;
            return d.length > 12 ? d.substring (0, 12) : d;
        }
    }
}

public class About.BootcStatus : Object {
    public const string BOOTC = "/usr/bin/bootc";

    public string spec_image { get; private set; default = ""; }
    public BootcDeployment? booted { get; private set; default = null; }
    public BootcDeployment? staged { get; private set; default = null; }
    public BootcDeployment? rollback { get; private set; default = null; }

    public static bool is_bootc () {
        return FileUtils.test ("/run/ostree-booted", FileTest.EXISTS);
    }

    public static BootcStatus parse (string json) throws Error {
        var parser = new Json.Parser ();
        parser.load_from_data (json);

        var root = parser.get_root ();
        if (root == null || root.get_node_type () != Json.NodeType.OBJECT) {
            throw new IOError.INVALID_DATA ("bootc status: unexpected JSON");
        }

        var status = new BootcStatus ();
        var root_obj = root.get_object ();

        if (root_obj.has_member ("spec") && !root_obj.get_null_member ("spec")) {
            var spec = root_obj.get_object_member ("spec");
            if (spec.has_member ("image") && !spec.get_null_member ("image")) {
                status.spec_image = spec.get_object_member ("image").get_string_member_with_default ("image", "");
            }
        }

        if (!root_obj.has_member ("status") || root_obj.get_null_member ("status")) {
            throw new IOError.INVALID_DATA ("bootc status: missing status");
        }

        var st = root_obj.get_object_member ("status");
        status.booted = parse_deployment (st, "booted");
        status.staged = parse_deployment (st, "staged");
        status.rollback = parse_deployment (st, "rollback");

        return status;
    }

    private static BootcDeployment? parse_deployment (Json.Object status, string key) {
        if (!status.has_member (key) || status.get_null_member (key)) {
            return null;
        }

        var entry = status.get_object_member (key);
        var deployment = new BootcDeployment ();

        if (entry.has_member ("image") && !entry.get_null_member ("image")) {
            var image = entry.get_object_member ("image");
            deployment.version = image.get_string_member_with_default ("version", "");
            deployment.digest = image.get_string_member_with_default ("imageDigest", "");

            if (image.has_member ("image") && !image.get_null_member ("image")) {
                deployment.image_ref = image.get_object_member ("image").get_string_member_with_default ("image", "");
            }
        }

        return deployment;
    }

    private static bool is_wheel_member () {
        unowned var wheel = Posix.getgrnam ("wheel");
        if (wheel == null) {
            return false;
        }

        if (Posix.getgid () == wheel.gr_gid) {
            return true;
        }

        var user = GLib.Environment.get_user_name ();
        foreach (unowned var member in wheel.gr_mem) {
            if (member == user) {
                return true;
            }
        }

        return false;
    }

    /**
     * Reads the current status. `bootc status` may need root; wheel members are pre-authorized
     * by os-image's 50-oculus-bootc.rules, so only they get the pkexec fallback (no surprise prompt).
     */
    public static async BootcStatus read () throws Error {
        // bootc needs root; os-image publishes a world-readable snapshot (oculus-bootc-status.timer).
        try {
            string snapshot;
            FileUtils.get_contents ("/run/oculus/bootc-status.json", out snapshot);
            return parse (snapshot);
        } catch (Error e) {
            debug ("No usable bootc status snapshot: %s", e.message);
        }

        string[] argv = { BOOTC, "status", "--format=json" };

        try {
            return parse (yield run (argv));
        } catch (Error e) {
            if (!is_wheel_member ()) {
                throw e;
            }
        }

        return parse (yield run ({ "pkexec", BOOTC, "status", "--format=json" }));
    }

    /** Runs `pkexec bootc rollback`; the new deployment applies at next boot. */
    public static async void rollback_to_previous () throws Error {
        yield run ({ "pkexec", BOOTC, "rollback" });

        // Refresh the snapshot so Settings and the notifier see the rollback; best effort.
        try {
            yield run ({ "pkexec", "/usr/libexec/oculus-bootc-status-snapshot", "--force-check" });
        } catch (Error e) {
            debug ("Couldn't refresh bootc snapshot: %s", e.message);
        }
    }

    private static async string run (string[] argv) throws Error {
        var process = new Subprocess.newv (argv, SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_MERGE);
        string? output;
        yield process.communicate_utf8_async (null, null, out output, null);

        if (!process.get_successful ()) {
            throw new IOError.FAILED ("%s failed: %s".printf (argv[argv.length - 1], output ?? ""));
        }

        return output ?? "";
    }
}
