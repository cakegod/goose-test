import testing from "../../testing";
import process from "../../process";
// preserve checks the file even when the body exits through done_row.
fn preserve_done_row_modified(t: Test&) {
    t.it("modified") {
        t.in_sandbox() { dir =>
            let path = str(dir.root, "/f");
            dir.fixture("f", "before");
            t.preserve(path) {
                dir.fixture("f", "after");
                t.done_row();
            };
        };
    };
}
fn preserve_done_row_ok(t: Test&) {
    t.it("ok") {
        t.in_sandbox() { dir =>
            let path = str(dir.root, "/f");
            dir.fixture("f", "before");
            t.preserve(path) {
                dir.fixture("f", "after");
                dir.fixture("f", "before");
                t.done_row();
            };
        };
    };
}
