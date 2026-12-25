import testing from "../../testing";
import os;
// Debug fails while native only skips: verify must keep the failure exit code.
fn test_debug_fail_native_skip(t: Test&) {
    var label: u8[>..] = [];
    if env("GT_LABEL", label) && label == "debug" { t.check(false, "debug failure"); }
    t.omit(Omit.Skip, "native skip");
}
