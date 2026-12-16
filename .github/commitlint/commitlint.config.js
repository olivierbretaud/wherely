// Règles du titre de PR, qui devient le commit final sur main (voir CONTRIBUTING.md).
export default {
  extends: ["@commitlint/config-conventional"],
  // Sans cela, commitlint accepte d'office les titres « Merge … », « Revert "…" » ou « fixup! … »
  defaultIgnores: false,
  plugins: [
    {
      rules: {
        "task-id": ({ header }) => [
          /[^\s.] \[WHR-\d+\]$/.test(header ?? ""),
          "le titre doit finir par l'identifiant de la tâche, sans point avant : « … [WHR-xx] »",
        ],
        "single-scope": ({ scope }) => [
          !/[,/\\]/.test(scope ?? ""),
          "une seule portée par titre",
        ],
      },
    },
  ],
  rules: {
    "header-max-length": [2, "always", 72],
    "type-enum": [
      2,
      "always",
      [
        "feat",
        "fix",
        "perf",
        "refactor",
        "test",
        "docs",
        "style",
        "build",
        "ci",
        "chore",
        "revert",
      ],
    ],
    "scope-empty": [2, "never"],
    "scope-enum": [
      2,
      "always",
      ["api", "web", "contract", "db", "infra", "docs", "claude"],
    ],
    "single-scope": [2, "always"],
    "task-id": [2, "always"],
  },
};
