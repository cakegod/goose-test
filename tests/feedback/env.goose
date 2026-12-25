import testing from "../../testing";
import process from "../../process";
// M6: ProcessOptions.environment overlays the ambient environment by default;
// clear_environment replaces it.
fn test_overlay(t: Test&) {
    t.equal(t.env_or_skip("APP_BASE", "overlay input"), "kept");
    let _, out, _ = t.command(["/bin/sh", "-c", "printf \"%s|%s\" \"$GT_OVERLAY\" \"$APP_BASE\""], ProcessOptions { environment: ["GT_OVERLAY=yes"] });
    t.equal(out, "yes|kept");
}
fn test_replace(t: Test&) {
    let _, out, _ = t.command(["/bin/sh", "-c", "printf \"%s|%s\" \"$GT_OVERLAY\" \"$APP_BASE\""], ProcessOptions { environment: ["GT_OVERLAY=only"], clear_environment: true });
    t.equal(out, "only|");
}
fn test_run_replace(t: Test&) {
    let code, out, _ = t.command(["/bin/sh", "-c", "printf \"%s|%s\" \"$GT_OVERLAY\" \"$APP_BASE\""], ProcessOptions { environment: ["GT_OVERLAY=old"], clear_environment: true }, Exit.Raw);
    t.equal(code, 0);
    t.equal(out, "old|");
}
fn test_empty_replace(t: Test&) {
    let _, out, _ = t.command(["/usr/bin/printenv", "APP_BASE"], ProcessOptions { clear_environment: true }, Exit.Code { 1 });
    t.equal(out.len, 0);
    let code, value, _ = t.command(["/usr/bin/printenv", "APP_BASE"], ProcessOptions {}, Exit.Raw);
    t.equal(code, 0);
    t.equal(value, "kept\n");
}
fn test_duplicate_environment(t: Test&) {
    let _, clear_out, _ = t.command(["/usr/bin/env"], ProcessOptions { environment: ["GT_DUP=first", "GT_DUP=second"], clear_environment: true });
    t.equal(clear_out, "GT_DUP=second\n");
    let _, out, _ = t.command(["/bin/sh", "-c", "printf '%s|%s' \"$GT_DUP\" \"$(env | grep -c '^GT_DUP=')\""], ProcessOptions { environment: ["GT_DUP=first", "GT_DUP=second"] });
    t.equal(out, "second|1");
}
fn test_preview(t: Test&) {
    var data: u8[>..] = [];
    for size in [1024, 1025, 1200, 1535, 1536, 1537] {
        data.resize(size, 'x');
        let preview = stream_preview(data, "stdout");
        if size <= 1536 { t.equal(preview, str("stdout (", size, " bytes): ", data)); }
        else { t.check(find(preview, "[1 bytes omitted]") >= 0); }
    }
}
