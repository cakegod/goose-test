import testing from "../../testing";
import process from "../../process";
// B1: suite basename matches the imported package name; the wrapper must keep
// both the suite and the package importable.
fn package_basename_collision(t: Test&) {
    let _, _, _ = t.command(["/bin/true"], ProcessOptions {});
}
