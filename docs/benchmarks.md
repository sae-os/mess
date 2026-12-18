# Local performance baselines

Run inside the Nix shell with `make bench` (10 projects),
`make bench PROJECTS=100`, `make bench PROJECTS=1000` or `make bench-all`.
The full matrix is intentionally expensive. Each size uses 18 fresh
workspaces across two layouts, three preparation limits and three repetitions.
The 1,000-project profile alone creates 18,000 independent Git clones.
Benchmarks run locally only. GitHub Actions never invokes these targets.

Raw JSON lines and min, median, max summaries are written under
`_build/benchmarks/`. The benchmark uses two tiny commits from one local
upload-pack fixture, addressed by distinct project URLs. The nested layout
pairs each parent with one ignored child. Cold samples start in a freshly
initialized distribution. Repeat, offline and selective sync reuse those
checkouts. Status measures clean, JSON and one modified checkout.
Only sync varies the number of workers.

## Reading the numbers

These are exploratory x86-64 Linux measurements on a shared development
machine, with temporary storage under /tmp, Git 2.56.1 and Python 3.14.10.
Background test work and a shell counter around Git affect timing.
The short runs began before the reporting fixes landed. This is a workload
baseline, not a controlled comparison of two builds.

Wall times show the median and range of three samples for 10 and 100.
Other columns show medians. The 1,000-project run uses one flat,
single-worker sample per operation to limit runtime. No range or worker
speedup is inferred for that size.

CPU is user plus system time from Linux wait4. Peak RSS is the reported
high-water mark, not the sum of concurrent worker memory. Disk usage
is allocated space under the distribution after the operation. Git counts
wrapper invocations, including upload-pack. Transport counts simulated
remote requests. No public network is involved.

At 100 nested projects, the median cold sync improved from 38.9 seconds
at one worker to 29.6 seconds at four. Eight workers gave no further
improvement in this sample. Clean status launched 902 Git processes.
Profile subprocess overhead and serial publication before choosing
optimizations.

For one flat workspace of 1,000 projects, full repeat sync made 10,007
Git calls in 68.3 seconds. Selecting one project used 17 calls in 0.18
seconds. Neither contacted the transport. This makes selective sync useful
for testing a small change. It does not verify the other projects.

## 10 projects

| Layout | Workers | Operation | Wall s | CPU s | Peak MiB | Disk MiB | Git | Transport |
| --- | ---: | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| flat | 1 | clean | 0.659 (0.613–0.681) | 0.657 | 19.7 | 1.4 | 92 | 0 |
| flat | 1 | dirty | 0.629 (0.566–0.643) | 0.629 | 19.7 | 1.4 | 92 | 0 |
| flat | 1 | initial | 3.911 (3.812–3.940) | 3.922 | 19.7 | 1.4 | 509 | 10 |
| flat | 1 | json | 0.635 (0.580–0.650) | 0.636 | 19.7 | 1.4 | 92 | 0 |
| flat | 1 | locked | 0.004 (0.003–0.005) | 0.004 | 19.7 | 0.1 | 0 | 0 |
| flat | 1 | offline | 0.765 (0.748–0.785) | 0.760 | 19.7 | 1.4 | 107 | 0 |
| flat | 1 | repeat | 0.741 (0.709–0.764) | 0.742 | 19.7 | 1.4 | 107 | 0 |
| flat | 1 | select | 0.112 (0.112–0.118) | 0.112 | 19.7 | 1.4 | 17 | 0 |
| flat | 1 | unchanged | 0.229 (0.222–0.231) | 0.228 | 19.7 | 0.1 | 10 | 10 |
| flat | 1 | update | 0.228 (0.218–0.238) | 0.225 | 19.7 | 0.1 | 10 | 10 |
| flat | 1 | validate | 0.003 (0.003–0.003) | 0.002 | 19.7 | 0.1 | 0 | 0 |
| flat | 4 | initial | 2.672 (2.551–2.690) | 3.824 | 19.7 | 1.4 | 509 | 10 |
| flat | 4 | offline | 0.746 (0.664–0.757) | 0.741 | 19.7 | 1.4 | 107 | 0 |
| flat | 4 | repeat | 0.731 (0.625–0.733) | 0.725 | 19.7 | 1.4 | 107 | 0 |
| flat | 4 | select | 0.111 (0.106–0.123) | 0.110 | 19.7 | 1.4 | 17 | 0 |
| flat | 8 | initial | 1.916 (1.912–1.958) | 2.997 | 19.7 | 1.4 | 509 | 10 |
| flat | 8 | offline | 0.565 (0.553–0.589) | 0.566 | 19.7 | 1.4 | 107 | 0 |
| flat | 8 | repeat | 0.573 (0.558–0.575) | 0.570 | 19.7 | 1.4 | 107 | 0 |
| flat | 8 | select | 0.091 (0.087–0.094) | 0.089 | 19.7 | 1.4 | 17 | 0 |
| nested | 1 | clean | 0.488 (0.488–0.513) | 0.490 | 19.7 | 1.4 | 92 | 0 |
| nested | 1 | dirty | 0.495 (0.485–0.496) | 0.495 | 19.7 | 1.4 | 92 | 0 |
| nested | 1 | initial | 3.675 (3.530–3.693) | 3.684 | 19.7 | 1.4 | 609 | 10 |
| nested | 1 | json | 0.492 (0.488–0.501) | 0.492 | 19.7 | 1.4 | 92 | 0 |
| nested | 1 | locked | 0.002 (0.002–0.002) | 0.002 | 19.7 | 0.1 | 0 | 0 |
| nested | 1 | offline | 0.643 (0.626–0.665) | 0.642 | 19.7 | 1.4 | 117 | 0 |
| nested | 1 | repeat | 0.652 (0.646–0.666) | 0.649 | 19.7 | 1.4 | 117 | 0 |
| nested | 1 | select | 0.152 (0.151–0.161) | 0.153 | 19.7 | 1.4 | 29 | 0 |
| nested | 1 | unchanged | 0.174 (0.171–0.184) | 0.173 | 19.7 | 0.1 | 10 | 10 |
| nested | 1 | update | 0.177 (0.176–0.179) | 0.176 | 19.7 | 0.1 | 10 | 10 |
| nested | 1 | validate | 0.002 (0.002–0.002) | 0.002 | 19.7 | 0.1 | 0 | 0 |
| nested | 4 | initial | 2.608 (2.581–2.640) | 3.507 | 19.7 | 1.4 | 609 | 10 |
| nested | 4 | offline | 0.614 (0.605–0.616) | 0.612 | 19.7 | 1.4 | 117 | 0 |
| nested | 4 | repeat | 0.609 (0.607–0.635) | 0.611 | 19.7 | 1.4 | 117 | 0 |
| nested | 4 | select | 0.154 (0.145–0.158) | 0.153 | 19.7 | 1.4 | 29 | 0 |
| nested | 8 | initial | 2.434 (2.426–2.511) | 3.578 | 19.7 | 1.4 | 609 | 10 |
| nested | 8 | offline | 0.607 (0.606–0.610) | 0.609 | 19.7 | 1.4 | 117 | 0 |
| nested | 8 | repeat | 0.611 (0.611–0.635) | 0.614 | 19.7 | 1.4 | 117 | 0 |
| nested | 8 | select | 0.150 (0.146–0.155) | 0.149 | 19.7 | 1.4 | 29 | 0 |

## 100 projects

| Layout | Workers | Operation | Wall s | CPU s | Peak MiB | Disk MiB | Git | Transport |
| --- | ---: | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| flat | 1 | clean | 5.317 (4.894–6.579) | 5.334 | 19.6 | 13.1 | 902 | 0 |
| flat | 1 | dirty | 5.942 (5.356–6.441) | 5.936 | 19.6 | 13.1 | 902 | 0 |
| flat | 1 | initial | 37.552 (30.392–37.604) | 37.773 | 19.6 | 13.1 | 5009 | 100 |
| flat | 1 | json | 5.735 (4.799–6.236) | 5.728 | 19.6 | 13.1 | 902 | 0 |
| flat | 1 | locked | 0.005 (0.004–0.005) | 0.004 | 19.6 | 0.1 | 0 | 0 |
| flat | 1 | offline | 5.556 (5.450–7.137) | 5.573 | 19.6 | 13.1 | 1007 | 0 |
| flat | 1 | repeat | 5.528 (5.389–7.191) | 5.523 | 19.6 | 13.1 | 1007 | 0 |
| flat | 1 | select | 0.099 (0.098–0.161) | 0.098 | 19.6 | 13.1 | 17 | 0 |
| flat | 1 | unchanged | 2.117 (1.774–2.371) | 2.114 | 19.6 | 0.1 | 100 | 100 |
| flat | 1 | update | 2.195 (1.785–2.390) | 2.189 | 19.6 | 0.1 | 100 | 100 |
| flat | 1 | validate | 0.003 (0.003–0.004) | 0.003 | 19.6 | 0.1 | 0 | 0 |
| flat | 4 | initial | 24.075 (22.478–25.036) | 34.172 | 19.6 | 13.1 | 5009 | 100 |
| flat | 4 | offline | 7.187 (6.290–7.315) | 7.159 | 19.6 | 13.1 | 1007 | 0 |
| flat | 4 | repeat | 6.841 (6.583–7.061) | 6.835 | 19.6 | 13.1 | 1007 | 0 |
| flat | 4 | select | 0.127 (0.126–0.127) | 0.126 | 19.6 | 13.1 | 17 | 0 |
| flat | 8 | initial | 21.613 (21.222–22.083) | 33.858 | 19.6 | 13.1 | 5009 | 100 |
| flat | 8 | offline | 7.097 (5.570–7.101) | 7.070 | 19.6 | 13.1 | 1007 | 0 |
| flat | 8 | repeat | 6.259 (5.445–7.106) | 6.072 | 19.6 | 13.1 | 1007 | 0 |
| flat | 8 | select | 0.116 (0.102–0.128) | 0.116 | 19.6 | 13.1 | 17 | 0 |
| nested | 1 | clean | 5.016 (4.989–5.231) | 5.024 | 19.6 | 13.1 | 902 | 0 |
| nested | 1 | dirty | 5.065 (5.061–6.432) | 5.075 | 19.6 | 13.1 | 902 | 0 |
| nested | 1 | initial | 38.855 (36.629–43.732) | 38.793 | 19.6 | 13.1 | 6009 | 100 |
| nested | 1 | json | 5.144 (4.976–5.250) | 5.152 | 19.6 | 13.1 | 902 | 0 |
| nested | 1 | locked | 0.005 (0.005–0.005) | 0.004 | 19.6 | 0.2 | 0 | 0 |
| nested | 1 | offline | 6.169 (6.058–6.765) | 6.173 | 19.6 | 13.1 | 1107 | 0 |
| nested | 1 | repeat | 6.372 (6.180–7.214) | 6.352 | 19.6 | 13.1 | 1107 | 0 |
| nested | 1 | select | 0.161 (0.161–0.165) | 0.161 | 19.6 | 13.1 | 29 | 0 |
| nested | 1 | unchanged | 1.854 (1.804–2.301) | 1.848 | 19.6 | 0.2 | 100 | 100 |
| nested | 1 | update | 1.865 (1.830–2.338) | 1.850 | 19.6 | 0.2 | 100 | 100 |
| nested | 1 | validate | 0.003 (0.003–0.003) | 0.002 | 19.6 | 0.1 | 0 | 0 |
| nested | 4 | initial | 29.609 (27.611–33.519) | 38.961 | 19.6 | 13.1 | 6009 | 100 |
| nested | 4 | offline | 6.915 (6.837–7.075) | 6.921 | 19.6 | 13.1 | 1107 | 0 |
| nested | 4 | repeat | 7.438 (6.922–8.350) | 7.434 | 19.6 | 13.1 | 1107 | 0 |
| nested | 4 | select | 0.189 (0.179–0.190) | 0.188 | 19.6 | 13.1 | 29 | 0 |
| nested | 8 | initial | 29.881 (27.587–30.944) | 41.162 | 19.6 | 13.1 | 6009 | 100 |
| nested | 8 | offline | 7.879 (6.932–8.518) | 7.871 | 19.6 | 13.1 | 1107 | 0 |
| nested | 8 | repeat | 7.854 (6.907–8.652) | 7.856 | 19.6 | 13.1 | 1107 | 0 |
| nested | 8 | select | 0.207 (0.183–0.242) | 0.206 | 19.6 | 13.1 | 29 | 0 |

## 1,000 projects

| Layout | Workers | Operation | Wall s | CPU s | Peak MiB | Disk MiB | Git | Transport |
| --- | ---: | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| flat | 1 | clean | 66.958 | 66.955 | 20.1 | 129.5 | 9002 | 0 |
| flat | 1 | dirty | 75.492 | 75.377 | 20.1 | 129.5 | 9002 | 0 |
| flat | 1 | initial | 387.350 | 388.754 | 20.1 | 129.5 | 50009 | 1000 |
| flat | 1 | json | 69.898 | 69.844 | 20.1 | 129.5 | 9002 | 0 |
| flat | 1 | locked | 0.032 | 0.032 | 20.1 | 0.4 | 0 | 0 |
| flat | 1 | offline | 74.994 | 74.710 | 20.1 | 129.5 | 10007 | 0 |
| flat | 1 | repeat | 68.265 | 67.879 | 20.1 | 129.5 | 10007 | 0 |
| flat | 1 | select | 0.180 | 0.179 | 20.1 | 129.5 | 17 | 0 |
| flat | 1 | unchanged | 22.640 | 22.576 | 20.1 | 0.4 | 1000 | 1000 |
| flat | 1 | update | 24.703 | 24.618 | 20.1 | 0.4 | 1000 | 1000 |
| flat | 1 | validate | 0.017 | 0.016 | 20.1 | 0.2 | 0 | 0 |
