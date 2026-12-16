import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { test } from "node:test";

const lint = (title) =>
  spawnSync("node_modules/.bin/commitlint", {
    cwd: import.meta.dirname,
    input: title,
    encoding: "utf8",
  });

const valid = [
  "feat(api): ajoute l'inscription avec vérification de l'e-mail [WHR-17]",
  "feat(contract)!: renomme startDate en startsOn dans TravelDto [WHR-70]",
  "ci(infra): met en place la CI de base [WHR-127]",
];

// Titre refusé → règle qui doit le refuser
const invalid = {
  "db(api): ajoute les tables de référence [WHR-63]": "type-enum",
  "feat: ajoute la carte [WHR-1]": "scope-empty",
  "feat(mobile): ajoute la carte [WHR-1]": "scope-enum",
  "feat(api,web): ajoute la carte [WHR-1]": "single-scope",
  "feat(web): ajoute la carte": "task-id",
  "feat(web): ajoute la carte. [WHR-1]": "task-id",
  "feat(web): Ajoute la carte [WHR-1]": "subject-case",
  "feat(web): ajoute la carte des voyages avec tous les itinéraires reconstitués [WHR-1]":
    "header-max-length",
  Staging: "type-empty",
  "Merge branch 'main' into staging": "type-empty",
};

for (const title of valid) {
  test(`accepte : ${title}`, () => {
    const { status, stdout, stderr } = lint(title);
    assert.equal(status, 0, stdout + stderr);
  });
}

for (const [title, rule] of Object.entries(invalid)) {
  test(`refuse (${rule}) : ${title}`, () => {
    const { status, stdout } = lint(title);
    assert.equal(status, 1);
    assert.match(stdout, new RegExp(`\\[${rule}\\]`));
  });
}
