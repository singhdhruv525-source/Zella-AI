// A badge's initials come from the name's words, never from "&" or other marks ("Beauty & Salon" is BS, not B&).
import test from "node:test";
import assert from "node:assert/strict";
import { initialsOf } from "../src/admin/spaces/initials.js";

test("initials skip words that start with no letter or digit", () => {
  assert.equal(initialsOf("Beauty & Salon"), "BS");
  assert.equal(initialsOf("Pet Care & Veterinary"), "PC");
  assert.equal(initialsOf("Maple Street Dental"), "MS");
  assert.equal(initialsOf("Dental"), "D");
  assert.equal(initialsOf("  "), "?");
  assert.equal(initialsOf(null), "?");
});

test("initials keep a whole character outside the basic plane", () => {
  assert.equal(initialsOf("Beauty & \u{20BB7}\u91CE"), "B\u{20BB7}");
});
