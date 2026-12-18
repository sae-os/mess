# Workspace performance and worker limits

Use `mess status -j 1` to inspect serially or `mess status --jobs 8` to
limit concurrent inspection to eight workers. Status uses the CPU count
recommended by OCaml, capped at eight. Sync defaults to four workers for
inspection, preparation and read-only preflight. Publication, recovery and
metadata writes stay in the coordinator. Update defaults to serial resolution.
Use `mess update -j 4 --dry-run` to opt into concurrent network operations.

All three commands accept one decimal worker limit between 1 and 64.
Workers use noninteractive Git. Configure credentials ahead of time or use
one worker for interactive authentication. Tasks are bounded by the number
of selected projects or distinct remotes. Results return in input order.
There is no persistent cache.

## Local comparison

Build the baseline from commit `7f99243` in a separate clone using the pinned
development shell and `dune build bin/main.exe`. In the optimized clone run

```sh
export BASELINE=/absolute/path/to/baseline/_build/default/bin/main.exe
make bench-compare PROJECTS=10
make bench-compare PROJECTS=100
make bench-quick PROJECTS=1000
```

Both commands write under `_build/benchmarks/`. Compare runs three pairs in
alternating order. Quick runs one optimized sample. Each sample creates
a new flat distribution backed by local Git upload-pack. Update uses one
worker, sync four and status the build's default. Status therefore measures
both inspection and concurrency improvements together. Select inspects one
project. Dirty changes one tracked file. No measurements run in CI.

The JSON lines record wall and CPU seconds, peak RSS, transport count and
per-operation Git call counts and elapsed seconds. Concurrent durations
overlap. The publication tail starts at the first Git call observed with a
pending marker. It includes repeated input checks and serialized checkout
work. The remaining initial time includes planning, preparation and preflight.
A separate state codec exercise measures encoding and decoding progressively
larger ownership lists without Git or disk synchronization.

## Measurements

The 10- and 100-project results are medians on the same Linux host with
the same toolchain. The 1,000-project row uses the [previous single
sample](benchmarks.md) and a single optimized sample. Different profiling
wrappers and host load affect timings. These fixtures measure small
repositories and exclude real network latency. The optimized binary came
from `62ec12b`, before the cancellation fix and additional regression tests.

| Projects | Scenario | Previous s | New s | Speedup | Git calls | Reduction |
| ---: | --- | ---: | ---: | ---: | ---: | ---: |
| 10 | initial | 2.621 | 1.140 | 2.30× | 509 → 257 | 49.5% |
| 10 | repeat | 0.735 | 0.114 | 6.45× | 107 → 45 | 57.9% |
| 10 | offline | 0.715 | 0.113 | 6.31× | 107 → 45 | 57.9% |
| 10 | select | 0.122 | 0.059 | 2.05× | 17 → 9 | 47.1% |
| 10 | clean | 0.639 | 0.069 | 9.25× | 92 → 42 | 54.3% |
| 10 | dirty | 0.622 | 0.071 | 8.74× | 92 → 42 | 54.3% |
| 10 | update | 0.235 | 0.238 | 0.99× | 10 → 10 | 0.0% |
| 100 | initial | 24.315 | 9.920 | 2.45× | 5009 → 2507 | 50.0% |
| 100 | repeat | 6.996 | 0.721 | 9.70× | 1007 → 405 | 59.8% |
| 100 | offline | 7.067 | 0.648 | 10.91× | 1007 → 405 | 59.8% |
| 100 | select | 0.119 | 0.059 | 2.01× | 17 → 9 | 47.1% |
| 100 | clean | 6.408 | 0.327 | 19.61× | 902 → 402 | 55.4% |
| 100 | dirty | 6.460 | 0.320 | 20.17× | 902 → 402 | 55.4% |
| 100 | update | 2.207 | 2.162 | 1.02× | 100 → 100 | 0.0% |

### Historical comparison at 1,000 projects

| Projects | Scenario | Previous s | New s | Speedup | Git calls | Reduction |
| ---: | --- | ---: | ---: | ---: | ---: | ---: |
| 1000 | initial | 387.350 | 119.556 | 3.24× | 50009 → 25007 | 50.0% |
| 1000 | repeat | 68.265 | 6.450 | 10.58× | 10007 → 4005 | 60.0% |
| 1000 | offline | 74.994 | 6.310 | 11.88× | 10007 → 4005 | 60.0% |
| 1000 | select | 0.180 | 0.113 | 1.59× | 17 → 9 | 47.1% |
| 1000 | clean | 66.958 | 3.207 | 20.88× | 9002 → 4002 | 55.5% |
| 1000 | dirty | 75.492 | 3.187 | 23.69× | 9002 → 4002 | 55.5% |
| 1000 | update | 24.703 | 22.546 | 1.10× | 1000 → 1000 | 0.0% |

## Interpretation

A separate three-pair clean status comparison forced the optimized build to
one worker against the serial baseline on the same checkouts. Median times
went from 0.649 to 0.295 seconds at ten projects and 6.298 to 2.897 at
100. Parallel inspection accounted for much of the additional wall-time
improvement at the default settings.

The flat fixtures meet the timing goals of one second for 100-project
status and 10, 15 and 180 seconds for status, repeat and cold sync at 1,000.
Clean status uses four Git calls per project plus two distribution calls.
Repeat sync uses four per project plus five distribution calls for these
fixtures. Deviation checks and nested projects can require more calls.
Serial update made the same number of remote requests as before. At ten
projects the median increased by three milliseconds. These measurements
do not predict speedups for network-bound update.

Of the 119.56 seconds for 1,000 initial checkouts, about 91.49 elapsed after
the first observed pending marker. The remaining 28.07 included preparation.
In a separate CPU exercise, growing the ownership list from one to 1,000
records processed 104,872,664 bytes and took 0.63 seconds to encode and
5.61 seconds to decode once per publication. Each published snapshot is
still checked against the validated bytes. Skipping durability checks to
reduce the publication time would weaken recovery guarantees.

Keep the Git CLI backend. These measurements justify profiling serial
publication on a real distribution before adding another Git implementation.
The results cover flat local fixtures on one machine. They do not establish
performance on a network filesystem or with large project histories.
