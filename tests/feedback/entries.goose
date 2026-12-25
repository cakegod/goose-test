import testing from "../../testing";
// Directory names containing newlines remain one NUL-separated entry.
fn test_newline_entry(t: Test&) {
    let dir = t.sandbox();
    t.write_fixture(dir, "line\nbreak", "x");
    let names = t.entry_names(dir);
    t.equal(names, "line\nbreak");
    t.expect_entries(dir, ["line\nbreak"]);
}
