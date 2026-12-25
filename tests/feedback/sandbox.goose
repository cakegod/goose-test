import testing from "../../testing";
import process from "../../process";
// Sandbox run honors ProcessOptions environment mode and signed status.
fn test_sandbox_options(t: Test&) {
    t.in_sandbox() { dir =>
        dir.put_fixture("file", "data");
        let code, out, err = dir.run(["/bin/cat", "file"]);
        t.equal(code, 0);
        t.equal(out, "data");
        t.empty(err);
        let _, overlay, _ = dir.run(["/bin/sh", "-c", "printf '%s|%s' \"$GT_OVERLAY\" \"$GT_BASE\""],
            ProcessOptions { environment: ["GT_OVERLAY=yes", "GT_BASE=kept"] });
        t.equal(overlay, "yes|kept");
        let _, cleared, _ = dir.run(["/usr/bin/env"], ProcessOptions { clear_environment: true });
        t.equal(cleared, "");
        let signaled, _, _ = dir.run(["/bin/sh", "-c", "kill -TERM $$"]);
        t.equal(signaled, -143);
        let text, _ = dir.expect(["/bin/cat", "file"]);
        t.equal(text, "data");
        dir.reject(["/bin/sh", "-c", "test -f file && echo bad >&2; exit 2"], "bad", ProcessOptions {}, 2);
    };
}
