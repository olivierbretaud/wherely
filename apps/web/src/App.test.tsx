import { render, screen } from "@testing-library/react";
import { expect, test, vi } from "vitest";
import { App } from "./App";

test("affiche le nom et le slogan de la marque", () => {
  vi.stubEnv("VITE_BRAND_NAME", "Marque de test");
  vi.stubEnv("VITE_BRAND_TAGLINE_FR", "Slogan de test");

  render(<App />);

  expect(screen.getByRole("heading", { name: "Marque de test" })).toBeDefined();
  expect(screen.getByText("Slogan de test")).toBeDefined();
});
