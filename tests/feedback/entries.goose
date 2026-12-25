import testing from "../../testing";
// Directory names containing newlines remain one NUL-separated entry.
fn test_newline_entry(t: Test&) {
    let dir = t.temp_dir("", Scratch.Fresh);
    t.fixture("line\nbreak", "x", Scratch.At { dir });
    let names = t.entry_names(dir);
    t.equal(names, "line\nbreak");
    t.entries_equal(dir, ["line\nbreak"]);
}
