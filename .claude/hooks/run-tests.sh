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

# Deux exécutions des tests de l'API dans le même dossier (ce hook et un terminal ou l'éditeur)
# écrivent dans le même build/ et échouent toutes les deux. bootRun, lui, ne gêne pas.
# RUN_TESTS_WAIT, RUN_TESTS_POLL (secondes) et RUN_TESTS_LSOF ne servent qu'aux tests du hook.
wait_limit=${RUN_TESTS_WAIT:-120}
lsof_cmd=${RUN_TESTS_LSOF:-lsof}
results=build/test-results/test/binary/in-progress-results-generic.bin
cwd_of() { # dossier courant d'un processus ; sans lsof, /proc sous Linux
  if command -v "$lsof_cmd" >/dev/null; then
    "$lsof_cmd" -a -p "$1" -d cwd -Fn 2>/dev/null | sed -n 's/^n//p'
  else
    readlink "/proc/$1/cwd" 2>/dev/null
  fi
}
# Deux indices, aucun n'est complet :
# - le fichier de résultats provisoire, que Gradle tient ouvert pendant les tests, quel que soit le
#   lanceur (éditeur compris), mais pas pendant la compilation qui les précède ; il demande lsof ;
# - une commande ./gradlew test, check ou build lancée depuis ce dossier, dès son début. Échappent à
#   cet indice : un lancement depuis un sous-dossier, une tâche abrégée (./gradlew t) et l'éditeur.
# Sans lsof ni /proc, aucune détection : les tests sont lancés comme avant.
other_api_tests() {
  local dir pid
  dir=$(cd apps/api && pwd -P) || return 1
  if command -v "$lsof_cmd" >/dev/null && [[ -n "$("$lsof_cmd" -t "$dir/$results" 2>/dev/null)" ]]; then
    return 0
  fi
  command -v pgrep >/dev/null || return 1
  for pid in $(pgrep -f 'gradle-wrapper\.jar' 2>/dev/null); do
    [[ "$(cwd_of "$pid")" == "$dir" ]] || continue
    # Une tâche exclue (-x test, --exclude-task test) ne compte pas : bootRun -x test ne gêne pas
    ps -ww -o args= -p "$pid" 2>/dev/null | sed -E 's/.*gradle-wrapper\.jar//; s/(-x|--exclude-task)[[:space:]]+[^[:space:]]+//g' |
      grep -qE '(^|[[:space:]]):?(test|check|build)([[:space:]]|$)' && return 0
  done
  return 1
}
wait_other_api_tests() {
  local deadline=$((SECONDS + wait_limit))
  while other_api_tests; do
    ((SECONDS < deadline)) || return 1
    sleep "${RUN_TESTS_POLL:-3}"
  done
}

errors=""
passed=""
notes=""
check() {
  local app=$1 current seen output
  shift
  [[ -d "apps/$app" ]] || return
  current=$(fingerprint "apps/$app")
  [[ -n "$base" && "$current" == "$(git rev-parse -q --verify "$base:apps/$app")" ]] && return
  seen=$(git rev-parse --git-path "claude-tests-$app")
  [[ -n "$current" && -f "$seen" && "$current" == "$(cat "$seen")" ]] && return

  # Dans ces deux cas, le contenu n'est pas noté comme testé : relancés à la fin de la tâche suivante
  if [[ "$app" == api ]] && ! wait_other_api_tests; then
    notes+="Tests de apps/api non lancés : d'autres tests de l'API tournent encore dans ce dossier après ${wait_limit} s d'attente. Ils seront relancés à la fin de la prochaine tâche."$'\n'
    return
  fi
  if output=$(cd "apps/$app" && "$@" 2>&1); then
    printf '%s\n' "$current" >"$seen"
    passed+=" apps/$app"
  elif [[ "$app" == api ]] && { [[ "$output" == *in-progress-results* ]] || other_api_tests; }; then
    notes+="Tests de apps/api non concluants : d'autres tests de l'API ont tourné en même temps dans ce dossier. Ils seront relancés à la fin de la prochaine tâche."$'\n'
  else
    errors+="Tests en échec dans apps/$app ($*) :"$'\n'"$(printf '%s\n' "$output" | tail -n 60)"$'\n'
    # Après l'avertissement, ne pas relancer tant que le contenu n'a pas changé
    if [[ "$retry" == true ]]; then printf '%s\n' "$current" >"$seen"; fi
  fi
}

check api ./gradlew test --console=plain
check web pnpm test

if [[ -z "$errors" ]]; then
  summary=$notes
  [[ -z "$passed" ]] || summary="Tests réussis :$passed"$'\n'$summary
  [[ -z "$summary" ]] || jq -n --arg s "${summary%$'\n'}" '{systemMessage: $s}'
  exit 0
fi

if [[ "$retry" == true ]]; then
  jq -n --arg e "$errors$notes" '{systemMessage: ("Tests toujours en échec après correction, à reprendre.\n" + $e)}'
  exit 0
fi
printf '%s%sCorriger la cause sans affaiblir les tests. Si ce n'"'"'est pas possible, l'"'"'expliquer à l'"'"'utilisateur.\n' "$errors" "$notes" >&2
exit 2
