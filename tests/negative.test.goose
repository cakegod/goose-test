import testing from "../testing";
import std;
import inner from "./helpers";
fn wrong(t: Test&) { defer print("teardown"); inner(t); }
fn abort(t: Test&) { abort("contained"); }
fn after(t: Test&) { t.check(true); }
fn skip(t: Test&) { t.omit(Omit.Skip, "by design & <optional>"); }
fn second_abort(t: Test&) { abort("second fault"); }
fn last(t: Test&) { t.equal(7, 7); }
