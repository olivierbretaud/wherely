#!/usr/bin/env bash
# PreToolUse (Bash, Edit, Write, NotebookEdit, outils Notion) : limite les sous-agents reviewer, test-writer et planner.
# - reviewer : aucune écriture, commandes Git de lecture seulement
# - test-writer : écrit seulement des fichiers de test, lance les tests, lit Git
# - planner : ne touche jamais au dépôt ; lit Notion ; modifie une page seulement après confirmation de l'utilisateur
# reviewer et test-writer lisent Notion (notion-search, notion-fetch), sans aucune écriture.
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
case "$agent" in reviewer | test-writer | planner) ;; *) exit 0 ;; esac

deny() {
  echo "$agent : $1" >&2
  exit 2
}

# --- planner ---
# Liste fermée, même si sa liste d'outils est élargie un jour : le matcher du hook couvre Bash, Edit, Write,
# NotebookEdit et tous les outils Notion. Ses autres outils (Read, Grep, Glob) ne passent pas par ici.
if [[ "$agent" == planner ]]; then
  case "$tool" in
    mcp__notion__notion-search | mcp__notion__notion-fetch) exit 0 ;;
    mcp__notion__notion-update-page) ;;
    mcp__notion__*) deny "seuls notion-search, notion-fetch et notion-update-page sont permis ; le signaler dans le plan." ;;
    *) deny "cet agent ne modifie jamais le dépôt (ni fichier, ni commande), même sur demande : le signaler dans le plan." ;;
  esac
  # Ajouter du contenu ou remplacer un passage, rien d'autre : ni propriété, icône, couverture ou modèle, ni page entière
  command=$(jq -r '.tool_input.command // empty' <<<"$input")
  case "$command" in
    insert_content | update_content) ;;
    *) deny "notion-update-page : seuls insert_content et update_content sont permis (pas « $command »)." ;;
  esac
  extra=$(jq -r '.tool_input | keys - ["page_id", "command", "content", "position", "content_updates", "allow_async", "workspace"] | join(", ")' <<<"$input") ||
    deny "notion-update-page : paramètres illisibles."
  [[ -z "$extra" ]] || deny "notion-update-page : paramètres refusés : $extra."
  jq -n '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "ask",
    permissionDecisionReason: "Le sous-agent planner veut modifier une page Notion : à accepter seulement si vous l'\''avez demandé."}}'
  exit 0
fi

# --- Notion (reviewer, test-writer) : lecture du ticket, rien d'autre ---
case "$tool" in
  mcp__notion__notion-search | mcp__notion__notion-fetch) exit 0 ;;
  mcp__notion__*) deny "seuls notion-search et notion-fetch sont permis : aucune écriture dans Notion ; le signaler dans le compte rendu." ;;
  mcp__*) deny "aucun autre outil MCP n'est permis à cet agent : demander à la session principale." ;;
esac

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
fi
allowed+="."

# Dossier où la commande s'exécutera. Hors d'un dépôt, git diff lirait n'importe quel fichier
cwd=$(jq -r '.cwd // empty' <<<"$input")
cwd=$(cd "${cwd:-$PWD}" 2>/dev/null && pwd -P) || deny "dossier courant illisible."
root=$(git -C "$cwd" rev-parse --show-toplevel 2>/dev/null) || deny "dossier courant hors du dépôt."

# Seul enchaînement permis, pour test-writer : se placer dans une application de ce dépôt
if [[ "$agent" == test-writer && "$command" =~ ^cd\ ([A-Za-z0-9._/-]+)\ \&\&\ (.*)$ ]]; then
  command=${BASH_REMATCH[2]}
  cwd=$(cd "$cwd" && cd "${BASH_REMATCH[1]}" 2>/dev/null && pwd -P) || deny "dossier introuvable."
  case "$cwd" in "$root/apps/api" | "$root/apps/web") ;; *) deny "cd permis seulement vers apps/api ou apps/web de ce dépôt." ;; esac
fi

# Liste fermée de caractères : ni enchaînement, ni redirection, ni substitution, ni guillemets
LC_ALL=C
pattern='^[A-Za-z0-9 ._/:=,@^~+%-]+$'
[[ "$command" =~ $pattern ]] || deny "$allowed"
read -r -a words <<<"$command"

check_path() { # chemin ou révision
  case "$1" in
    "$root" | "$root"/*) deny "chemin absolu refusé, même dans le dépôt : $1. Utiliser un chemin relatif au dossier courant." ;;
    /* | ~* | .. | ../* | */.. | */../* | *:../*) deny "chemin hors du dépôt refusé : $1." ;;
  esac
  shopt -s nocasematch # macOS ne distingue pas les majuscules dans les noms de fichiers
  case "$1" in
    *.env.example | apps/web/.env | *[:/]apps/web/.env) ;;
    .env | .env.* | *[:/].env | *[:/].env.*) deny "les fichiers .env ne se lisent pas." ;;
  esac
  shopt -u nocasematch
}

# Options permises, par commande Git. Liste fermée : une option absente est refusée, car certaines
# écrivent un fichier (--output), lancent un programme (grep -O) ou lisent un fichier ignoré (grep -f).
# Avant d'en ajouter une, vérifier ces trois points dans la documentation de Git.
# Réponse : 0 permise, 1 refusée, 2 permise et suivie d'une valeur
git_option() { # commande, option
  local digits='^-[0-9]+$' context='^-[ABC][0-9]+$' unified='^(-U|--unified=)[0-9]+$' flags='^-[nilLwFEPGchHvopWrIa]+$'
  case "$1" in
    diff | log | show)
      [[ "$2" =~ $unified ]] && return 0
      case "$2" in
        --stat | --numstat | --shortstat | --summary | --name-only | --name-status | --check | --exit-code) return 0 ;;
        -p | --patch | -w | -b | -M | -C | -R | --ignore-all-space | --ignore-space-change | --no-renames) return 0 ;;
        --word-diff | --no-color | --no-ext-diff | --no-textconv | --diff-filter=*) return 0 ;;
        -S | -G) return 2 ;;
        -S* | -G*) return 0 ;;
      esac
      ;;
  esac
  case "$1" in
    diff) case "$2" in --cached | --staged | --merge-base) return 0 ;; esac ;;
    log | show)
      [[ "$2" =~ $digits ]] && return 0
      case "$2" in
        --oneline | --graph | --decorate | --all | --reverse | --merges | --no-merges | --first-parent) return 0 ;;
        --follow | --abbrev-commit | --max-count=* | --since=* | --until=* | --author=* | --grep=*) return 0 ;;
        --*=*%G* | --*=*%[+-]G*) return 1 ;; # signatures : lance le programme gpg
        --format=* | --pretty=* | -L[0-9]*) return 0 ;;
        -s | --no-patch) return 0 ;;
        -n) return 2 ;;
      esac
      ;;
    status)
      case "$2" in
        -s | -b | -sb | --short | --branch | --porcelain | -u | -uall | -uno | --untracked-files=*) return 0 ;;
      esac
      ;;
    grep)
      [[ "$2" =~ $flags || "$2" =~ $context ]] && return 0
      case "$2" in
        --cached | --untracked | --count | --line-number | --ignore-case | --name-only | --files-with-matches) return 0 ;;
        --and | --or | --not) return 0 ;;
        -e | -A | -B | -C) return 2 ;;
      esac
      ;;
    ls-files)
      case "$2" in
        -c | -d | -m | -o | -s | -t | --cached | --deleted | --modified | --others | --stage) return 0 ;;
        --exclude-standard | --error-unmatch | --full-name) return 0 ;;
      esac
      ;;
    merge-base) case "$2" in --all | --is-ancestor | --fork-point) return 0 ;; esac ;;
    rev-parse)
      case "$2" in --show-toplevel | --show-prefix | --abbrev-ref | --short | --verify | --git-dir) return 0 ;; esac
      ;;
  esac
  return 1
}

if [[ "${words[0]}" == git ]]; then
  sub=${words[1]:-}
  case "$sub" in
    diff | log | show | status | grep | ls-files | merge-base | rev-parse) ;;
    *) deny "$allowed" ;;
  esac
  options=true    # faux après « -- » : il ne reste que des chemins
  value=false     # vrai si le mot suivant est la valeur d'une option
  searched=true   # git grep : faux tant que le texte cherché n'a pas été lu
  [[ "$sub" == grep ]] && searched=false
  for word in "${words[@]:2}"; do
    if [[ "$value" == true ]]; then
      case "$word" in -*) deny "valeur attendue avant $word." ;; esac
      value=false
    elif [[ "$options" == true && "$word" == -- ]]; then
      options=false
    elif [[ "$options" == true && "$word" == -* ]]; then
      git_option "$sub" "$word"
      case $? in
        0) ;;
        2)
          value=true
          [[ "$word" == -e ]] && searched=true
          ;;
        *) deny "option $word non permise pour git $sub. Essayer sans elle, ou le signaler dans le compte rendu." ;;
      esac
    elif [[ "$searched" == false && "$options" == true ]]; then
      searched=true # texte cherché, pas un chemin : /api/travels est permis
    else
      check_path "$word"
    fi
  done
  exit 0
fi

if [[ "$agent" == test-writer && "${words[1]:-}" == test ]]; then
  if [[ "${words[0]}" == ./gradlew && "$cwd" == "$root/apps/api" ]]; then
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
  if [[ "${words[0]}" == pnpm && "$cwd" == "$root/apps/web" ]]; then
    for word in "${words[@]:2}"; do
      case "$word" in -*) deny "option refusée : $word. $allowed" ;; esac
    done
    exit 0
  fi
fi

deny "$allowed"
