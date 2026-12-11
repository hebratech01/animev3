export const site = {
  "slug": "anime",
  "name": "Anime",
  "projectRef": "apbffzvkvwgsttykjeea",
  "accent": "#5b3c93",
  "background": "#f4effb",
  "roles": {
    "administrator": "Department Administrator",
    "subscriber": "Subscriber",
    "licensor": "Licensor",
    "production_contractor": "Production Contractor"
  }
} as const;
export type AccountRole = keyof typeof site.roles;
export function isRole(value: unknown): value is AccountRole {
  return typeof value === "string" && Object.hasOwn(site.roles, value);
}
