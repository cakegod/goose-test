import testing;
import os;
fn test_agreement(t: Test&) {
    var label: u8[>..] = [];
    if !env("GT_LABEL", label) { t.fail("backend required"); }
    let dir = t.make_fixture_dir(t.repo_root(), ".cache/goose/feedback-snapshot");
    t.snapshot("common", str(dir, "/first"));
    t.snapshot(label, str(dir, "/second"));
}
fn test_incomplete(t: Test&) {
    t.snapshot("candidate", ".cache/goose/feedback-snapshot/first");
    t.fail("later failure");
}
fn test_duplicate(t: Test&) {
    t.snapshot("a", ".cache/goose/feedback-snapshot/first");
    t.snapshot("b", "./.cache/goose/feedback-snapshot/first");
}
