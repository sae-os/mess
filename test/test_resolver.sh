set -eu
export HOME=$(mktemp -d)
trap 'rm -rf "$HOME"' EXIT
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null XDG_CONFIG_HOME="$HOME"
git init -q -b main "$HOME/src"
git -C "$HOME/src" config user.email test@example.org
git -C "$HOME/src" config user.name Test
git -C "$HOME/src" config commit.gpgSign false
git -C "$HOME/src" config tag.gpgSign false
echo test >"$HOME/src/file"
git -C "$HOME/src" add file
git -C "$HOME/src" commit -qm one
export FIRST=$(git -C "$HOME/src" rev-parse HEAD)
git -C "$HOME/src" tag light
git -C "$HOME/src" tag -am tag annotated
export TAG=$(git -C "$HOME/src" rev-parse annotated)
git -C "$HOME/src" tag -am nested nested annotated
git -C "$HOME/src" tag tree HEAD^{tree}
git -C "$HOME/src" tag blob HEAD:file
git -C "$HOME/src" commit --allow-empty -qm two
git -C "$HOME/src" branch light
export SECOND=$(git -C "$HOME/src" rev-parse HEAD)
git clone -q --bare "$HOME/src" "$HOME/remote.git"
echo 'exec git upload-pack "$HOME/remote.git"' >"$HOME/ssh"
export GIT_SSH_COMMAND='bash "$HOME/ssh"'
"./$1"
