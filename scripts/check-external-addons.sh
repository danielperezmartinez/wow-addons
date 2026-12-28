#!/usr/bin/env bash
# Checks external-addons.json (the list of addons by other authors that the
# installer downloads) before it is published. Same rules as parse_list in
# tools/addon-updater/src/core/external.rs, which rejects the whole file if one
# fails: change both together. Needs only jq.
# Usage: scripts/check-external-addons.sh [file]
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
file="${1:-$root/external-addons.json}"
ours="$(cd "$root/addons" && printf '%s\n' */ | tr -d / | jq -R . | jq -s .)"

errors="$(jq -r --argjson ours "$ours" '
  def plain($max): type == "string" and length <= $max and test("\\A[A-Za-z0-9._-]+\\z") and (test("\\A\\.+\\z") | not);
  def text($max): type == "string" and length <= $max and test("\\S") and (test("[\\x00-\\x1f\\x7f]") | not);
  def id: type == "number" and . > 0 and . == floor;
  (if (.addons | type) == "array" then empty else "\"addons\" is not a list" end),
  (.addons[] | (.name | tostring) as $n |
    (if .name | plain(64) and (endswith(".") | not) then empty else "\($n): bad name" end),
    (if .title | text(64) then empty else "\($n): bad title" end),
    (if .author | text(64) then empty else "\($n): bad author" end),
    (if .note == null or (.note | text(600)) then empty else "\($n): bad note" end),
    (if .projectId | id then empty else "\($n): bad projectId" end),
    (if .filePrefix | plain(64) then empty else "\($n): bad filePrefix" end),
    (if .fileSuffix == "" or (.fileSuffix | plain(64)) then empty else "\($n): bad fileSuffix" end),
    (if (.reviewed | type) == "array" and (.reviewed | length) > 0 then empty else "\($n): never reviewed" end),
    (.reviewed[]? |
      (if .version | plain(32) then empty else "\($n): bad version \(.version)" end),
      (if .fileId | id then empty else "\($n): bad fileId \(.fileId)" end),
      (if .sha256 | type == "string" and test("\\A[0-9a-f]{64}\\z") then empty else "\($n) \(.version): bad sha256" end)),
    ([.reviewed[]?.fileId] | if . == (unique | reverse) then empty else "\($n): reviewed must go newest first, without repeats" end),
    (if ($ours | map(ascii_downcase) | index($n | ascii_downcase)) then "\($n): is one of our addons" else empty end)),
  ([.addons[].name | tostring | ascii_downcase] | if length == (unique | length) then empty else "repeated addon" end)
' "$file")"

if [ -n "$errors" ]; then
  printf '%s\n' "$errors" >&2
  exit 1
fi
echo "OK: $(jq '.addons | length' "$file") external addons"
