import testing from "../../testing";
import process from "../../process";
// preserve checks the file even when the body exits through row_return.
fn test_preserve_row_return_modified(t: Test&) {
    t.named("modified") {
        t.in_sandbox() { dir =>
            let path = str(dir.root, "/f");
            dir.put_fixture("f", "before");
            t.preserve(path) {
                dir.put_fixture("f", "after");
                t.row_return();
            };
        };
    };
}
fn test_preserve_row_return_ok(t: Test&) {
    t.named("ok") {
        t.in_sandbox() { dir =>
            let path = str(dir.root, "/f");
            dir.put_fixture("f", "before");
            t.preserve(path) {
                dir.put_fixture("f", "after");
                dir.put_fixture("f", "before");
                t.row_return();
            };
        };
    };
}
