set -eu
mess=$(realpath "$1")
here=$PWD
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
cd "$root"
export HOME="$root" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export GIT_AUTHOR_NAME=Test GIT_AUTHOR_EMAIL=test@example.org
export GIT_COMMITTER_NAME=Test GIT_COMMITTER_EMAIL=test@example.org
export GIT_COMMITTER_DATE='2000-01-01T00:00:00Z' GIT_AUTHOR_DATE='2000-01-01T00:00:00Z'
run() {
    expected=$1
    shift
    code=0
    "$mess" "$@" >"$root/out" 2>"$root/err" || code=$?
    if test "$code" != "$expected"; then cat "$root/out" "$root/err"; echo "expected $expected got $code for $*"; exit 1; fi
    if test "$code" != 0; then test ! -s "$root/out"; fi
}
git init -q -b main repo
cp "$here/fixtures/valid/minimal.sexp" repo/manifest.sexp
echo '/a/' >repo/.gitignore
git -C repo add .
git -C repo commit -qm base
oid=$(git -C repo rev-parse HEAD)
git -C repo branch dev
git -C repo tag light
git -C repo tag -a annotated -m release
git -C repo tag dev
git clone -q --bare repo distribution.git
run 0 init ./distribution.git
test ! -s err
test ! -e distribution/a
test -f distribution/.mess/config.sexp
test -z "$(git -C distribution status --porcelain)"
diff - out <<EOF
Initialized OS workspace.

  Directory    $root/distribution
  Manifest     manifest.sexp
  Revision     ${oid:0:7}
  Branch       main
  Projects     1

Workspace ready.
EOF
run 3 init ./distribution.git
run 4 init --ref dev ./distribution.git ambiguous
run 4 init --ref missing ./distribution.git absent
test ! -e ambiguous && test ! -e absent
for ref in light annotated "$oid"; do
    run 0 init --ref "$ref" ./distribution.git "$ref"
    grep -q '(detached)' out
    test "$(git -C "$ref" rev-parse HEAD)" = "$oid"
done
run 0 init --ref main ./repo 'space ü; echo nope'
test ! -e nope
run 2 init --ref main
run 2 init 'ext::echo nope'
run 2 init --bad
run 2 init 'https://a:password@example.org/test'
run 4 init ./missing bad
mkdir empty
run 3 init ./repo empty
ln -s empty symlink
run 3 init ./repo symlink
run 3 init ./repo distribution/sub
mv distribution moved
mkdir -p moved/a/deep
git init -q moved/a
(
 cd moved/a/deep
 echo invalid > manifest.sexp
 PATH=/missing run 0 list
 run 2 validate --manifest manifest.sexp
 mkdir .mess
 run 2 list
 run 0 validate --manifest "$here/fixtures/valid/minimal.sexp"
)
(
 cd repo
 mkdir a
 echo local >a/untracked
 echo staged >preserve
 git add preserve
 echo unstaged >>preserve
 git status --porcelain >../before
 run 0 init
 grep -q W401 ../err
 git status --porcelain | diff ../before -
 test "$(git rev-parse HEAD)" = "$oid"
 test "$(cat a/untracked)" = local
 run 3 init
)
for kind in staged deleted link submodule reserved missing malformed symlinked existing; do
 git clone -q ./distribution.git "$kind"
 (
 cd "$kind"
 case "$kind" in
 staged) mkdir a; touch a/file; git add -f a/file ;;
 deleted) mkdir a; touch a/file; git add -f a/file; git commit -qm conflict; git rm -q a/file ;;
 link) ln -s ../empty a ;;
 submodule) git update-index --add --cacheinfo 160000,"$oid",a ;;
 reserved) mkdir .mess; touch .mess/f; git add .mess; git commit -qm reserved; git rm -qr .mess ;;
 missing) rm manifest.sexp; run 4 init; exit 0 ;;
 malformed) echo broken >manifest.sexp; run 2 init; exit 0 ;;
 symlinked) rm manifest.sexp; ln -s ../repo/manifest.sexp manifest.sexp ;;
 existing) git init -q a; rm .gitignore; run 0 init; grep -q W401 ../err; grep -q W402 ../err; exit 0 ;;
 esac
 run 3 init
 test ! -e .mess
 )
done
test -z "$(find . -name '.mess-init-*')"
PATH=/missing run 4 init ./repo no-git

# Hold a real clone before dispatch to make cancellation and races deterministic.
export REAL_GIT=$(command -v git)
mkdir shim
printf '#!%s\n' "$(command -v bash)" >shim/git
cat >>shim/git <<'SCRIPT'
for arg; do
    if test "$arg" = clone; then
        echo $$ >"$HOME/ready"
        while test ! -f "$HOME/go"; do sleep .02; done
        break
    fi
done
exec "$REAL_GIT" "$@"
SCRIPT
chmod +x shim/git
start() {
    rm -f ready go
    PATH="$root/shim:$PATH" "$mess" init ./distribution.git "$1" >log 2>errors &
    pid=$!
    for ((i=0;i<500;i++)); do
        if test -s ready; then return; fi
        sleep .02
    done
    cat errors
    exit 1
}
start racing
run 5 init ./distribution.git racing
mkdir racing
echo preserved >racing/local
touch go
status=0
wait "$pid" || status=$?
test "$status" = 3
test "$(cat racing/local)" = preserved
start interrupted
child=$(cat ready)
kill -TERM "$pid"
status=0
wait "$pid" || status=$?
test "$status" = 4
if kill -0 "$child" 2>/dev/null; then exit 1; fi
test ! -e interrupted
test -z "$(find . -name '.mess-init-*' -o -name '.mess-lock-*')"
if test "$(id -u)" != 0; then
    chmod 500 empty
    run 4 init ./repo empty/denied
    chmod 700 empty
fi

git clone -q distribution.git already-ignored
(
    cd already-ignored
    printf '/.mess/\n' >>.gitignore
    cp .git/info/exclude ../exclude.before
    GIT_DIR=/no-such-dir GIT_INDEX_FILE=/missing run 0 init
    cmp ../exclude.before .git/info/exclude
    test "$(stat -c %a .mess)" = 700
    test "$(stat -c %a .mess/config.sexp)" = 600
    run 3 init
    echo 'error[E402]: workspace metadata already exists' | diff - ../err
)
git clone -q distribution.git occupied
(
    cd occupied
    mkdir a
    touch a/local
    printf '# custom' >.git/info/exclude
    run 0 init
    echo 'warning[W401]: a (a): occupied path preserved without adoption' | diff - ../err
    printf '# custom\n/.mess/\n' | diff - .git/info/exclude
)
git clone -q distribution.git nested
cp "$here/fixtures/valid/nested-projects.sexp" nested/manifest.sexp
(cd nested && run 0 init)
git clone -q distribution.git unsupported
cp "$here/fixtures/invalid/unsupported-format.sexp" unsupported/manifest.sexp
(cd unsupported && run 2 init)
(cd distribution.git && run 3 init)
git -C unsupported worktree add -q --detach ../linked
(cd linked && run 3 init)
