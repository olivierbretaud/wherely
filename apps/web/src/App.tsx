// Essai de la CI (WHR-131), à ne pas fusionner
export function App() {
  return (
    <main>
      <h1>{import.meta.env.VITE_BRAND_NAME}</h1>
      <p>{import.meta.env.VITE_BRAND_TAGLINE_FR}</p>
    </main>
  );
}
