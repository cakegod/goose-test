import testing from "../../testing";
import process from "../../process";
// M7: t.command failures show argv, cwd, env mode, stdout/stderr and bounded
// tails with an explicit omitted-byte marker.
fn test_diag(t: Test&) {
    let _, out, err = t.command(["/bin/sh", "-c", "printf out; printf err >&2; exit 3"],
        ProcessOptions { cwd: "/tmp", environment: ["GT_FLAG=1"] }, Exit.Code { 0 });
}
fn test_long(t: Test&) {
    let _, out, err = t.command(["/bin/sh", "-c", "i=0; while [ $i -lt 3000 ]; do printf x; i=$((i+1)); done; exit 5"],
        ProcessOptions { cwd: "/tmp" }, Exit.Code { 0 });
}
