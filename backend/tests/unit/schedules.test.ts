// The date arithmetic behind repeating schedules and the India clock. No database.
import assert from "node:assert/strict";
import { describe, it } from "node:test";

import { addDays, datesBetween, nextAfter, step } from "../../src/services/schedules.service.js";
import { timeInIndia, todayInIndia } from "../../src/utils/dates.js";

describe("repeating schedules", () => {
  it("steps a day, a week or a month", () => {
    assert.equal(step("2026-12-31", "daily", null), "2027-01-01");
    assert.equal(step("2026-12-18", "weekly", null), "2026-12-25");
    assert.equal(step("2026-12-28", "weekly", null), "2027-01-04");
    assert.equal(step("2026-12-18", "monthly", 18), "2027-01-18");
    assert.equal(addDays("2028-02-28", 1), "2028-02-29", "a leap year");
  });

  it("keeps a monthly day of the month, or the last day of a shorter month, without drifting", () => {
    let date = "2026-01-31";
    const seen: string[] = [];
    for (let i = 0; i < 4; i++) {
      date = step(date, "monthly", 31);
      seen.push(date);
    }
    assert.deepEqual(seen, ["2026-02-28", "2026-03-31", "2026-04-30", "2026-05-31"]);
    assert.equal(step("2027-01-31", "monthly", 31), "2027-02-28");
    assert.equal(step("2028-01-31", "monthly", 31), "2028-02-29");
    assert.equal(step("2026-11-30", "monthly", 30), "2026-12-30");
    assert.equal(step("2026-12-15", "monthly", null), "2027-01-15", "falls back to the date's own day");
  });

  it("finds the next date strictly after a day", () => {
    assert.equal(nextAfter("2026-12-18", "daily", null, "2026-12-18"), "2026-12-19");
    assert.equal(nextAfter("2026-12-18", "daily", null, "2026-12-25"), "2026-12-26", "late: moves past today");
    assert.equal(nextAfter("2026-12-01", "weekly", null, "2026-12-18"), "2026-12-22", "stays on its weekday");
    assert.equal(nextAfter("2026-10-31", "monthly", 31, "2026-12-18"), "2026-12-31");
    assert.equal(nextAfter("2026-12-30", "daily", null, "2026-12-18"), "2026-12-30", "early: not before its own first date");
  });

  it("lists the dates of a repeat inside a range, to its end date", () => {
    const daily = { dueDate: "2026-12-18", recurrence: "daily", recurrenceUntil: "2026-12-21", recurrenceDay: null };
    assert.deepEqual(datesBetween(daily, "2026-12-01", "2026-12-31"), ["2026-12-18", "2026-12-19", "2026-12-20", "2026-12-21"]);
    assert.deepEqual(datesBetween(daily, "2026-12-20", "2026-12-20"), ["2026-12-20"]);
    const weekly = { dueDate: "2026-12-18", recurrence: "weekly", recurrenceUntil: null, recurrenceDay: null };
    assert.deepEqual(datesBetween(weekly, "2026-12-19", "2027-01-10"), ["2026-12-25", "2027-01-01", "2027-01-08"]);
    const once = { dueDate: "2026-12-18", recurrence: "none", recurrenceUntil: null, recurrenceDay: null };
    assert.deepEqual(datesBetween(once, "2026-12-18", "2026-12-18"), ["2026-12-18"]);
    assert.deepEqual(datesBetween(once, "2026-12-19", "2026-12-30"), []);
    assert.equal(datesBetween({ ...daily, recurrenceUntil: null }, "2026-12-18", "2030-01-01", 7).length, 7, "capped");
  });
});

describe("the India clock", () => {
  it("reads the date and time in Asia/Kolkata, not in UTC", () => {
    // 20:00 UTC on 31 December is 01:30 on 1 January in India.
    const instant = new Date("2026-12-31T20:00:00Z");
    assert.equal(todayInIndia(instant), "2027-01-01");
    assert.equal(timeInIndia(instant), "01:30");
    assert.equal(timeInIndia(new Date("2026-12-18T18:29:00Z")), "23:59");
    assert.equal(todayInIndia(new Date("2026-12-18T18:29:00Z")), "2026-12-18");
    assert.equal(todayInIndia(new Date("2026-12-18T18:30:00Z")), "2026-12-19");
  });
});
