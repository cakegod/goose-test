import testing;
import process;
import std;

fn items(t: Test&) {
    let _, out, _ = t.command([t.binary("app"), "items"]);
    t.items_equal(out[..], "aab", Items.Multiset);
}
fn invalid(t: Test&) {
    t.command([t.binary("app"), "--invalid"], ProcessOptions {}, Exit.Reject { "invalid option" });
}
fn json(t: Test&) {
    var prefix: u8[>..] = [];
    prefix.resize(512, 97);
    let _, out, _ = t.command([t.binary("app"), "json"]);
    t.json_equal(out, str("{\"prefix\":\"", prefix, "\",\"items\":[{\"id\":19}]}"));
}
fn preserve(t: Test&) {
    let path = t.fixture("input", "original");
    t.preserve(path) { t.command([t.binary("app"), "update", path], ProcessOptions {}, Exit.Reject { "invalid request" }); };
}
