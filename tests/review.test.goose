import testing from "../testing";
import std;
import os;
import name from "./helpers";
struct Result { n: i64 }
fn collision(t: Test&) { let r = Result { 1 }; t.equal(name(r.n), 1); }
fn double(t: Test&) { t.it("same") { t.check(true); }; t.it("other") { t.check(true); }; }
fn mixed(t: Test&) { t.it("a") { t.check(false, "oops"); }; t.omit(Omit.Skip, "later"); }
fn partial(t: Test&) { t.it("a") { t.check(true); }; t.check(false, "parent"); }
fn report(t: Test&) { t.check(false, "雪\x01\x80\xc2\x80\xed\xa0\x80\xef\xbf\xbf\xf4\x90\x80\x80\xef\xbf\xbd\xe2\x82"); }
fn abort_again(t: Test&) { abort("bad\xff"); }
fn later(t: Test&) { t.check(true); }
