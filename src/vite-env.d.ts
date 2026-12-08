/// <reference types="vite/client" />

declare const __APP_VERSION__: string;

declare module "virtual:pack-index" {
  const packs: { id: string; name: string; description: string; nsfw: boolean; promptCount: number; responseCount: number }[];
  export default packs;
}
