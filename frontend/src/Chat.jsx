import { useEffect, useLayoutEffect, useRef, useState } from "react";
import Answer from "./Answer.jsx";
import { MAX_CHARS, MIN_CHARS } from "./lib.js";

const EXAMPLES = [
  "How many days of unemployment are allowed during OPT?",
  "Does my OPT end if I transfer schools?",
  "When must I report a new employer on STEM OPT?",
  "What is the cap-gap extension?",
  "How early can I apply for post-completion OPT?",
];

export default function Chat({ chat, sourcesOpen, boxRef }) {
  const { exchanges, busy, ask, stop } = chat;
  const [draft, setDraft] = useState("");
  const listRef = useRef(null);
  const lastRef = useRef(null);
  const wasBusy = useRef(false);
  const last = exchanges.at(-1);

  // Follow the answer while it is written; when it is finished show its start, not the end of its (long) source list.
  useLayoutEffect(() => {
    const list = listRef.current;
    if (!last) return;
    if (last.phase === "done" && lastRef.current) {
      list.scrollTop += lastRef.current.getBoundingClientRect().top - list.getBoundingClientRect().top - 8;
    } else {
      list.scrollTo({ top: list.scrollHeight });
    }
  }, [last?.id, last?.phase, last?.text]);

  // The box is disabled while an answer is written, which drops its focus.
  useEffect(() => {
    if (wasBusy.current && !busy) boxRef.current?.focus();
    wasBusy.current = busy;
  }, [busy, boxRef]);

  const submit = (raw) => {
    const question = raw.trim();
    if (busy) return;
    if (question.length < MIN_CHARS) {
      boxRef.current?.focus();
      return;
    }
    setDraft("");
    ask(question);
  };

  return (
    <div className="card">
      <p className="notice" role="note">
        <strong>Not legal advice.</strong> For your own case, ask your school's DSO or an immigration attorney. Please don't
        type personal details such as names, receipt numbers or A-numbers.
      </p>
      <div className="chat" ref={listRef} aria-live="polite" aria-label="Conversation" tabIndex={0}>
        {exchanges.length === 0 && (
          <div className="intro">
            <p className="label">Try a question</p>
            <div className="chips">
              {EXAMPLES.map((text) => (
                <button key={text} type="button" className="chip" onClick={() => submit(text)}>
                  {text}
                </button>
              ))}
            </div>
          </div>
        )}
        {exchanges.flatMap((exchange) => [
          <div key={`q${exchange.id}`} className="msg user">
            {exchange.question}
          </div>,
          <Answer
            key={`a${exchange.id}`}
            ref={exchange === last ? lastRef : null}
            exchange={exchange}
            sourcesOpen={sourcesOpen}
            onRetry={() => ask(exchange.question, exchange.id)}
          />,
        ])}
      </div>
      <form
        className="composer"
        autoComplete="off"
        onSubmit={(event) => {
          event.preventDefault();
          submit(draft);
        }}
      >
        <label htmlFor="question" className="sr">
          Your question
        </label>
        <textarea
          id="question"
          ref={boxRef}
          rows={2}
          maxLength={MAX_CHARS}
          placeholder="Ask about OPT, STEM OPT or F-1 status…"
          value={draft}
          disabled={busy}
          onChange={(event) => setDraft(event.target.value)}
          onKeyDown={(event) => {
            if (event.key === "Enter" && !event.shiftKey && !event.nativeEvent.isComposing) {
              event.preventDefault();
              submit(draft);
            }
          }}
        />
        <div className="row">
          <span className="count">
            {draft.length} / {MAX_CHARS}
          </span>
          {busy && (
            <button type="button" className="secondary" onClick={stop}>
              Stop
            </button>
          )}
          <button type="submit" disabled={busy}>
            Ask
          </button>
        </div>
      </form>
    </div>
  );
}
