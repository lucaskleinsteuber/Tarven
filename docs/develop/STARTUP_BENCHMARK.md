# Measuring how fast the Mac app opens

The Mac app can report when each step of opening it happens: the app starting, the server
answering, the profile's PIN being accepted, Home's data arriving, Home and its hero picture
being drawn. Nothing is recorded unless `TARVEN_STARTUP_TRACE=1` is set; then each step is
written once to standard error as `TARVEN_STARTUP <ms since the process started> <step>`
(`clients/macos/Tarven/StartupTrace.swift`).

`scripts/test/benchmark-mac-startup.sh` opens a **Tarven Test** build (built with
`TARVEN_TEST_EDITION=1`, its own data, Keychain and pairing) several times and prints the median,
fastest and slowest time of each step, and each step's time after the PIN:

```bash
TARVEN_BENCH_PIN=<the test profile's PIN> zsh scripts/test/benchmark-mac-startup.sh 8
```

Only the Test edition reads the benchmark variables (`StartupBenchmark.swift`):

- `TARVEN_BENCH_PAIR_URL` and `TARVEN_BENCH_PAIR_CODE` pair it once with a test server.
- `TARVEN_BENCH_PIN` opens the owner's profile with that PIN as soon as the profiles are shown.
- `TARVEN_BENCH_QUIT=1` quits two seconds after the library has loaded (the script sets it).

Measure against a test server with an invented library of realistic size, never a personal one,
and over the network the app normally uses: a server on the same Mac hides every request's real
cost. The results stay in `Local/Test Results/startup-<run-id>/`.
