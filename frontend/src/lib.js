// Plain functions with no React in them, so `npm test` can run them with Node alone.
export const MIN_CHARS = 3;
export const MAX_CHARS = 500;
const ABSTAIN = "the indexed sources do not answer this.";

// True only when the whole answer is the abstention sentence, not when an answer covers one part and not another.
export function isAbstention(text) {
  return text.trim().toLowerCase() === ABSTAIN;
}

// Splits "90 days [1][2]." into text parts and citation parts. A number with no matching source stays plain text.
export function splitCitations(text, sourceCount) {
  return text
    .split(/(\[\d+\])/)
    .filter(Boolean)
    .map((part) => {
      const match = /^\[(\d+)\]$/.exec(part);
      const n = match ? Number(match[1]) : 0;
      return n >= 1 && n <= sourceCount ? { text: part, cite: n } : { text: part };
    });
}

// Parsed Server-Sent Events: [{name, data}], and the unfinished rest of the buffer. Events are separated by a blank line.
export function parseEvents(buffer) {
  const blocks = buffer.split("\n\n");
  const rest = blocks.pop();
  const events = [];
  for (const block of blocks) {
    let name = "message";
    let data = "";
    for (const line of block.split("\n")) {
      if (line.startsWith("event:")) name = line.slice(6).trim();
      else if (line.startsWith("data:")) data += line.slice(5).trim();
    }
    if (data) {
      try {
        events.push({ name, data: JSON.parse(data) });
      } catch {
        /* a malformed event is skipped rather than breaking the answer */
      }
    }
  }
  return [events, rest];
}

export function friendlyHttpError(status, detail) {
  if (detail) return detail;
  if (status === 404) return "The demo is not switched on at this address.";
  if (status === 422) return `Please enter between ${MIN_CHARS} and ${MAX_CHARS} characters.`;
  if (status === 429) return "Too many requests. Please wait a moment and try again.";
  if (status >= 500) return "The server had a problem. Please try again in a minute.";
  return `Something went wrong (${status}). Please try again.`;
}

export function usageLine(usage) {
  if (!usage) return "";
  const secs = typeof usage.total_s === "number" ? `${usage.total_s.toFixed(1)} s` : "";
  return [usage.model || "no model", "free tier", secs].filter(Boolean).join(" · ");
}

// Only https links are followed; anything else (such as javascript:) is shown as text.
export function safeUrl(url) {
  return typeof url === "string" && url.startsWith("https://") ? url : null;
}
