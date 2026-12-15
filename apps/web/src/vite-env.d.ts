interface ImportMetaEnv {
  readonly VITE_BRAND_NAME: string;
  readonly VITE_BRAND_TAGLINE_FR: string;
}

interface ImportMeta {
  readonly env: ImportMetaEnv;
}
