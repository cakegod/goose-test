import testing;
import os;
fn agreement(t: Test&) {
    var label: u8[>..] = [];
    if !env("GT_LABEL", label) { t.check(false, "backend required"); }
    let dir = t.temp_dir(".cache/goose/feedback-snapshot", Scratch.At { t.path(Base.Repo) });
    t.snapshot("common", str(dir, "/first"));
    t.snapshot(label, str(dir, "/second"));
}
fn incomplete(t: Test&) {
    t.snapshot("candidate", ".cache/goose/feedback-snapshot/first");
    t.check(false, "later failure");
}
fn duplicate(t: Test&) {
    t.snapshot("a", ".cache/goose/feedback-snapshot/first");
    t.snapshot("b", "./.cache/goose/feedback-snapshot/first");
}
