import .control;
fn generated<Body>(t, n: i64, site: Site = Site { src_file(), src_line() }) {
    if t.has_generator || t.seen > 0 { t.gt_fail_raw("use one generated property per test function", site.file, site.line); }
    t.has_generator = true;
    if t.row_filter.len > 0 { t.gt_fail_raw("use --case for generated properties", site.file, site.line); }
    if n <= 0 { t.check(false, "empty parameter range", site); }
    if t.iteration >= 0 { t.check(false, "nested case ranges are ambiguous", site); }
    if t.selected >= 0 {
        if t.selected >= n { return; }
        if t.retry_rows && !t.retries.remove(generated_label(t.seed, t.selected)) { return; }
        t.iteration = t.selected; t.checks++;
        let before = t.assertions;
        if t.timed { t.case_start = clock_ns(); }
        t.in_generated = true;
        var state = property_rng(t.seed, t.selected); Body(t.selected, state);
        require_iteration_assertion(t, before);
        t.in_generated = false;
        t.iteration = -1;
        t.verified.push(RetryCase { t.seed, t.selected });
        return;
    }
    if t.retry.len > 0 {
        if t.prior.len == 0 { return; }
        for retry in t.prior {
            if retry.index >= n { continue; }
            if !t.retries.remove(generated_label(retry.seed, retry.index)) { continue; }
            let previous = t.seed; t.seed = retry.seed;
            t.iteration = retry.index; t.checks++;
            let before = t.assertions;
            if t.timed { t.case_start = clock_ns(); }
            t.in_generated = true;
            var state = property_rng(t.seed, retry.index); Body(retry.index, state);
            require_iteration_assertion(t, before);
            t.in_generated = false;
            t.iteration = -1;
            t.seed = previous;
            t.verified.push(RetryCase { retry.seed, retry.index });
        }
        return;
    }
    t.in_generated = true;
    for i in n {
        t.iteration = i; t.checks++;
        let before = t.assertions;
        if t.timed { t.case_start = clock_ns(); }
        var state = property_rng(t.seed, i); Body(i, state);
        require_iteration_assertion(t, before);
        t.iteration = -1;
    }
    t.in_generated = false;
    for retry in t.prior {
        if retry.seed == t.seed && retry.index >= 0 && retry.index < n { t.verified.push(RetryCase { retry.seed, retry.index }); }
    }
}
fn property_rng(seed: i64, index: i64) -> rng {
    return rng { s: ((seed as u64) * 11400714819323198485) ^ (index as u64) ^ (0x1e3779b97f4a7c15) };
}
fn random_inclusive(r: rng&, low: i64, high: i64) -> i64 {
    let span = (high as u64) - (low as u64) + 1;
    if span == 0 { return rand_u64(r) as i64; }
    return ((low as u64) + rand_u64(r) % span) as i64;
}
// A deterministic two-variable property. Failures report both values via
// context and retain the seed/case label for --failed replay.
fn property_int_pair<Body>(t, n: i64, a_low: i64, a_high: i64, b_low: i64, b_high: i64, site: Site = Site { src_file(), src_line() }) {
    if a_low > a_high || b_low > b_high { t.gt_fail_raw("expected valid property ranges", site.file, site.line); }
    t.generated(n, site) { _, r =>
        let a = random_inclusive(r, a_low, a_high);
        let b = random_inclusive(r, b_low, b_high);
        t.context("a", a) { t.context("b", b) { Body(a, b); }; };
    };
}
// Deterministic structured byte-string generator for parser/format tests.
// Alphabet bytes are chosen uniformly; length is in 0..max_len.
fn property_bytes<Body>(t, n: i64, alphabet: u8[:], max_len: i64, site: Site = Site { src_file(), src_line() }) {
    if alphabet.len == 0 { t.gt_fail_raw("expected nonempty alphabet", site.file, site.line); }
    if max_len < 0 { t.gt_fail_raw("expected nonnegative max length", site.file, site.line); }
    t.generated(n, site) { _, r =>
        let length = (rand_u64(r) % ((max_len as u64) + 1)) as i64;
        var out: u8[>..] = [];
        for i in length {
            out.push(alphabet[(rand_u64(r) % (alphabet.len as u64)) as i64]);
        }
        Body(out);
    };
}
