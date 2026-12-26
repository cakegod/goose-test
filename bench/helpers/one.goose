import process from "../../process";
fn one<T>(t: T&) { let _, _, _ = t.command(["/bin/sleep", "0.25"], ProcessOptions {}); }
