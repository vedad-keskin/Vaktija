/** Raw data from the service (static) */
export interface PrayerTimeData {
  name: string;
  time: string;
  minutes: number;
  isCalculated: boolean;
}

/** Display data with dynamic fields computed in the page */
export interface PrayerTime extends PrayerTimeData {
  isActive: boolean;
  isPassed: boolean;
  isCurrent: boolean;
  isNext: boolean;
  /** 0–100: how much of the current prayer window has elapsed (only for isCurrent) */
  progress: number;
  relativeText: string;
}
