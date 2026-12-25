import testing;
import process;
import std;

fn test_items(t: Test&) {
    let out, _ = t.expect([t.binary("app"), "items"]);
    t.multiset_equal(out[..], "aab");
}
fn test_invalid(t: Test&) {
    t.reject([t.binary("app"), "--invalid"], "invalid option");
}
fn test_json(t: Test&) {
    var prefix: u8[>..] = [];
    prefix.resize(512, 97);
    let out, _ = t.expect([t.binary("app"), "json"]);
    t.json_equal(out, str("{\"prefix\":\"", prefix, "\",\"items\":[{\"id\":19}]}"));
}
fn test_preserve(t: Test&) {
    let path = t.fixture("input", "original");
    t.preserve(path) { t.reject([t.binary("app"), "update", path], "invalid request"); };
}
