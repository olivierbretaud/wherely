#!/usr/bin/env bash
# PostToolUse (Edit, Write) : formate le fichier modifié, Biome pour le front, Spotless pour l'API.
# Un échec n'arrête pas l'agent (code 1) : le lint et le build le signaleront.
set -u

file=$(jq -er '.tool_input.file_path') || exit 1
[[ -f "$file" ]] || exit 0
dir=$(cd "$(dirname "$file")" && pwd -P)
file="$dir/$(basename "$file")"
root=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null) || exit 0

case "$file" in
  "$root"/apps/web/*.ts | "$root"/apps/web/*.tsx | "$root"/apps/web/*.scss)
    cd "$root/apps/web" || exit 1
    [[ -x node_modules/.bin/biome ]] || exit 0
    # Format et tri des imports seulement : les règles de lint restent à pnpm lint
    output=$(node_modules/.bin/biome check --write --linter-enabled=false --no-errors-on-unmatched "$file" 2>&1)
    ;;
  "$root"/apps/api/*.java)
    cd "$root/apps/api" || exit 1
    grep -q 'com.diffplug.spotless' build.gradle.kts 2>/dev/null || exit 0
    output=$(./gradlew -q spotlessApply 2>&1)
    ;;
  *) exit 0 ;;
esac

status=$?
if [[ $status -ne 0 ]]; then
  printf 'Formatage impossible de %s\n%s\n' "${file#"$root"/}" "$(printf '%s\n' "$output" | tail -n 20)" >&2
  exit 1
fi
