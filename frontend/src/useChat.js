import { useRef, useState } from "react";
import { friendlyHttpError, parseEvents } from "./lib.js";

const TIMEOUT_MS = 120000; // the free-tier model can be slow

async function readError(response) {
  try {
    const body = await response.json();
    return typeof body.detail === "string" ? body.detail : "";
  } catch {
    return "";
  }
}

/**
 * The conversation: a list of exchanges, each one question and its answer.
 * phase: "searching" | "writing" | "done" | "error"
 */
export function useChat() {
  const [exchanges, setExchanges] = useState([]);
  const [busy, setBusy] = useState(false);
  const controller = useRef(null);
  const nextId = useRef(1);

  const stop = () => controller.current?.abort("user");

  const clear = () => {
    stop();
    setExchanges([]);
  };

  async function ask(question, replaceId = null) {
    if (controller.current) return;
    const id = nextId.current++;
    const fresh = { id, question, phase: "searching", sources: [], text: "", error: "", mode: "", usage: null };
    // A retry takes the place of the failed exchange, at the end of the conversation.
    setExchanges((all) => [...all.filter((x) => x.id !== replaceId), fresh]);
    // After "Clear" the exchange is gone, so a late update finds nothing to change.
    const update = (change) => setExchanges((all) => all.map((x) => (x.id === id ? { ...x, ...change } : x)));

    const abort = new AbortController();
    controller.current = abort;
    const timer = setTimeout(() => abort.abort("timeout"), TIMEOUT_MS);
    setBusy(true);
    let text = "";
    let ended = false;
    try {
      const response = await fetch("/demo/ask", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ question }),
        signal: abort.signal,
      });
      if (!response.ok) {
        update({ phase: "error", error: friendlyHttpError(response.status, await readError(response)) });
        return;
      }
      const reader = response.body.getReader();
      const decoder = new TextDecoder();
      let buffer = "";
      for (;;) {
        const { value, done } = await reader.read();
        if (done) break;
        buffer += decoder.decode(value, { stream: true }).replace(/\r\n/g, "\n");
        const [events, rest] = parseEvents(buffer);
        buffer = rest;
        for (const { name, data } of events) {
          if (name === "sources") {
            update({ phase: "writing", sources: Array.isArray(data) ? data : [] });
          } else if (name === "token") {
            text += data.text || "";
            update({ text });
          } else if (name === "error") {
            ended = true;
            update({ phase: "error", error: data.detail || "Something went wrong. Please try again." });
          } else if (name === "done") {
            ended = true;
            update({ phase: "done", mode: data.mode || "", usage: data.usage || null });
          }
        }
      }
      if (!ended) {
        update({ phase: "error", error: "The connection dropped before the answer finished." + (text ? " What arrived is shown above." : "") });
      }
    } catch {
      const reason = abort.signal.reason;
      let error = "Could not reach the server. Check your connection and try again.";
      if (reason === "user") error = "Stopped.";
      else if (reason === "timeout") error = "This is taking too long (the free model can be slow). Please try again.";
      update({ phase: "error", error });
    } finally {
      clearTimeout(timer);
      controller.current = null;
      setBusy(false);
    }
  }

  return { exchanges, busy, ask, stop, clear };
}
