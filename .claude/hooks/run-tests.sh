#!/usr/bin/env bash
# Stop : lance les tests de chaque application dont le contenu diffère de main.
# Échec : Claude reçoit l'erreur et doit corriger (code 2). Nouvel échec juste après :
# il rend la main avec un avertissement, pour ne pas tourner en boucle.
set -u

input=$(cat)
if ! retry=$(printf '%s' "$input" | jq -r '.stop_hook_active // false'); then
  echo "run-tests : entrée illisible, tests non lancés (jq est-il installé ?)." >&2
  exit 1
fi

# Claude peut travailler dans un worktree du projet : cwd l'indique.
project=${CLAUDE_PROJECT_DIR:-$PWD}
common_dir() { (cd "$1" 2>/dev/null && cd "$(git rev-parse --git-common-dir 2>/dev/null || echo /)" && pwd -P); }
cwd=$(printf '%s' "$input" | jq -r '.cwd // empty')
if [[ -n "$cwd" && "$(common_dir "$cwd")" == "$(common_dir "$project")" ]]; then project=$cwd; fi
root=$(git -C "$project" rev-parse --show-toplevel 2>/dev/null) || exit 0
cd "$root" || exit 1

base=$(git merge-base HEAD origin/main 2>/dev/null || git merge-base HEAD main 2>/dev/null)

# Empreinte du contenu actuel d'un dossier : fichiers commités, modifiés et nouveaux, sans les
# fichiers ignorés. Passe par un index temporaire, l'index de l'utilisateur n'est pas touché.
fingerprint() {
  local index
  index=$(git rev-parse --git-path claude-index)
  GIT_INDEX_FILE=$index git read-tree HEAD &&
    GIT_INDEX_FILE=$index git add -A -- "$1" 2>/dev/null &&
    GIT_INDEX_FILE=$index git write-tree --prefix="$1/"
}

errors=""
passed=""
check() {
  local app=$1 current seen output
  shift
  [[ -d "apps/$app" ]] || return
  current=$(fingerprint "apps/$app")
  [[ -n "$base" && "$current" == "$(git rev-parse -q --verify "$base:apps/$app")" ]] && return
  seen=$(git rev-parse --git-path "claude-tests-$app")
  [[ -n "$current" && -f "$seen" && "$current" == "$(cat "$seen")" ]] && return

  if output=$(cd "apps/$app" && "$@" 2>&1); then
    printf '%s\n' "$current" >"$seen"
    passed+=" apps/$app"
  else
    errors+="Tests en échec dans apps/$app ($*) :"$'\n'"$(printf '%s\n' "$output" | tail -n 60)"$'\n'
    # Après l'avertissement, ne pas relancer tant que le contenu n'a pas changé
    if [[ "$retry" == true ]]; then printf '%s\n' "$current" >"$seen"; fi
  fi
}

check api ./gradlew test --console=plain
check web pnpm test

if [[ -z "$errors" ]]; then
  [[ -z "$passed" ]] || jq -n --arg p "$passed" '{systemMessage: ("Tests réussis :" + $p)}'
  exit 0
fi

if [[ "$retry" == true ]]; then
  jq -n --arg e "$errors" '{systemMessage: ("Tests toujours en échec après correction, à reprendre.\n" + $e)}'
  exit 0
fi
printf '%sCorriger la cause sans affaiblir les tests. Si ce n'"'"'est pas possible, l'"'"'expliquer à l'"'"'utilisateur.\n' "$errors" >&2
exit 2
