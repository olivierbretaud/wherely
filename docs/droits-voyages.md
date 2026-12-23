# Droits sur un voyage

Copie de la matrice des droits du [cahier des charges](https://app.notion.com/p/41db1edbc9ba804f8f7be5d2f9aa96f0) (section 6.8, « Matrice des droits »), qui fait foi et vit dans Notion. Elle est gardée dans le dépôt, où les sous-agents `reviewer` et `test-writer` la lisent, en attendant de décider de sa suppression (ticket à part) maintenant qu'ils lisent Notion : toute modification se fait d'abord dans Notion, puis est recopiée ici à l'identique.

Chaque endpoint qui touche un voyage est testé pour chaque profil, avec le code de réponse attendu :

| Action | Propriétaire | Contributeur | Lecteur | Non-membre | Non connecté |
| --- | --- | --- | --- | --- | --- |
| Voir un voyage | 200 | 200 | 200 | 404 | 401 |
| Modifier le voyage | 200 | 403 | 403 | 404 | 401 |
| Ajouter des photos | 200 | 200 | 403 | 404 | 401 |
| Supprimer une photo d'un autre membre | 200 | 403 | 403 | 404 | 401 |
| Gérer les membres et invitations | 200 | 403 | 403 | 404 | 401 |
| Supprimer le voyage | 200 | 403 | 403 | 404 | 401 |
| Signaler un voyage ou une photo | 200 | 200 | 200 | 404 | 401 |

Un non-membre reçoit 404 (et non 403) sur un voyage pour ne pas révéler son existence, y compris quand il connaît son URL.

Les routes `/api/admin/*` renvoient 401 sans connexion et 403 à tout compte sans le rôle administrateur ou sans second facteur validé ; un administrateur n'a aucun droit sur un voyage en dehors d'un contenu signalé, et chacun de ses accès crée une entrée dans `admin_audit_log`.
