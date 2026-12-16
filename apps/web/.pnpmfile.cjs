// openapi-typescript 7 ne fonctionne pas avec TypeScript 7, la version du front : il reçoit sa propre
// version 5. À supprimer quand il acceptera TypeScript 7.
module.exports = {
  hooks: {
    readPackage(pkg) {
      if (pkg.name === "openapi-typescript") {
        delete pkg.peerDependencies.typescript;
        pkg.dependencies.typescript = "5.9.3";
      }
      return pkg;
    },
  },
};
