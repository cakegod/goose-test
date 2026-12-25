import testing from "../../testing";
fn root(ctx: Test&) { let _ = ctx.temp_dir("", Scratch.Fresh); }
fn test_bad(t: Test&) { root(t); }
