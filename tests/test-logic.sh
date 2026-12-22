#!/usr/bin/env bash
# The extension's logic: the pure helpers in actions.js (run with plain node) and source-level
# checks of extension.js (it imports Shell modules, so it cannot run outside the Shell).
. "$(dirname "$0")/lib.sh"
command -v node >/dev/null || { echo "SKIP: node missing"; exit 0; }
command -v jq >/dev/null || { echo "SKIP: jq missing"; exit 0; }
ext="$root/$uuid"

mkdir "$tmp/js"; cp "$ext/actions.js" "$tmp/js/actions.mjs"
cat > "$tmp/js/dump.mjs" <<'JS'
import * as a from './actions.mjs';
const IGNORE = 2 | 16 | 256 | 512 | 1024 | 2048 | 4096;
const table = ['desktop', 'overview', 'app-grid'].map(p => [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 0, '8'].map(b => a.actionFor(p, b) ?? '-').join(','));
console.log(JSON.stringify({
  table,
  badPlace: [a.actionFor('shell', 2), a.actionFor('toString', 2), a.actionFor(undefined, 8), a.actionFor('desktop', 'toString'), a.actionFor('desktop', null)].map(String),
  ours: [1, 2, 3, 4, 8, 9, 10, '8'].map(a.isOurButton),
  plain: [0, 2, 16, 2 | 16, 256, IGNORE, 1, 4, 8, 1 << 26, 64, 1 << 27, 1 << 28, 4 | 2, 'x', null].map(s => a.isPlain(s, IGNORE)),
  plainBadMask: [a.isPlain(0, undefined), a.isPlain(0, 'x')],
  trans: [['toggle-overview', 'hidden'], ['toggle-overview', 'window-picker'], ['toggle-overview', 'app-grid'],
    ['toggle-app-grid', 'hidden'], ['toggle-app-grid', 'window-picker'], ['toggle-app-grid', 'app-grid'],
    ['toggle-app-grid', 'x'], ['next-workspace', 'hidden']].map(([x, st]) => a.overviewTransition(x, st)),
  pages: [[0,5,-1],[0,5,1],[2,5,-1],[2,5,1],[4,5,1],[4,5,-1],[0,1,1],[0,1,-1],[0,0,1],[0,0,-1],[-1,0,1],[7,5,1],[null,5,1]]
    .map(([c, n, s]) => a.pageTarget(c, n, s)),
  ws: [[0, 4, -1], [0, 4, 1], [3, 4, 1], [3, 4, -1], [1, 4, -1], [1, 4, 1], [0, 1, 1], [0, 1, -1], [0, 0, 1], [5, 4, 1], [-1, 4, 1], [null, 4, 1], [0, 4.5, 1]]
    .map(([i, n, s]) => a.workspaceTarget(i, n, s)),
  exports: Object.keys(a).sort(),
}));
JS
node "$tmp/js/dump.mjs" > "$tmp/dump.json" || { fail "node could not run actions.js"; finish; exit 1; }
eq() { local got; got=$(jq -r "$1" "$tmp/dump.json"); [ "$got" = "$2" ] && pass "$3" || fail "$3 (got: $got)"; }

eq '.table[0]' "-,toggle-overview,-,-,-,-,-,prev-workspace,next-workspace,-,-,-" "desktop: middle toggles the overview, Back and Forward switch workspaces, nothing else"
eq '.table[1]' "-,toggle-app-grid,-,-,-,-,-,-,-,-,-,-" "overview: only the middle button (to the app grid); Back and Forward do nothing"
eq '.table[2]' "-,toggle-overview,-,-,-,-,-,page-prev,page-next,-,-,-" "app grid: middle goes back to the overview, Back and Forward page"
eq '.badPlace|join(" ")' "null null null null null" "an unknown place or button gives no action"
eq '.ours|map(tostring)|join(" ")' "false true false false true true false false" "isOurButton: 2, 8 and 9 only"
eq '.plain|map(tostring)|join(" ")' "true true true true true true false false false false false false false false false false" "isPlain: lock, num lock and mouse button bits are ignored; Shift, Ctrl, Alt, Super, Mod4, Hyper, Meta and unknown bits are not; bad input is not plain"
eq '.plainBadMask|map(tostring)|join(" ")' "false false" "isPlain refuses a bad ignore mask"
eq '.trans|map(tostring)|join(" ")' "show hide grid-off show-apps grid-on grid-off null null" "overview transitions: toggle-overview and toggle-app-grid per state (unchanged since 0.7.0)"
eq '.pages|map(tostring)|join(" ")' "null 1 1 3 null 3 null null null null null null null" "page target: start, middle, end, one page, zero pages, bad input, no wrap"
eq '.ws|map(tostring)|join(" ")' "null 1 null 2 0 2 null null null null null null null" "workspace target: no wrap, no move with fewer than two workspaces or bad input"
eq '.exports|join(" ")' "BUTTON_BACK BUTTON_FORWARD BUTTON_MIDDLE actionFor isOurButton isPlain overviewTransition pageTarget workspaceTarget" "actions.js exports exactly what the extension uses"

# --- extension.js, source level ---
js="$ext/extension.js"
grep -qE "global\.stage|stage\.connect" "$js" && fail "extension.js has a stage-wide handler" || pass "no stage-wide handler"
[ "$(grep -c "captured-event" "$js")" = 1 ] && grep -q "container.connect('captured-event'" "$js" && pass "the only captured-event is on the overview container" || fail "unexpected captured-event use"
sed -n '/^    _connectOverview() {/,/^    }/p' "$js" | grep -q "captured-event" && pass "the capture handler is connected only inside _connectOverview" || fail "capture handler connected elsewhere"
grep -q "overview.connect('showing'" "$js" && grep -q "overview.connect('hidden'" "$js" && pass "the capture handler follows the overview's showing and hidden signals" || fail "overview signals missing"
sed -n '/^    _connectOverview() {/,/^    }/p' "$js" | grep -q "if (this._capturedId)" && pass "_connectOverview never connects twice" || fail "double connection possible"
grep -q "if (overview.visible)" "$js" && pass "enable() connects at once when the overview is already open" || fail "overview already open case missing"
group_conn=$(grep -c "group.connect('button-p\|group.connect('button-r" "$js")
[ "$group_conn" = 2 ] && grep -q "group.connect('button-press-event'" "$js" && grep -q "group.connect('button-release-event'" "$js" && pass "desktop: press and release on the background group (bubble phase)" || fail "group handlers missing"
n_conn=$(grep -cE "\.connect(Object)?\(" "$js")
n_dis=$(grep -cE "\.disconnect(Object)?\(" "$js")
dis=$(sed -n '/^    disable() {/,/^    }/p' "$js")
[ "$n_conn" = 5 ] && [ "$n_dis" = 5 ] && pass "five connects, five disconnects" || fail "connect/disconnect mismatch: $n_conn connects, $n_dis disconnects"
printf '%s\n' "$dis" | grep -q "this._disconnectOverview()" && printf '%s\n' "$dis" | grep -q "Main.overview.disconnect(this._showingId)" && printf '%s\n' "$dis" | grep -q "Main.overview.disconnect(this._hiddenId)" && printf '%s\n' "$dis" | grep -q "this._group.disconnect(this._pressId)" && printf '%s\n' "$dis" | grep -q "this._group.disconnect(this._releaseId)" && pass "disable() disconnects the group, the overview signals and a connected capture handler" || fail "disable() misses a disconnect"
sed -n '/^    _disconnectOverview() {/,/^    }/p' "$js" | grep -q "this._overviewGroup.disconnect(this._capturedId)" && pass "_disconnectOverview disconnects the container handler" || fail "container disconnect missing"
printf '%s\n' "$dis" | grep -q "this._group = null" && pass "disable() drops the group reference" || fail "disable() keeps the group"
# the capture handler returns at once for everything but presses and releases of our buttons
sed -n '/^    _onOverviewEvent(event) {/,/^    }/p' "$js" | head -12 | grep -q "BUTTON_PRESS && type !== Clutter.EventType.BUTTON_RELEASE" && pass "the capture handler returns early for other event types" || fail "early return missing"
grep -qE "GLib|timeout_add|\.reactive|get_actor_at_pos|Meta\." "$js" && fail "extension.js uses timers, changes an actor or looks actors up" || pass "no timers, no actor changes, no actor lookup"
grep -q "Main.layoutManager?._backgroundGroup" "$js" && grep -q "typeof group.connect" "$js" && grep -q "Main.layoutManager?.overviewGroup" "$js" && pass "the Shell containers are guarded" || fail "container guard missing"
grep -q "Main.overview.dash?.showAppsButton" "$js" && grep -q "Main.overview.controls?.appDisplay" "$js" && grep -q "typeof appDisplay.goToPage" "$js" && pass "dash button and app display members are guarded" || fail "private member guards missing"
grep -q "console.log" "$js" && fail "extension.js logs with console.log" || pass "no console.log"
grep -qE "prefs|settings|getSettings|rules-|perf|_stateAdjustment|Main.panel" "$js" && fail "extension.js still mentions prefs, settings, rules, perf or removed members" || pass "no settings, prefs, rules, perf or removed members"
if [ -e "$ext/prefs.js" ] || [ -e "$ext/schemas" ]; then fail "prefs.js or schemas are back"; else pass "no prefs.js and no schema"; fi
jq -e 'has("settings-schema") | not' "$ext/metadata.json" >/dev/null && pass "metadata.json names no settings schema" || fail "metadata.json has settings-schema"
grep -q "if (this._pressedButton !== button)" "$js" && grep -q "this._pressedButton = button;" "$js" && pass "the release is swallowed only after a swallowed press" || fail "press/release bookkeeping changed"
finish
