import testing;
import process;
import std;

fn test_items(t: Test&) {
    let _, out, _ = t.command([t.binary("app"), "items"]);
    t.items_equal(out[..], "aab", Items.Multiset);
}
fn test_invalid(t: Test&) {
    t.command([t.binary("app"), "--invalid"], ProcessOptions {}, Exit.Reject { "invalid option" });
}
fn test_json(t: Test&) {
    var prefix: u8[>..] = [];
    prefix.resize(512, 97);
    let _, out, _ = t.command([t.binary("app"), "json"]);
    t.json_equal(out, str("{\"prefix\":\"", prefix, "\",\"items\":[{\"id\":19}]}"));
}
fn test_preserve(t: Test&) {
    let path = t.fixture("input", "original");
    t.preserve(path) { t.command([t.binary("app"), "update", path], ProcessOptions {}, Exit.Reject { "invalid request" }); };
}
