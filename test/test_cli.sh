set -eu
mess=$1
run() {
    expected=$1
    shift
    status=0
    PATH=/no-git "$mess" "$@" >out 2>err || status=$?
    test "$status" = "$expected"
    if test "$status" = 0; then test ! -s err; else test ! -s out; fi
}
cp fixtures/valid/minimal.sexp manifest.sexp
run 0 validate
echo 'Manifest valid. 1 project.' | diff - out
run 0 list
diff - out <<'EOF'
Workspace: OS
Format:    1

PROJECT  PATH  REVISION
a        a     branch:main

1 project
EOF
cmp manifest.sexp fixtures/valid/minimal.sexp
run 0 validate --manifest ../examples/manifest.sexp
echo 'Manifest valid. 3 projects.' | diff - out
run 0 list --manifest ../examples/manifest.sexp
diff - out <<'EOF'
Workspace: SaeOS
Format:    1

PROJECT   PATH                    REVISION
system    src                     branch:main
ratconf   src/tools/ratconf       tag:v0.1.0
libsaeos  src/userspace/libsaeos  branch:main

3 projects
EOF
run 2 validate --manifest fixtures/invalid/unterminated-string.sexp
diff - err <<'EOF'
error[E005]: unterminated string
  --> fixtures/invalid/unterminated-string.sexp:1:12
   1 | (workspace "oops
     |            ^
EOF
run 4 list --manifest missing.sexp
grep -q '^error\[E300\]' err
run 2 list --manifest
grep -q '^Usage:' err
run 2 invalid
run 0
run 0 --help
run 0 list --help
run 0 validate --help
run 0 --version
echo 'mess 0.2.0' | diff - out
test ! -e .mess
