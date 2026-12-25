import testing from "../testing";
import process from "../process";
import std;
import os;
fn test_arguments(t: Test&) {
    let dir = t.temp_dir();
    t.check(!file_exists(str(dir, "/done")));
    let code, out, err = t.command(["/bin/sh", "-c", "printf '%s|%s|%s' \"$1\" \"$2\" \"$LANG\"; cat; echo bad >&2; touch done; exit 7", "test", "", "$(false) 雪"], ProcessOptions { input: "!", cwd: dir, environment: ["LANG=changed"], clear_environment: true }, Exit.Raw);
    t.equal(code, 7); t.equal(out, "|$(false) 雪|changed!"); t.equal(err, "bad\n");
    t.check(file_exists(str(dir, "/done")));
}
fn test_limits(t: Test&) {
    let timeout, _, _ = t.command(["sleep", "2"], ProcessOptions { timeout_ms: 30 }, Exit.Raw);
    t.equal(timeout, -2);
    let large, _, _ = t.command(["yes"], ProcessOptions { limit: 256 }, Exit.Raw);
    t.equal(large, -3);
}
fn test_streams(t: Test&) {
    let code, out, err = t.command(["/bin/sh", "-c", "head -c 131072 /dev/zero >&2 & head -c 131072 /dev/zero; wait"], ProcessOptions { timeout_ms: 5000, limit: 131072 }, Exit.Raw);
    t.equal(code, 0); t.equal(out.len, 131072); t.equal(err.len, 131072);
    let signal, _, _ = t.command(["/bin/sh", "-c", "kill -TERM $$"], ProcessOptions {}, Exit.Raw);
    t.equal(signal, -143);
    let late, _, _ = t.command(["/bin/sh", "-c", "exec 1>&- 2>&-; sleep 2"], ProcessOptions { timeout_ms: 30 }, Exit.Raw);
    t.equal(late, -2);
}
fn test_exit_status(t: Test&) {
    let code, out, err = t.command(["/bin/sh", "-c", "kill -TERM $$"], ProcessOptions {}, Exit.Raw);
    t.equal(code, -143); t.equal(out.len, 0); t.equal(err.len, 0);
    let _, normal, normal_err = t.command(["/bin/sh", "-c", "exit 143"], ProcessOptions {}, Exit.Code { 143 });
    t.equal(normal.len, 0); t.equal(normal_err.len, 0);
}
fn test_large_input(t: Test&) {
    var input: u8[>..] = [];
    for i in 262144 { input.push((i % 251) as u8); }
    let data = input[..];
    let code, out, err = t.command(["/bin/cat"], ProcessOptions { input: data, limit: 300000, timeout_ms: 5000 }, Exit.Raw);
    t.equal(code, 0); t.equal(out.len, data.len); t.bytes_equal(out, data); t.equal(err.len, 0);
}
fn test_options(t: Test&) {
    let tmp = t.temp_dir("", Scratch.Fresh);
    let second = t.temp_dir("", Scratch.Fresh);
    t.check(tmp != second);
    t.fixture("inputs/one.txt", "hello", Scratch.At { tmp });
    let code, out, err = t.command(["/bin/cat", "inputs/one.txt"], ProcessOptions { cwd: tmp, limit: 5 }, Exit.Raw);
    t.equal(code, 0); t.equal(out, "hello"); t.equal(err.len, 0);
    let _, back, empty = t.command(["/bin/cat"], ProcessOptions { input: "bytes\0more", timeout_ms: 500 });
    t.equal(back, "bytes\0more"); t.equal(empty.len, 0);
}
