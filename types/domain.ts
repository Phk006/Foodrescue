export type UserRole = "donor" | "ngo" | "volunteer" | "admin";
export type VerificationStatus = "pending" | "verified" | "rejected";
export type DonationStatus = "published" | "partially_allocated" | "allocated" | "picked_up" | "delivered" | "cancelled" | "expired";

export interface DonationSummary {
  id: string;
  donorOrganizationId: string;
  title: string;
  mealCount: number;
  availableUntil: string;
  status: DonationStatus;
  isDemo: boolean;
}
