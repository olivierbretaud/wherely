#!/usr/bin/env bash
# PreToolUse (Edit, Write) : bloque les fichiers .env et les changesets Liquibase déjà commités.
# Code 2 : l'action est bloquée et le message d'erreur est transmis à Claude.
set -u

if ! file=$(jq -er '.tool_input.file_path'); then
  echo "protect-files : chemin du fichier illisible (jq est-il installé ?)." >&2
  exit 2
fi

dir=$(dirname "$file")
name=$(basename "$file")
# Chemin réel, sans « .. » ni lien symbolique, quand le dossier existe déjà
if real=$(cd "$dir" 2>/dev/null && pwd -P); then dir=$real; fi
root=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null)

# macOS ne distingue pas les majuscules dans les noms de fichiers
case "$(printf '%s' "$name" | tr '[:upper:]' '[:lower:]')" in
  .env.example) ;;
  .env | .env.*)
    if [[ -z "$root" || "$dir/$name" != "$root/apps/web/.env" ]]; then
      echo "Fichier protégé : $name peut contenir des secrets. Seuls apps/web/.env et les .env.example sont modifiables. Pour une nouvelle variable, compléter .env.example sans valeur et demander à l'utilisateur de renseigner son .env." >&2
      exit 2
    fi
    ;;
esac

if [[ "$dir/" == */db/changelog/changes/* ]] &&
  [[ -n "$(git -C "$dir" ls-tree --name-only HEAD -- "$name" 2>/dev/null)" ]]; then
  echo "Changeset Liquibase déjà commité : $name ne doit plus changer, il a pu être appliqué à une base. Créer un nouveau changeset qui apporte la modification." >&2
  exit 2
fi

exit 0
