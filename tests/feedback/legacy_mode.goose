import testing from "../../testing";
// m7: pending/xfail in a mode-gated suite, as a downstream project would write.
fn test_legacy_mode(t: Test&) {
    var enabled: u8[>..] = [];
    if !env("GOOSE_TEST_LEGACY_MODE", enabled) || enabled != "1" {
        t.omit(Omit.Skip, "legacy mode; set GOOSE_TEST_LEGACY_MODE=1");
    }
    var actual = 3;
    t.xfail("legacy expectation: current produces 3") { t.equal(actual, 2); };
}
