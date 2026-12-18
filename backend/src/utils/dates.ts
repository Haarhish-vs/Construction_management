const INDIA = new Intl.DateTimeFormat("en-CA", {
  timeZone: "Asia/Kolkata",
  year: "numeric",
  month: "2-digit",
  day: "2-digit",
});

/** Today's calendar date in India as YYYY-MM-DD, whatever the server's own time zone is. */
export const todayInIndia = (now: Date = new Date()): string => INDIA.format(now);

const CLOCK = new Intl.DateTimeFormat("en-GB", {
  timeZone: "Asia/Kolkata",
  hour: "2-digit",
  minute: "2-digit",
  hourCycle: "h23",
});

/** The time of day in India as HH:MM, whatever the server's own time zone is. */
export const timeInIndia = (now: Date = new Date()): string => CLOCK.format(now);
