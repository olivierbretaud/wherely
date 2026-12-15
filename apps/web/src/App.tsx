export function App() {
  return (
    <main>
      <h1>{import.meta.env.VITE_BRAND_NAME}</h1>
      <p>{import.meta.env.VITE_BRAND_TAGLINE_FR}</p>
    </main>
  );
}
