import assert from "node:assert/strict";
import test from "node:test";
import { friendlyHttpError, isAbstention, parseEvents, safeUrl, splitCitations, usageLine } from "../src/lib.js";

test("events split across chunks are kept until they are complete", () => {
  const [first, rest] = parseEvents('event: token\ndata: {"text":"90"}\n\nevent: tok');
  assert.deepEqual(first, [{ name: "token", data: { text: "90" } }]);
  const [second] = parseEvents(rest + 'en\ndata: {"text":" days"}\n\n');
  assert.deepEqual(second, [{ name: "token", data: { text: " days" } }]);
});

test("a malformed event is skipped and the next one still arrives", () => {
  const [events] = parseEvents('event: token\ndata: {oops\n\nevent: done\ndata: {"mode":"generated"}\n\n');
  assert.deepEqual(events.map((e) => e.name), ["done"]);
});

test("only citations with a matching source become links", () => {
  assert.deepEqual(splitCitations("90 days [1][2]. See [9].", 2), [
    { text: "90 days " },
    { text: "[1]", cite: 1 },
    { text: "[2]", cite: 2 },
    { text: ". See " },
    { text: "[9]" },
    { text: "." },
  ]);
});

test("only a whole-answer abstention counts", () => {
  assert.equal(isAbstention("The indexed sources do not answer this. "), true);
  assert.equal(isAbstention("90 days [1]. The indexed sources do not answer this."), false);
});

test("the server's own error text wins over the generic one", () => {
  assert.equal(friendlyHttpError(429, "It resets at midnight UTC."), "It resets at midnight UTC.");
  assert.match(friendlyHttpError(500, ""), /server had a problem/);
  assert.match(friendlyHttpError(404, ""), /not switched on/);
});

test("links that are not https are refused", () => {
  assert.equal(safeUrl("https://www.ecfr.gov/"), "https://www.ecfr.gov/");
  assert.equal(safeUrl("javascript:alert(1)"), null);
  assert.equal(safeUrl(undefined), null);
});

test("the usage line", () => {
  assert.equal(usageLine({ model: "m", total_s: 1.234 }), "m · free tier · 1.2 s");
  assert.equal(usageLine(null), "");
});
