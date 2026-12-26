export const MB = 1024 * 1024;
export const MAX_BIN = 1 * MB;
export const MAX_FILE = 25 * MB;
export const MAX_APPS = 5;
export const MAX_KEYS = 5;
export const KEPT_VERSIONS = 5;
export const DAY = 86_400_000;
export const TRASH_DAYS = 7;
/** Kept apart from API requests, so a person can still clean up after an app uses them all. */
export const DASHBOARD_REQUESTS = 1000;

/** What the owner can change in the dashboard. Space and uploads are in MB. */
export type Limits = {
  accounts: number;
  space: number;
  serviceSpace: number;
  items: number;
  serviceItems: number;
  uploads: number;
  serviceUploads: number;
  requests: number;
  serviceRequests: number;
};

export const DEFAULTS: Limits = {
  accounts: 10,
  space: 250,
  serviceSpace: 3072,
  items: 2000,
  serviceItems: 20_000,
  uploads: 250,
  serviceUploads: 1024,
  requests: 2000,
  // Replacing something writes about 10 database rows, and Cloudflare's free plan allows 100,000 a day.
  serviceRequests: 8000,
};

/** The owner can't go past these by mistake. The starting numbers fit Cloudflare's free plan. These may not. */
export const CEILINGS: Limits = {
  accounts: 25,
  space: 2048,
  serviceSpace: 8192,
  items: 20_000,
  serviceItems: 100_000,
  uploads: 2048,
  serviceUploads: 8192,
  requests: 20_000,
  serviceRequests: 30_000,
};
