import testing from "../testing";
import os;
fn test_retry(t: Test&) {
    var flag: u8[>..] = [];
    t.equal(env("GT_REPRODUCE", flag), false, "expected for history check");
}
fn test_other(t: Test&) { t.check(true); }
