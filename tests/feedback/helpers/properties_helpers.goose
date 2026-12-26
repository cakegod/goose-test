fn shrink_toward_zero(n: i64) -> i64, bool {
    if n <= 0 { return 0, false; }
    return n - 1, true;
}
