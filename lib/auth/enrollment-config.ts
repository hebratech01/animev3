import { site, type AccountRole } from "@/lib/site";
export const origin = "https://animev3-mu.vercel.app";
export const managerRole: AccountRole = "administrator";
export const issuableRoles: AccountRole[] = ["subscriber","licensor","production_contractor"];
export const selfRoles: AccountRole[] = ["subscriber"];
export const canManage = (role: AccountRole) => role === managerRole;
export const recoveryCookie = "loxada-" + site.slug + "-recovery";
