import testing from "../../../testing";
import process from "../../../process";
fn fixtures<T>(t: T&) {
    let root = t.temp_dir("", Scratch.Fresh);
    let path = t.fixture("value", "data", Scratch.At { root });
    t.check(is_dir(root));
    t.check(file_exists(path));
    let _, out, err = t.command(["/bin/true"]);
    t.equal(out.len, 0);
    let _, value, _ = t.command(["/bin/echo", "ok"], ProcessOptions {}, Exit.Code { 0 }, "echo");
    t.equal(value, "ok\n");
}
