// A task's title is read in lists, on Home, in the bell and over a shoulder, so it never carries a phone number: the number is
// said in the task's details. sql/zella_task_title_number.sql does the same as a task is written; this covers the tasks written
// before it. Pure: tests/tasksHub.test.mjs. A US or Canadian number in any usual form, or "+" and a country code.
const NUMBER = /(?<![\d+])(?:\+\d(?:[\s().-]*\d){7,14}|(?:1[\s.-]*)?(?:\(\d{3}\)|\d{3})[\s.-]*\d{3}[\s.-]*\d{4})(?!\d)/g;

export const titleNumbers = (title) => String(title ?? "").match(NUMBER) ?? [];
export const hideNumbers = (text) => String(text ?? "").replace(NUMBER, "this number");
export const taskTitle = (title) => hideNumbers(String(title ?? "").trim() || "Task")
  .replace("a new enquiry", "a new inquiry");   // zella_capture_lead's words
