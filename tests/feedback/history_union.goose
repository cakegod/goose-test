import testing from "../../testing";
import os;
// Fails only in debug so verify must retain the history across native passing.
fn test_backend_split(t: Test&) {
    var label: u8[>..] = [];
    if env("GT_LABEL", label) && label == "debug" { t.check(false, "debug only"); }
    t.check(true);
}
