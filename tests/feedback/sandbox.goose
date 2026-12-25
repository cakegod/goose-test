import testing from "../../testing";
import process from "../../process";
// Sandbox invoke_in honors ProcessOptions environment mode and signed status.
fn test_sandbox_options(t: Test&) {
    t.in_sandbox() { dir =>
        dir.put_fixture("file", "data");
        let result = dir.invoke_in(["/bin/cat", "file"]);
        t.equal(result.code, 0);
        t.equal(result.stdout, "data");
        t.empty(result.stderr);
        let overlay = dir.invoke_in(["/bin/sh", "-c", "printf '%s|%s' \"$GT_OVERLAY\" \"$GT_BASE\""],
            ProcessOptions { environment: ["GT_OVERLAY=yes", "GT_BASE=kept"] });
        t.equal(overlay.stdout, "yes|kept");
        let cleared = dir.invoke_in(["/usr/bin/env"], ProcessOptions { clear_environment: true });
        t.equal(cleared.stdout, "");
        let signaled = dir.invoke_in(["/bin/sh", "-c", "kill -TERM $$"]);
        t.equal(signaled.code, -143);
    };
}
