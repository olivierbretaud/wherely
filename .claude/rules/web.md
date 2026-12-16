---
paths:
  - "apps/web/**"
---

# Front (React)

React 19, TypeScript strict, Vite, Biome, Vitest. Toutes les commandes se lancent dans `apps/web`, avec la version de Node de `.nvmrc`.

## Commandes

- `pnpm install`, puis `pnpm dev` : démarre le front sur le port 5173
- `pnpm test` : tests ; un seul fichier : `pnpm test src/App.test.tsx`
- `pnpm lint` : vérifie ; `pnpm format` : corrige
- `pnpm build` : vérification des types et build
- `pnpm gen:api` : régénère `src/api/generated/schema.ts` depuis `../api/openapi.json`
- `docker build .` : image de production (Caddy)

## Organisation

- `src/components/<domaine>/` (`auth`, `travel`, `map`, `timeline`, `members`, `profile`) : `pages/`, `components/`, `hooks/`
- `src/components/ui/` : composants génériques ; `src/components/layouts/` : mises en page
- `src/lib/` : logique métier sans React ni DOM, testée isolément
- `src/providers/`, `src/hooks/`, `src/i18n/lang/`, `src/styles/` : éléments partagés

Créer un dossier quand il reçoit son premier fichier, pas avant.

## Conventions

- Styles : Tailwind pour la mise en page, un `*.module.scss` par composant pour les styles spécifiques
- Couleurs : variables de `src/styles/globals.css`, jamais en dur dans un composant. Thème sombre par défaut
- Textes affichés : clés use-intl, en français et en anglais
- Marque : `import.meta.env.VITE_BRAND_*`, à déclarer aussi dans `src/vite-env.d.ts`
- Toute variable `VITE_*` est visible dans le navigateur : jamais de secret
- Types de l'API : générés depuis le contrat, jamais écrits à la main
- L'affichage selon le rôle est un confort : le contrôle réel est fait par l'API
- Dépendances en version exacte, ajoutées avec `pnpm add --save-exact`

## Tests

- Vitest et Testing Library : fichier `*.test.ts(x)` à côté du code testé
- Une story Storybook par composant d'interface

## Prévu, pas encore en place

Le code se limite à une page qui affiche le nom et le slogan. N'existent pas encore : Tailwind, SCSS Modules, use-intl, Storybook, React Router, TanStack Query, PWA, et les dossiers ci-dessus sauf `src/styles/`. Les conventions ci-dessus s'appliquent dès qu'ils arrivent ; n'ajouter une dépendance que si la tâche le demande.
