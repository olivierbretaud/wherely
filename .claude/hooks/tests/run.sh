#!/usr/bin/env bash
# Tests des hooks, dans un dépôt temporaire avec de faux outils : .claude/hooks/tests/run.sh
set -u

hooks=$(cd "$(dirname "$0")/.." && pwd -P)
tmp=$(cd "$(mktemp -d)" && pwd -P) # laissé au nettoyage du système
repo=$tmp/repo
failures=0

expect() { # libellé, valeur attendue, valeur obtenue
  if [[ "$2" == "$3" ]]; then echo "ok     $1"; else
    echo "ÉCHEC  $1 : attendu « $2 », obtenu « $3 »"
    failures=$((failures + 1))
  fi
}
commit() { git add -A && git -c user.name=test -c user.email=test@example.com -c commit.gpgsign=false commit -qm "$1"; }

changes=apps/api/src/main/resources/db/changelog/changes
mkdir -p "$repo/$changes" "$repo/apps/web/node_modules/.bin" "$repo/apps/web/src" "$tmp/bin"
cd "$repo" || exit 1
git init -q -b main
echo 'node_modules' >.gitignore
echo 'un' >"$changes/001-un.yaml"
echo 'id("com.diffplug.spotless")' >apps/api/build.gradle.kts
echo 'class A {}' >apps/api/A.java
echo 'const a = 1' >apps/web/src/a.ts

# Faux outils : chaque appel est noté dans calls ; les tests échouent si le fichier « casse » existe
fake() {
  printf '#!/usr/bin/env bash\necho "%s $*" >>"%s/calls"\n[[ ! -e "%s/casse" ]] || { echo "test rouge"; exit 1; }\n' "$1" "$tmp" "$tmp" >"$2"
  chmod +x "$2"
}
fake gradlew apps/api/gradlew
fake biome apps/web/node_modules/.bin/biome
fake pnpm "$tmp/bin/pnpm"
export PATH="$tmp/bin:$PATH" CLAUDE_PROJECT_DIR="$repo"
commit initial
git switch -qc travail

echo "# protect-files"
protect() {
  jq -n --arg f "$1" '{tool_input: {file_path: $f}}' | "$hooks/protect-files.sh" 2>/dev/null
  echo $?
}
echo 'deux' >"$changes/002-deux.yaml"
expect "apps/api/.env bloqué" 2 "$(protect "$repo/apps/api/.env")"
expect "apps/web/.env.local bloqué" 2 "$(protect "$repo/apps/web/.env.local")"
expect ".ENV bloqué" 2 "$(protect "$repo/apps/api/.ENV")"
expect ".env dans un dossier inexistant bloqué" 2 "$(protect "$repo/nouveau/.env")"
expect "apps/web/.env autorisé" 0 "$(protect "$repo/apps/web/.env")"
expect ".env.example autorisé" 0 "$(protect "$repo/apps/api/.env.example")"
expect "fichier ordinaire autorisé" 0 "$(protect "$repo/apps/web/src/a.ts")"
expect "changeset commité bloqué" 2 "$(protect "$repo/$changes/001-un.yaml")"
expect "changeset commité, chemin avec .. bloqué" 2 "$(protect "$repo/$changes/../changes/001-un.yaml")"
expect "changeset pas encore commité autorisé" 0 "$(protect "$repo/$changes/002-deux.yaml")"
expect "nouveau changeset autorisé" 0 "$(protect "$repo/$changes/003-trois.yaml")"
expect "entrée illisible bloquée" 2 "$(echo '{}' | "$hooks/protect-files.sh" >/dev/null 2>&1; echo $?)"
git checkout -q . && git clean -qfd

echo "# format"
format() { # outils appelés, puis code de sortie
  : >"$tmp/calls"
  jq -n --arg f "$1" '{tool_input: {file_path: $f}}' | "$hooks/format.sh" 2>/dev/null
  local status=$?
  echo "$(cut -d' ' -f1 "$tmp/calls" | tr '\n' ' ')$status"
}
expect "TypeScript : Biome" "biome 0" "$(format "$repo/apps/web/src/a.ts")"
expect "Java : Spotless" "gradlew 0" "$(format "$repo/apps/api/A.java")"
expect "autre fichier : rien" "0" "$(format "$repo/apps/api/build.gradle.kts")"
touch "$tmp/casse"
expect "échec de l'outil : signalé sans bloquer" "biome 1" "$(format "$repo/apps/web/src/a.ts")"
mv "$tmp/casse" "$tmp/repare"
mv apps/web/node_modules "$tmp/node_modules"
expect "Biome pas installé : rien" "0" "$(format "$repo/apps/web/src/a.ts")"

echo "# run-tests"
stop() { # outils appelés, puis code de sortie
  : >"$tmp/calls"
  jq -n --arg d "$repo" --argjson a "${1:-false}" '{cwd: $d, stop_hook_active: $a}' |
    "$hooks/run-tests.sh" >"$tmp/out" 2>/dev/null
  local status=$?
  echo "$(cut -d' ' -f1 "$tmp/calls" | tr '\n' ' ')$status"
}
expect "rien de modifié : aucun test" "0" "$(stop)"
echo 'doc' >README.md
expect "fichier hors des applications : aucun test" "0" "$(stop)"
echo 'const a = 2' >apps/web/src/a.ts
expect "front modifié : tests du front seulement" "pnpm 0" "$(stop)"
expect "succès annoncé à l'utilisateur" "Tests réussis : apps/web" "$(jq -r .systemMessage "$tmp/out")"
expect "contenu inchangé depuis le succès : pas relancés" "0" "$(stop)"
commit front
expect "même contenu commité : pas relancés" "0" "$(stop)"
echo 'class B {}' >apps/api/B.java
expect "nouveau fichier de l'API : tests de l'API" "gradlew 0" "$(stop)"
commit api
echo 'class C {}' >apps/api/C.java
commit "api encore"
expect "modification déjà commitée : tests de l'API" "gradlew 0" "$(stop)"
echo 'class D {}' >apps/api/D.java
git add apps/api/D.java
before=$(git status --porcelain)
mv "$tmp/repare" "$tmp/casse"
expect "échec : Claude doit corriger" "gradlew 2" "$(stop)"
expect "échec répété : rend la main" "gradlew 0" "$(stop true)"
expect "échec répété : avertissement" "true" "$(jq '.systemMessage | contains("test rouge")' "$tmp/out")"
expect "échec déjà signalé : pas relancé" "0" "$(stop)"
expect "index de l'utilisateur intact" "$before" "$(git status --porcelain)"

echo
if [[ $failures -eq 0 ]]; then echo "Tous les tests passent."; else echo "$failures échec(s)."; exit 1; fi
