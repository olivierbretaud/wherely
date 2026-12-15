---
status: accepté
date: 2026-12-14
domaine: Organisation
sections-cdc: "7.7"
source: https://app.notion.com/p/41eb1edbc9ba814ba100f70caf297261
---

# ADR-13 : Stratégie Git : trunk-based sur main avec release-please

**Décision** : Branches de tâche fusionnées en squash directement dans main ; release-please tient à jour une PR de release, dont la fusion crée le tag SemVer et déclenche le déploiement ; Conventional Commits

> 🔁 Révision du 14 décembre 2026 : la branche `staging` est supprimée. La version du 20 novembre 2026 retenait deux branches durables (`staging` et `main`).

## Contexte

Un développeur unique, assisté d'agents qui ouvrent des PR, doit pouvoir regrouper plusieurs tâches avant de les mettre en production, sans maintenir un environnement de staging.

La première version de cette décision ajoutait une branche `staging` pour ce regroupement. À l'usage, elle ne correspond à aucun environnement et coûte plus qu'elle n'apporte : `staging` prend un commit de retard sur `main` après chaque release (merge commit), les correctifs urgents doivent y être reportés, il faut une PR de release écrite à la main ou un workflow pour la tenir à jour, et un contrôle de la branche source des PR vers `main`. release-please, déjà prévu pour les versions, sait regrouper les changements dans une PR de release.

## Options étudiées

1. Trunk-based : chaque PR fusionnée dans `main` part en production
2. Git Flow complet (develop, release, hotfix)
3. Deux branches durables : `staging` (intégration) et `main` (production) — retenue le 20 novembre 2026, abandonnée
4. Trunk-based avec release-please : les PR de tâche sont fusionnées dans `main`, la mise en production se fait à la fusion de la PR de release

## Décision

Option 4. `main` est la seule branche durable. Les branches de tâche partent de `main` et y sont fusionnées en squash merge ; chaque fusion lance la CI complète sans déployer. release-please ouvre et tient à jour une PR de release qui cumule les changements depuis la dernière version ; sa fusion crée le tag SemVer, le changelog et la release GitHub, et la publication de la release déclenche le déploiement en production. Un correctif urgent est une PR `fix/` ordinaire, suivie de la fusion de la PR de release.

## Conséquences

- ✅ Une seule branche durable : plus de resynchronisation, de PR de release manuelle ni de contrôle de la branche source
- ✅ Production stable, releases groupées et traçables : c'est la fusion de la PR de release, et non chaque PR, qui déploie
- ✅ Historique linéaire sur `main` (un commit par tâche), lu directement par release-please
- ⚠️ `main` contient du code pas encore déployé : son état n'est pas celui de la production, qui correspond au dernier tag
- ⚠️ Pas d'environnement de pré-production : les tests de bout en bout tournent sur la PR de release de release-please
- 🤖 Les fusions restent humaines, y compris celle de la PR de release ; push sur main et force push interdits à l'agent
