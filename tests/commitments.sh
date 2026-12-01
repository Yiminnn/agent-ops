#!/bin/bash
# Offline tests for bin/commitments-render.py: Linear issues as JSON on stdin -> state/commitments.md, read back by
# drift-check.sh. No Linear, stub gh, fixed clock (AGENT_OPS_NOW).
set -u
. "$(dirname "$0")/lib.sh"
ST="$TMP/home/state"; CM="$ST/commitments.md"; : >"$REG"; : >"$ST/pending.md"
mkdir -p "$TMP/bin"; printf '#!/bin/bash\necho "[]"\n' >"$TMP/bin/gh"; chmod +x "$TMP/bin/gh"
RENDER() { AGENT_OPS_NOW=${NOW:-2026-11-03T18:00:00Z} python3 "$ROOT/bin/commitments-render.py"; }
DC() { PATH="$TMP/bin:$PATH" AGENT_OPS_NOW=${NOW:-2026-11-03T18:00:00Z} "$ROOT/bin/drift-check.sh"; }

# A description with no block fields renders "-", and drift-check flags the row
echo '[{"identifier":"DEF-960","title":"Planner","assignee":"Shubhangi","description":"Done when: plan persisted\nNo other fields."}]' | RENDER
expect 'render exits 0' "$?" 0
has 'missing fields render as -' "$(cat "$CM")" '| DEF-960 | Planner | Shubhangi | plan persisted | - | - | - |'
O=$(DC); expect 'incomplete row exits 1' "$?" 1
has 'incomplete row flagged' "$O" 'DRIFT INCOMPLETE DEF-960 Planner: no next proof, checkpoint in the Linear description (accountable: Shubhangi)'
hasnt 'a missing checkpoint is not an input failure' "$O" 'UNKNOWN'

# The full block, in the forms Linear's editor writes; header from config; executor from the registry; order kept
printf 'COMMITTED_LABEL="goal"\nOPS_ALLOWANCE="heartbeat, PR review, merges"\n' >>"$TMP/home/config"
printf 'p1\tteam\ts\t0\tp\tl\t2026-11-03T10:00:00Z\to\tplugin\t\t\tDEF-961\ta test\np2\tteam\ts\t0\tp\tl\t2026-11-03T11:00:00Z\to\tplugin\t\t\tDEF-961\tsecond\n' >"$REG"
cat >"$TMP/issues.json" <<'J'
{"issues":[
 {"identifier":"DEF-961","title":"Reconcile | ledger","assignee":{"name":"Liz"},"description":"Context first.\n\n- **Done when:** reconcile closes drift end to end\n* Next proof: an end-to-end test\n**Checkpoint:** 2099-01-07\nDone when: a later line is ignored"},
 {"identifier":"DEF-962","title":"Planner","assignee":null,"description":"done when: plan persisted\nnext proof: restart test\ncheckpoint: 2099-01-08"}]}
J
RENDER <"$TMP/issues.json"; F=$(cat "$CM")
has 'header names the label' "$F" 'generated 2026-11-03T18:00Z from Linear label goal; do not edit'
has 'ops allowance from config' "$F" 'Ops allowance: heartbeat, PR review, merges'
has 'bullet and bold forms parsed' "$F" '| DEF-961 | Reconcile / ledger | Liz | reconcile closes drift end to end | an end-to-end test | 2099-01-07 | p2 |'
has 'no assignee, lower case keys' "$F" '| DEF-962 | Planner | - | plan persisted | restart test | 2099-01-08 | - |'
expect 'Linear order is the priority' "$(grep -o '^| DEF-96[0-9]' "$CM" | tr '\n' ' ')" '| DEF-961 | DEF-962 '
has 'drift-check judges the rendered executor' "$(DC)" 'DRIFT UNATTENDED DEF-961 Reconcile / ledger: executor p2 not running'

# Bad input keeps the old file; a cache rendered over 2 h ago is stale
cp "$CM" "$TMP/before"; O=$(echo 'not json' | RENDER 2>&1); expect 'bad input exits 1' "$?" 1; has 'bad input says kept' "$O" 'commitments.md kept'
expect 'bad input keeps the old file' "$(cat "$CM")" "$(cat "$TMP/before")"
O=$(echo '[{"title":"no identifier"}]' | RENDER 2>&1); expect 'issue with no identifier exits 1' "$?" 1; has 'names the issue' "$O" 'no identifier: {"title"'; expect 'and keeps the file' "$(cat "$CM")" "$(cat "$TMP/before")"
echo 'LINEAR_TEAM="DEF"' >>"$TMP/home/config"  # one key: today's behaviour
O=$(echo '[{"identifier":"ENG-5","title":"x"}]' | RENDER 2>&1); expect 'a non-DEF id exits 1' "$?" 1; has 'names the id' "$O" 'ENG-5 is not DEF-n'
expect 'and keeps the file too' "$(cat "$CM")" "$(cat "$TMP/before")"
has 'the table column is the id' "$(cat "$CM")" '| id | objective | accountable |'
NOW=2026-11-03T15:30:00Z RENDER <"$TMP/issues.json"; O=$(DC); expect 'stale render exits 2' "$?" 2
has 'stale render UNKNOWN' "$O" 'DRIFT UNKNOWN: commitments cache stale (generated 2026-11-03T15:30Z)'

# The executor is a session whose current dispatch is the goal: a live session that moved on no longer attends the old one
sleep 300 & LIVE=$!; touch "$ST/drift-check.last"
row() { printf 'w1\tteam\ts\t%s\tp\tl\t2026-11-03T%s:00:00Z\to\tplugin\t\t\t%s\t%s\n' "$LIVE" "$1" "$2" "$3"; }
cat >"$TMP/two.json" <<'J'
[{"identifier":"DEF-961","title":"Reconcile","assignee":"Liz","description":"Done when: a\nNext proof: b\nCheckpoint: 2099-01-07"},
 {"identifier":"DEF-962","title":"Planner","assignee":"Liz","description":"Done when: a\nNext proof: b\nCheckpoint: 2099-01-08"}]
J
{ row 10 DEF-961 first; row 11 DEF-962 second; } >"$REG"; RENDER <"$TMP/two.json"; O=$(DC)
has 'moved to another goal: executor only of the new one' "$(cat "$CM")" '| DEF-961 | Reconcile | Liz | a | b | 2099-01-07 | - |'
has 'moved to another goal: old goal unattended' "$O" 'DRIFT UNATTENDED DEF-961 Reconcile: no live executor'; hasnt 'new goal attended' "$O" 'UNATTENDED DEF-962'
{ row 10 DEF-961 first; row 11 ops review; } >"$REG"; RENDER <"$TMP/two.json"
has 'moved to ops: old goal unattended' "$(DC)" 'DRIFT UNATTENDED DEF-961 Reconcile: no live executor'
{ row 10 DEF-961 first; row 11 '' ''; } >"$REG"; RENDER <"$TMP/two.json"
has 'a --continue row keeps the dispatch' "$(cat "$CM")" '| DEF-961 | Reconcile | Liz | a | b | 2099-01-07 | w1 |'
kill "$LIVE" 2>/dev/null

# Bold around the key, the colon or the whole line; a null title; the config read the way the shell reads it
printf "COMMITTED_LABEL=goal2\nOPS_ALLOWANCE='merges, the audit'\n" >>"$TMP/home/config"; : >"$REG"
echo '[{"identifier":"DEF-963","title":null,"assignee":"Liz","description":"**Done when**: x\n**Next proof:** y\n**Checkpoint: 2099-01-01**"}]' | RENDER; F=$(cat "$CM")
has 'bold forms stripped, null title is -' "$F" '| DEF-963 | - | Liz | x | y | 2099-01-01 | - |'
has 'unquoted config value' "$F" 'from Linear label goal2; do not edit'; has 'single-quoted config value' "$F" 'Ops allowance: merges, the audit'

# No committed goal is a valid state, not an UNKNOWN; the NONE line is then the one line, with no DISPATCH line per launch
echo '[]' | RENDER; O=$(DC); expect 'empty list exits 0' "$?" 0; expect 'empty list says so' "$O" 'DRIFT NONE committed'
touch -t 202001010000 "$ST/drift-check.last"; printf 'w9\tteam\ts\t0\tp\tl\t2026-11-03T17:00:00Z\to\tplugin\t\t\tDEF-961\tx\n' >"$REG"
O=$(DC); expect 'empty list: one line, no DISPATCH' "$O" 'DRIFT NONE committed'

# DRIFT GOALPOST: a changed Done when, Next proof or Checkpoint against the previous cache prints once and is kept in
# state/goalpost.log; the first render of a row is not a change
GP="$ST/goalpost.log"; rm -f "$GP"; : >"$REG"
gp() {  # DEF-971 with done-when $1, next proof $2, checkpoint $3; DEF-972 when $4 is set
  local b=''; [ -n "${4:-}" ] && b=",{\"identifier\":\"DEF-972\",\"title\":\"Inbox\",\"assignee\":\"Bo\",\"description\":\"Done when: $4\"}"
  printf '[{"identifier":"DEF-971","title":"Ledger","assignee":"Ana","description":"Done when: %s\\nNext proof: %s\\nCheckpoint: %s"}%s]' "$1" "$2" "$3" "$b" | RENDER
}
O=$(gp 'merged to dev' 'CI of each PR' 2099-01-07); expect 'a first render is not a change' "$O" ''
O=$(gp 'merged to dev' 'CI of each PR' 2099-01-07); expect 'no change, no line' "$O" ''; expect 'and no history' "$(cat "$GP" 2>/dev/null)" ''
O=$(NOW=2026-11-04T09:00:00Z gp 'it waits only  on review' 'CI of each PR' 2099-01-14); expect 'render still exits 0' "$?" 0
expect 'each changed field once, Linear names' "$O" $'DRIFT GOALPOST DEF-971 Done when: "merged to dev" -> "it waits only on review"\nDRIFT GOALPOST DEF-971 Checkpoint: "2099-01-07" -> "2099-01-14"'
expect 'history keeps the time and the line' "$(head -1 "$GP")" $'2026-11-04T09:00Z\tDRIFT GOALPOST DEF-971 Done when: "merged to dev" -> "it waits only on review"'
O=$(gp 'it waits only on review' 'CI of each PR' 2099-01-14); expect 'reported once: the next render is quiet' "$O" ''
O=$(gp 'it waits only on review' 'CI | review' 2099-01-14 'inbox empty'); expect 'a new row is not a change; | as rendered' "$O" 'DRIFT GOALPOST DEF-971 Next proof: "CI of each PR" -> "CI / review"'
O=$(gp 'it waits only on review' 'CI | review' 2099-01-14 'inbox zero'); expect 'a second row' "$O" 'DRIFT GOALPOST DEF-972 Done when: "inbox empty" -> "inbox zero"'
O=$(echo '[{"identifier":"DEF-971","title":"Ledger","assignee":"Ana","description":"Done when: it waits only on review\nCheckpoint: 2099-01-14"}]' | RENDER)
expect 'a removed field is a change' "$O" 'DRIFT GOALPOST DEF-971 Next proof: "CI / review" -> "-"'
O=$(gp 'merged' 'x' 2099-02-01 'inbox zero'); hasnt 'a row that left and came back counts as new' "$O" 'DEF-972'
expect 'history grows by line' "$(wc -l <"$GP" | tr -d ' ')" 8
cp "$CM" "$TMP/before"; echo 'bad' | RENDER 2>/dev/null; expect 'bad input: history kept' "$(wc -l <"$GP" | tr -d ' ')" 8

# LINEAR_TEAM holds team keys in priority order: an id of any listed team renders, in input order (the heartbeat merges the
# teams in Linear priority order); an id of another team is refused, naming the keys, and the file is kept
echo 'LINEAR_TEAM="ENG DEF"' >>"$TMP/home/config"; : >"$REG"
echo '[{"identifier":"DEF-970","title":"Old","assignee":"Liz","description":""},{"identifier":"ENG-5","title":"New","assignee":"Liz","description":""},{"identifier":"DEF-971","title":"Old 2","assignee":"Liz","description":""}]' | RENDER
expect 'mixed teams render' "$?" 0
expect 'mixed teams keep the input order' "$(grep -oE '^\| (ENG|DEF)-[0-9]+' "$CM" | tr '\n' ' ')" '| DEF-970 | ENG-5 | DEF-971 '
has 'drift-check reads an ENG row' "$(DC)" 'DRIFT INCOMPLETE ENG-5 New: no done-when, next proof, checkpoint'
O=$(echo '[{"identifier":"DEF-970","title":"Old","assignee":"Liz","description":""},{"identifier":"ENG-5","title":"New","assignee":"Liz","description":"Done when: plan persisted"},{"identifier":"DEF-971","title":"Old 2","assignee":"Liz","description":""}]' | RENDER)
expect 'GOALPOST for a row of any listed team' "$O" 'DRIFT GOALPOST ENG-5 Done when: "-" -> "plan persisted"'; has 'and in the history' "$(tail -1 "$GP")" 'DRIFT GOALPOST ENG-5 Done when'
cp "$CM" "$TMP/before"; O=$(echo '[{"identifier":"ENG-6","title":"x"},{"identifier":"OPS-1","title":"y"}]' | RENDER 2>&1)
expect 'an unlisted team exits 1' "$?" 1; has 'names the id and the keys' "$O" 'OPS-1 is not ENG-n or DEF-n'; has 'names LINEAR_TEAM' "$O" 'LINEAR_TEAM="ENG DEF"'
expect 'an unlisted team keeps the file' "$(cat "$CM")" "$(cat "$TMP/before")"
O=$(echo '[{"identifier":"eng-7","title":"x"}]' | RENDER 2>&1); expect 'a key is matched exactly (case)' "$?" 1
echo 'LINEAR_TEAM="ENG <the DEF team>"' >>"$TMP/home/config"; O=$(echo '[]' | RENDER 2>&1); expect 'a LINEAR_TEAM that is not keys exits 1' "$?" 1
has 'says what is wrong' "$O" 'LINEAR_TEAM holds'

echo "commitments pass=$pass fail=$fail"; rm -rf "$TMP"; [ "$fail" = 0 ]
