import testing;
import process;
import std;
fn json(t: Test&) {
    var prefix: u8[>..] = [];
    prefix.resize(512, 97);
    let start = str("{\"prefix\":\"", prefix, "\",\"items\":[{}, {\"id\":");
    t.json_equal(str(start, "17}]}"), str(start, "19}]}"));
}
fn missing(t: Test&) { t.json_equal("{\"a\":[]}", "{\"a\":[0]}"); }
fn extra(t: Test&) { t.json_equal("{\"a\":false}", "{}"); }
fn depth(t: Test&) {
    var nested: u8[>..] = [];
    nested.resize(257, 91); nested.push('1'); nested.resize(515, 93);
    t.json_equal(nested, nested);
}
fn output(t: Test&) {
    var prefix: u8[>..] = [];
    prefix.resize(32768, 65);
    t.it("late difference") {
        let _, out, _ = t.command(["/bin/cat"], ProcessOptions { input: str(prefix, "1") });
        t.equal(out, str(prefix, "2"));
    };
}
