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

# Faux outils : chaque appel est noté dans calls ; les tests échouent si le fichier « casse » existe,
# ou comme lors d'une collision avec d'autres tests si « collision » existe. « autre-pendant » simule
# d'autres tests de l'API qui démarrent pendant l'exécution (voir les faux pgrep, ps et lsof).
fake() {
  printf '#!/usr/bin/env bash\necho "%s $*" >>"%s/calls"\n' "$1" "$tmp" >"$2"
  printf '[[ ! -e "%s/autre-pendant" ]] || cp "%s/autre-pendant" "%s/proc"\n' "$tmp" "$tmp" "$tmp" >>"$2"
  printf '[[ ! -e "%s/collision" ]] || { echo "NoSuchFileException: build/test-results/test/binary/in-progress-results-generic.bin"; exit 1; }\n' "$tmp" >>"$2"
  printf '[[ ! -e "%s/casse" ]] || { echo "test rouge"; exit 1; }\n' "$tmp" >>"$2"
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

echo "# guard-agents"
guard_bash() { # agent, commande, dossier courant (racine par défaut)
  jq -n --arg a "$1" --arg c "$2" --arg d "${3:-$repo}" \
    '{agent_type: $a, tool_name: "Bash", cwd: $d, tool_input: {command: $c}}' | "$hooks/guard-agents.sh" 2>/dev/null
  echo $?
}
guard_write() { # agent, fichier
  jq -n --arg a "$1" --arg f "$2" '{agent_type: $a, tool_name: "Write", tool_input: {file_path: $f}}' |
    "$hooks/guard-agents.sh" 2>/dev/null
  echo $?
}
expect "conversation principale : libre" 0 "$(echo '{"tool_name":"Bash","tool_input":{"command":"touch x"}}' | "$hooks/guard-agents.sh"; echo $?)"
expect "autre agent : libre" 0 "$(guard_bash Explore 'touch x')"
expect "entrée illisible d'un agent bloquée" 2 "$(echo '{"agent_type"' | "$hooks/guard-agents.sh" 2>/dev/null; echo $?)"
for c in 'git diff origin/main...HEAD' 'git diff --stat HEAD -- apps/api' 'git diff --cached -U10' 'git status --short' \
  'git log --oneline -5' 'git log -p -n 3 -S OAuth -- apps/api' 'git log --oneline -SOAuth' 'git log -L1,5:README.md' \
  'git show HEAD^:README.md' 'git show HEAD:apps/api/.env.example' 'git show HEAD:apps/web/.env' \
  'git grep -n motif -- apps/web' 'git grep -rnE motif' 'git grep -n -C3 -e motif -- apps' 'git grep -n import.meta.env -- apps/web' \
  'git grep -n /actuator/health -- apps/api' 'git ls-files -o --exclude-standard' 'git merge-base origin/main HEAD' \
  'git rev-parse --show-toplevel' 'git log -1 --format=%h' 'git log --pretty=%an' 'git show -s HEAD' 'git show --no-patch HEAD' \
  'git grep -n -A 3 motif -- apps' 'git status' 'git diff'; do
  expect "reviewer : $c" 0 "$(guard_bash reviewer "$c")"
done
# Autres commandes, enchaînements, puis options qui écrivent, lancent un programme ou lisent un fichier ignoré
for c in 'touch x' 'git' 'git commit -m x' 'git checkout .' 'git -c a.b=c diff' './gradlew test' 'cd apps/api && ./gradlew test' '' \
  'git diff > x' 'git diff | tee x' 'git diff; touch x' 'git diff && touch x' 'git diff $(touch x)' 'git diff `touch x`' \
  $'git diff\ntouch x' 'git diff "--output=x"' \
  'git diff --output=x' 'git diff --output x' 'git diff --outp=x' 'git log --output=x' 'git show --output=x' \
  'git diff --ext-diff' 'git log --ext-diff' 'git diff -Ox' 'git diff --no-index a b' 'git diff --inconnue' \
  'git grep -Ovi motif' 'git grep -nOvi motif' 'git grep -lOrm motif' 'git grep --open-files-in-pager=vi motif' \
  'git grep -f x' 'git grep -f.env x' 'git grep -nf.env x' 'git grep -f apps/api/.ENV x' 'git grep -f/etc/hosts x' \
  'git grep -e motif -f x' 'git grep -e -f x' 'git grep -n motif -f x' 'git grep --no-index motif' 'git grep --no-exclude-standard motif' \
  'git ls-files -X x' 'git ls-files --exclude-from=x' 'git rev-parse --parseopt' \
  'git diff /dev/null b' 'git diff -- /etc/hosts' 'git diff ../x' 'git diff apps/../../x' 'git grep motif -- /etc/hosts' 'git grep motif ../x' \
  'git show HEAD:apps/api/.env' 'git show HEAD:apps/api/.ENV' 'git show HEAD:apps/web/.env.local' 'git show HEAD:.env' \
  'git grep motif -- .env' 'git diff a apps/api/.env' 'git grep -e motif .env' 'git grep -e motif /etc/hosts' \
  'git log -1 --format=%GG' 'git log --format=%h%GS' 'git log --format=%+GG' 'git log --format=%-GK' 'git show --pretty=%GG HEAD' \
  'git log -S --output=x' 'git log -n -- x' 'git grep -A -f x' "git diff -- $repo/README.md"; do
  expect "reviewer refusé : ${c//$'\n'/ ⏎ }" 2 "$(guard_bash reviewer "$c")"
done
message=$(jq -n --arg c "git diff -- $repo/README.md" --arg d "$repo" \
  '{agent_type: "reviewer", tool_name: "Bash", cwd: $d, tool_input: {command: $c}}' | "$hooks/guard-agents.sh" 2>&1)
expect "chemin absolu dans le dépôt : message clair" oui "$([[ "$message" == *"chemin relatif"* ]] && echo oui || echo "$message")"
expect "reviewer : aucune écriture" 2 "$(guard_write reviewer "$repo/apps/api/src/test/java/ATest.java")"
expect "reviewer hors d'un dépôt refusé" 2 "$(guard_bash reviewer 'git diff a b' "$tmp")"
for c in 'cd apps/api && ./gradlew test' 'cd apps/api && ./gradlew test --tests app.wherely.ATest --info' \
  "cd $repo/apps/api && ./gradlew test" 'cd apps/web && pnpm test src/a.test.ts' 'cd apps/api && git diff HEAD' 'git diff HEAD'; do
  expect "test-writer : ${c/$repo/…}" 0 "$(guard_bash test-writer "$c")"
done
expect "test-writer : déjà dans apps/api" 0 "$(guard_bash test-writer './gradlew test' "$repo/apps/api")"
expect "test-writer : déjà dans apps/web" 0 "$(guard_bash test-writer 'pnpm test' "$repo/apps/web")"
mkdir -p "$tmp/autre/apps/api" && git init -q "$tmp/autre"
for c in 'cd apps/api && ./gradlew build' 'cd apps/api && ./gradlew test spotlessApply' 'cd apps/api && touch x' \
  'cd apps/api && ./gradlew test && touch x' 'cd ../apps/api && ./gradlew test' "cd $tmp/autre/apps/api && ./gradlew test" \
  "cd $tmp/autre/apps/api && git diff a b" 'cd apps && git diff' 'cd apps/api && git grep -f.env x' 'cd apps/web && pnpm add x' \
  'cd apps/web && pnpm test --outputFile=x' 'cd apps/web && ./gradlew test' 'git commit -m x'; do
  expect "test-writer refusé : ${c/$tmp/…}" 2 "$(guard_bash test-writer "$c")"
done
expect "test-writer : test Java dans un nouveau package" 0 "$(guard_write test-writer "$repo/apps/api/src/test/java/nouveau/ATest.java")"
expect "test-writer : test TypeScript" 0 "$(guard_write test-writer "$repo/apps/web/src/lib/a.test.ts")"
expect "test-writer : test de composant" 0 "$(guard_write test-writer "$repo/apps/web/src/A.test.tsx")"
expect "test-writer : code Java refusé" 2 "$(guard_write test-writer "$repo/apps/api/src/main/java/A.java")"
expect "test-writer : code TypeScript refusé" 2 "$(guard_write test-writer "$repo/apps/web/src/a.ts")"
expect "test-writer : chemin avec .. refusé" 2 "$(guard_write test-writer "$repo/apps/api/src/test/../main/A.java")"
expect "test-writer : configuration refusée" 2 "$(guard_write test-writer "$repo/apps/web/vite.config.ts")"
expect "test-writer : hors du dépôt refusé" 2 "$(guard_write test-writer "$tmp/a.test.ts")"

guard_tool() { # agent (vide : conversation principale), outil, entrée de l'outil en JSON ; affiche le code, puis la décision
  local out code
  out=$(jq -n --arg a "$1" --arg t "$2" --argjson i "$3" \
    '{tool_name: $t, tool_input: $i} + (if $a == "" then {} else {agent_type: $a} end)' | "$hooks/guard-agents.sh" 2>/dev/null)
  code=$?
  echo "$code$(jq -r '.hookSpecificOutput.permissionDecision // empty' <<<"$out" 2>/dev/null | sed 's/^/ /')"
}
update() { # agent, champs ajoutés à page_id. JSON construit hors de "$(…)" : bash 3.2 y découpe mal accolades et guillemets
  local i="{\"page_id\": \"p\"${2:+, $2}}"
  guard_tool "$1" mcp__notion__notion-update-page "$i"
}
for t in notion-search notion-fetch; do
  expect "planner : $t" 0 "$(guard_tool planner "mcp__notion__$t" '{"query": "x"}')"
done
expect "planner : insert_content demande confirmation" "0 ask" \
  "$(update planner '"command": "insert_content", "content": "x", "position": {"type": "end"}')"
expect "planner : update_content demande confirmation" "0 ask" \
  "$(update planner '"command": "update_content", "content_updates": [{"old_str": "a", "new_str": "b"}]')"
expect "planner : paramètres facultatifs permis" "0 ask" \
  "$(update planner '"command": "insert_content", "content": "x", "allow_async": true, "workspace": "w"')"
expect "planner refusé : paramètre inconnu" 2 "$(update planner '"command": "insert_content", "content": "x", "inconnu": 1')"
for c in replace_content update_properties apply_template update_verification; do
  expect "planner refusé : update-page $c" 2 "$(update planner "\"command\": \"$c\"")"
done
expect "planner refusé : update-page sans commande" 2 "$(update planner)"
for p in '"allow_deleting_content": true' '"allow_deleting_content": false' '"icon": "x"' '"cover": "none"' \
  '"is_skill": true' '"properties": {"Statut": "Terminé"}'; do
  expect "planner refusé : insert_content avec $p" 2 "$(update planner "\"command\": \"insert_content\", \"content\": \"x\", $p")"
done
for t in notion-create-pages notion-move-pages notion-update-data-source notion-create-comment notion-duplicate-page \
  notion-create-database notion-get-comments; do
  expect "planner refusé : $t" 2 "$(guard_tool planner "mcp__notion__$t" '{}')"
done
for c in 'git status' 'git status --short' 'touch x'; do
  expect "planner refusé : $c" 2 "$(guard_bash planner "$c")"
done
expect "planner refusé : Edit" 2 "$(guard_tool planner Edit '{"file_path": "README.md", "old_string": "a", "new_string": "b"}')"
expect "planner refusé : Write" 2 "$(guard_write planner "$repo/plan.md")"
expect "planner refusé : NotebookEdit" 2 "$(guard_tool planner NotebookEdit '{"notebook_path": "a.ipynb", "new_source": "x"}')"
expect "planner refusé : écriture d'un test" 2 "$(guard_write planner "$repo/apps/web/src/a.test.ts")"
for a in reviewer test-writer; do
  expect "$a : notion-search" 0 "$(guard_tool "$a" mcp__notion__notion-search '{"query": "WHR-1"}')"
  expect "$a : notion-fetch" 0 "$(guard_tool "$a" mcp__notion__notion-fetch '{"id": "x"}')"
  expect "$a refusé : update-page insert_content, sans confirmation" 2 \
    "$(update "$a" '"command": "insert_content", "content": "x", "position": {"type": "end"}')"
  expect "$a refusé : update-page update_properties" 2 "$(update "$a" '"command": "update_properties", "properties": {"Statut": "Terminé"}')"
  for t in notion-create-pages notion-create-comment notion-move-pages notion-update-data-source notion-duplicate-page \
    notion-create-database notion-get-comments; do
    expect "$a refusé : $t" 2 "$(guard_tool "$a" "mcp__notion__$t" '{}')"
  done
  # Filet seulement : le matcher ne déclenche ce hook que pour mcp__notion__.* ; en vrai, la liste tools de l'agent bloque les autres serveurs
  expect "$a refusé : autre serveur MCP" 2 "$(guard_tool "$a" mcp__sonarqube__get_project_quality_gate_status '{}')"
  expect "$a refusé : NotebookEdit" 2 "$(guard_tool "$a" NotebookEdit '{"notebook_path": "a.ipynb", "new_source": "x"}')"
done
expect "conversation principale : statut d'un ticket sans confirmation" 0 \
  "$(update '' '"command": "update_properties", "properties": {"Statut": "En cours"}')"
expect "conversation principale : replace_content non bloqué par ce hook" 0 "$(update '' '"command": "replace_content", "new_str": "x"')"
expect "autre agent : Notion libre" 0 "$(guard_tool Explore mcp__notion__notion-create-pages '{}')"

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
# Autres programmes Gradle simulés : « proc » contient « pid|dossier courant|tâches », « ouvert » le fichier
# de résultats tenu ouvert par un build lancé depuis l'éditeur. « restant » : nombre de vérifications
# avant que ces autres tests se terminent.
export FAKE=$tmp
cat >"$tmp/bin/pgrep" <<'EOF'
#!/usr/bin/env bash
[[ -f "$FAKE/proc" ]] || exit 1
IFS='|' read -r pid _ tasks <"$FAKE/proc"
grep -qE -- "${*: -1}" <<<"java -jar /gradle/wrapper/gradle-wrapper.jar $tasks" && echo "$pid"
EOF
cat >"$tmp/bin/ps" <<'EOF'
#!/usr/bin/env bash
[[ -f "$FAKE/proc" ]] || exit 1
IFS='|' read -r pid _ tasks <"$FAKE/proc"
[[ "${*: -1}" == "$pid" ]] && echo "java -jar /gradle/wrapper/gradle-wrapper.jar $tasks"
EOF
cat >"$tmp/bin/lsof" <<'EOF'
#!/usr/bin/env bash
if [[ "$1" == -t ]]; then
  if [[ -f "$FAKE/restant" ]]; then
    n=$(cat "$FAKE/restant")
    if ((n > 0)); then echo $((n - 1)) >"$FAKE/restant"; else rm -f "$FAKE/restant" "$FAKE/proc" "$FAKE/ouvert"; fi
  fi
  [[ -f "$FAKE/ouvert" && "$2" == "$(cat "$FAKE/ouvert")" ]] && echo 4343
  exit 0
fi
[[ -f "$FAKE/proc" ]] || exit 0
IFS='|' read -r pid dir _ <"$FAKE/proc"
[[ "$3" == "$pid" ]] && printf 'p%s\nfcwd\nn%s\n' "$pid" "$dir"
exit 0
EOF
chmod +x "$tmp/bin/pgrep" "$tmp/bin/ps" "$tmp/bin/lsof"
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

echo "# run-tests, autres tests de l'API en cours"
# Attente longue par défaut : la boucle s'arrête dès que les autres tests finissent. Attente
# d'une seconde (court) seulement quand ils ne finissent jamais.
export RUN_TESTS_WAIT=30 RUN_TESTS_POLL=0
court() { RUN_TESTS_WAIT=1 stop "$@"; }
mv "$tmp/casse" "$tmp/repare"
api=$repo/apps/api
n=0
change() { n=$((n + 1)) && echo "class E$n {}" >"apps/api/E$n.java"; } # nouveau contenu de l'API
message() { jq -r '.systemMessage // empty' "$tmp/out"; }
contient() { [[ "$(message)" == *"$1"* ]] && echo oui || echo "$(message)"; }

change && echo "4242|$api|bootRun" >"$tmp/proc"
expect "bootRun en cours : tests lancés sans attendre" "gradlew 0" "$(court)"
change && echo "4242|$api|bootRun -x test --exclude-task check" >"$tmp/proc"
expect "bootRun -x test en cours : tests lancés sans attendre" "gradlew 0" "$(court)"
change && echo "4242|$tmp/autre/apps/api|test" >"$tmp/proc"
expect "tests dans un autre dossier : pas d'attente" "gradlew 0" "$(court)"
change && echo "4242|$api|test --console=plain" >"$tmp/proc" && echo 3 >"$tmp/restant"
expect "tests en cours qui se terminent : lancés ensuite" "gradlew 0" "$(stop)"
expect "tests en cours qui se terminent : attendus" non "$([[ -e "$tmp/restant" ]] && echo oui || echo non)"
change && echo "4242|$api|:check" >"$tmp/proc"
expect "tests en cours trop longs : non lancés" "0" "$(court)"
expect "tests en cours trop longs : signalé" oui "$(contient "non lancés")"
expect "tests non lancés : aucun succès annoncé" oui "$([[ "$(message)" != *"réussis"* ]] && echo oui)"
rm "$tmp/proc"
expect "tests non lancés : relancés ensuite" "gradlew 0" "$(stop)"
change && echo "4242|$api|build -x test" >"$tmp/proc"
expect "build -x test en cours : attendu aussi (même build/)" "0" "$(court)"
# Sans lsof, le dossier courant du processus se lit dans /proc (Linux), absent pour ce faux processus
expect "sans lsof ni /proc : tests lancés comme avant, sans erreur" "gradlew 0" "$(RUN_TESTS_LSOF=outil-absent court)"
rm "$tmp/proc"
change && echo "$api/build/test-results/test/binary/in-progress-results-generic.bin" >"$tmp/ouvert"
expect "tests lancés depuis l'éditeur : non lancés" "0" "$(court)"
expect "tests lancés depuis l'éditeur : signalé" oui "$(contient "non lancés")"
rm "$tmp/ouvert"
expect "tests lancés depuis l'éditeur : relancés ensuite" "gradlew 0" "$(stop)"
echo 'const a = 3' >apps/web/src/a.ts
change && echo "4242|$api|build" >"$tmp/proc"
expect "API occupée : front testé quand même" "pnpm 0" "$(court)"
expect "API occupée : succès du front annoncé" oui "$(contient "Tests réussis : apps/web")"
expect "API occupée : API signalée" oui "$(contient "apps/api non lancés")"
rm "$tmp/proc"
touch "$tmp/collision"
expect "collision : pas de correction demandée" "gradlew 0" "$(stop)"
expect "collision : signalée" oui "$(contient "en même temps")"
rm "$tmp/collision"
expect "collision : relancés ensuite" "gradlew 0" "$(stop)"
change && mv "$tmp/repare" "$tmp/casse" && echo "4242|$api|test" >"$tmp/autre-pendant"
expect "échec pendant d'autres tests : collision probable" "gradlew 0" "$(stop)"
expect "échec pendant d'autres tests : signalé" oui "$(contient "en même temps")"
rm "$tmp/autre-pendant" "$tmp/proc"
expect "échec sans autres tests : correction demandée" "gradlew 2" "$(stop)"

echo
if [[ $failures -eq 0 ]]; then echo "Tous les tests passent."; else echo "$failures échec(s)."; exit 1; fi
