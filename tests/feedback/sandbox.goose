import testing from "../../testing";
import process from "../../process";
// Sandbox run honors ProcessOptions environment mode and signed status.
fn test_sandbox_options(t: Test&) {
    t.in_sandbox() { dir =>
        dir.fixture("file", "data");
        let code, out, err = dir.command(["/bin/cat", "file"], ProcessOptions {}, Exit.Raw);
        t.equal(code, 0);
        t.equal(out, "data");
        t.equal(err.len, 0);
        let _, overlay, _ = dir.command(["/bin/sh", "-c", "printf '%s|%s' \"$GT_OVERLAY\" \"$GT_BASE\""], ProcessOptions { environment: ["GT_OVERLAY=yes", "GT_BASE=kept"] }, Exit.Raw);
        t.equal(overlay, "yes|kept");
        let _, cleared, _ = dir.command(["/usr/bin/env"], ProcessOptions { clear_environment: true }, Exit.Raw);
        t.equal(cleared, "");
        let signaled, _, _ = dir.command(["/bin/sh", "-c", "kill -TERM $$"], ProcessOptions {}, Exit.Raw);
        t.equal(signaled, -143);
        let _, text, _ = dir.command(["/bin/cat", "file"]);
        t.equal(text, "data");
        dir.command(["/bin/sh", "-c", "test -f file && echo bad >&2; exit 2"], ProcessOptions {}, Exit.Reject { "bad", 2 });
    };
}
