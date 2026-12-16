#!/usr/bin/env bash
# PreToolUse (Bash, Edit, Write) : limite les sous-agents reviewer et test-writer.
# - reviewer : aucune écriture, commandes Git de lecture seulement
# - test-writer : écrit seulement des fichiers de test, lance les tests, lit Git
# La conversation principale et les autres agents ne sont pas concernés.
# Code 2 : l'action est bloquée et le message d'erreur est transmis à l'agent.
set -u

input=$(cat)
# Hors d'un agent : rien à faire, même si jq manque
[[ "$input" == *'"agent_type"'* ]] || exit 0

if ! agent=$(jq -r '.agent_type // empty' <<<"$input") || ! tool=$(jq -er '.tool_name' <<<"$input"); then
  echo "guard-agents : entrée illisible (jq est-il installé ?)." >&2
  exit 2
fi
case "$agent" in reviewer | test-writer) ;; *) exit 0 ;; esac

deny() {
  echo "$agent : $1" >&2
  exit 2
}

# --- Écriture ---
if [[ "$tool" != Bash ]]; then
  [[ "$agent" == test-writer ]] || deny "cet agent ne modifie aucun fichier."
  file=$(jq -er '.tool_input.file_path' <<<"$input") || deny "chemin du fichier illisible."
  case "/$file/" in */../*) deny "chemin avec « .. » refusé." ;; esac

  # Chemin réel : le dossier peut ne pas exister encore, remonter au premier parent existant
  dir=$(dirname "$file")
  rest=$(basename "$file")
  while [[ ! -d "$dir" && "$dir" != / && "$dir" != . ]]; do
    rest="$(basename "$dir")/$rest"
    dir=$(dirname "$dir")
  done
  dir=$(cd "$dir" && pwd -P)
  root=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null) || deny "fichier hors du dépôt."

  case "$dir/$rest" in
    "$root"/apps/api/src/test/* | "$root"/apps/web/src/*.test.ts | "$root"/apps/web/src/*.test.tsx) exit 0 ;;
  esac
  deny "seuls les tests sont modifiables (apps/api/src/test/, apps/web/src/**/*.test.ts et *.test.tsx). Ne pas toucher au code de production : signaler ce qui manque dans le compte rendu."
fi

# --- Bash ---
command=$(jq -er '.tool_input.command' <<<"$input") || deny "commande illisible."

allowed="Commandes permises, une seule par appel, sans guillemets, tube ni redirection : git diff, log, show, status, grep, ls-files, merge-base, rev-parse"
if [[ "$agent" == test-writer ]]; then
  allowed+=" ; cd apps/api && ./gradlew test [--tests app.wherely.MaClasseTest] ; cd apps/web && pnpm test [src/fichier.test.ts]"
  app=""
  # Seul enchaînement permis : se placer dans l'application avant de lancer ses tests
  if [[ "$command" =~ ^cd\ ([A-Za-z0-9._/-]*/)?apps/(api|web)\ \&\&\ (.*)$ ]]; then
    app=${BASH_REMATCH[2]}
    command=${BASH_REMATCH[3]}
    case "/${BASH_REMATCH[1]}" in *../*) deny "$allowed." ;; esac
  fi
fi
allowed+="."

# Liste fermée de caractères : ni enchaînement, ni redirection, ni substitution, ni guillemets
LC_ALL=C
pattern='^[A-Za-z0-9 ._/:=,@^~+%-]+$'
[[ "$command" =~ $pattern ]] || deny "$allowed"
read -r -a words <<<"$command"

if [[ "${words[0]}" == git ]]; then
  case "${words[1]:-}" in
    diff | log | show | status | grep | ls-files | merge-base | rev-parse) ;;
    *) deny "$allowed" ;;
  esac
  for word in "${words[@]:2}"; do
    case "$word" in
      # Options qui écrivent un fichier, lancent un programme ou lisent hors des fichiers suivis
      # (Git accepte les options abrégées, d'où les préfixes, et les options courtes collées :
      # -nOrm vaut -n -O rm, qui lance rm)
      --o=* | --ou* | --ext* | --op* | -[!-]*O* | -O* | --no-i* | --no-ex*) deny "option $word refusée." ;;
      /* | ~* | *=/* | *=~* | ../* | */../* | *=../* | */..) deny "chemin hors du dépôt refusé : $word. Pour chercher une route, retirer la première barre : actuator/health." ;;
      *.env.example | *apps/web/.env) ;;
      .env | .env.* | *[/:=].env | *[/:=].env.*) deny "les fichiers .env ne se lisent pas." ;;
    esac
  done
  exit 0
fi

if [[ "$agent" == test-writer && "${words[1]:-}" == test ]]; then
  if [[ "${words[0]}" == ./gradlew && "$app" != web ]]; then
    expect_name=false
    for word in "${words[@]:2}"; do
      if [[ "$expect_name" == true && "$word" != -* ]]; then
        expect_name=false
        continue
      fi
      case "$word" in
        --tests) expect_name=true ;;
        --console=plain | --info | --stacktrace | --rerun) ;;
        *) deny "argument Gradle refusé : $word. $allowed" ;;
      esac
    done
    exit 0
  fi
  if [[ "${words[0]}" == pnpm && "$app" != api ]]; then
    for word in "${words[@]:2}"; do
      case "$word" in -*) deny "option refusée : $word. $allowed" ;; esac
    done
    exit 0
  fi
fi

deny "$allowed"
