const ROLE_LABELS: Record<string, string> = {
  ROLE_WS1_PLATFORM_ADMIN: "Admin",
  ROLE_PERSONA_LEADERSHIP_APAC: "Leadership",
  ROLE_PERSONA_LEGAL: "Legal",
  ROLE_PERSONA_FINANCE: "Finance",
};

export function getRoleLabel(role?: string | null): string {
  if (!role) return "Unknown";
  return ROLE_LABELS[role] ?? role;
}
