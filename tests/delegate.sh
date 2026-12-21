#!/bin/sh
# delegate with fake agents: a task reaches its agent, and a stopped run leaves no key file and no worker.
set -eu
delegate=$(cd "$(dirname "$0")/.." && pwd)/skills/orchestrator/scripts/delegate
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/work" "$tmp/home"
fail() {
    echo "FAIL: $1" >&2
    exit 1
}

cat >"$tmp/bin/claude" <<'EOF'
#!/bin/sh
[ "$1" != --version ] || exit 0
echo $$ >"$FAKE/pid"
cat >"$FAKE/stdin"
[ -z "${FAKE_SLEEP:-}" ] || exec sleep "$FAKE_SLEEP"
echo '{"type":"result","result":"done"}'
exit 7
EOF
# Like the real parser: only what follows -- is the prompt.
cat >"$tmp/bin/cursor-agent" <<'EOF'
#!/bin/sh
while [ "$1" != -- ]; do shift; done
echo "prompt=$2"
[ "$2" != 'use it up' ] || { echo 'Error: monthly quota exceeded, resets on the 1st' >&2; exit 1; }
[ "$2" != wait ] || exec sleep 30
EOF
chmod +x "$tmp/bin/claude" "$tmp/bin/cursor-agent"
export FAKE="$tmp" HOME="$tmp/home" DELEGATE_STATE="$tmp/state" PATH="$tmp/bin:$PATH"
export ANTHROPIC_DELEGATE_API_KEY=not-a-real-key
unset DELEGATE_PANES DELEGATE_LOGIN

rc=0
echo hello | "$delegate" claude "$tmp/work" >/dev/null || rc=$?
[ "$rc" = 7 ] || fail "exit code $rc, not the agent's 7"
[ "$(cat "$tmp/stdin")" = hello ] || fail 'the task did not reach the agent'

echo '- a list item first' | "$delegate" cursor "$tmp/work" | grep -q '^prompt=- a list item first$' || fail 'a task that starts with a dash'

# Without the real agents of this machine, whose --version can take seconds.
list() { PATH="$tmp/bin:/usr/bin:/bin" "$delegate" list; }
echo 'use it up' | "$delegate" cursor "$tmp/work" big/model >/dev/null 2>&1 || :
list | grep -q 'limit hit .*, model big/model: .*monthly quota exceeded' || fail 'list does not show a used-up quota'
echo hello | "$delegate" cursor "$tmp/work" >/dev/null
list | grep -q 'limit hit' || fail 'another model cleared the limit'
echo hello | "$delegate" cursor "$tmp/work" big/model >/dev/null
! list | grep -q 'limit hit' || fail 'a run that succeeded left the limit'

echo wait | DELEGATE_TIMEOUT=1 "$delegate" cursor "$tmp/work" 2>&1 | grep -q 'stopped after 1 s: DELEGATE_TIMEOUT' || fail 'a timeout does not name DELEGATE_TIMEOUT'

rm "$tmp/pid"
echo hello >"$tmp/task"
FAKE_SLEEP=60 "$delegate" claude "$tmp/work" <"$tmp/task" >/dev/null &
run=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do [ -s "$tmp/pid" ] || sleep 0.5; done
kill "$run"
rc=0
wait "$run" || rc=$?
[ "$rc" = 143 ] || fail "a stopped run ends with $rc"
sleep 1
! kill -0 "$(cat "$tmp/pid")" 2>/dev/null || fail 'the worker outlived a stopped run'
for f in "$tmp"/state/*.key; do [ ! -e "$f" ] || fail 'a stopped run left its key file'; done
echo ok
