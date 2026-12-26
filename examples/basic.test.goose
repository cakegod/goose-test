import testing from "../testing";
import std;
// fn test_comment() {}
/* nested /* fn test_nested() {} */ comment */
fn identity(t: Test&) {
    let text = "fn test_quoted() {}";
    t.check(find(text, "quoted") >= 0);
    t.check(find(text, "missing") < 0);
    t.each(10) { i => t.equal(i + i, i * 2); };
}
fn bits(t: Test&) {
    t.each(1000, true) { _, r =>
        let n = rand_u64(r);
        t.equal((n >> 1) << 1, n & ~(1 as u64));
    };
}
