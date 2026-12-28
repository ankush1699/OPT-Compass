import { useState } from "react";
import { isAbstention, safeUrl, splitCitations, usageLine } from "./lib.js";

function Source({ id, source }) {
  const regulation = source.kind === "REGULATION";
  const url = safeUrl(source.url);
  return (
    <li className="src" id={id}>
      <div className="head">
        <span className="num">[{source.n}]</span>
        <span className={regulation ? "badge reg" : "badge com"}>{regulation ? "Regulation" : "Commentary"}</span>
        {url ? (
          <a href={url} target="_blank" rel="noopener noreferrer">
            {source.citation}
          </a>
        ) : (
          <span>{source.citation}</span>
        )}
      </div>
      <p className="snippet">{source.snippet}</p>
    </li>
  );
}

function CopyButton({ text }) {
  const [label, setLabel] = useState("Copy answer");
  const copy = async () => {
    try {
      await navigator.clipboard.writeText(text);
      setLabel("Copied");
    } catch {
      setLabel("Copy failed");
    }
    setTimeout(() => setLabel("Copy answer"), 1800);
  };
  return (
    <button type="button" className="secondary mini" onClick={copy}>
      {label}
    </button>
  );
}

export default function Answer({ exchange, sourcesOpen, onRetry, ref }) {
  const { id, phase, sources, text, error, mode, usage } = exchange;
  const done = phase === "done";
  const failed = phase === "error";
  const abstained = done && isAbstention(text);
  const [toggled, setToggled] = useState(null); // null until the visitor opens or closes the list
  const open = toggled ?? (failed || abstained || !text || sourcesOpen);
  const sourceId = (n) => `src-${id}-${n}`; // unique per answer, so [1] never jumps to an earlier answer's source

  let status = "";
  if (phase === "searching") status = "Searching the regulations…";
  else if (phase === "writing" && !text) {
    status = sources.length ? `Writing an answer from ${sources.length} passages…` : "No passages found.";
  }

  let body = text;
  if (done && !text) {
    body =
      mode === "retrieval-only"
        ? "No AI model is connected, so these are the best matching passages."
        : "The model returned no answer. The closest passages are below.";
  } else if (done) {
    body = splitCitations(text, sources.length).map((part, i) =>
      part.cite ? (
        <a key={i} className="cite" href={`#${sourceId(part.cite)}`} onClick={() => setToggled(true)}>
          {part.text}
        </a>
      ) : (
        part.text
      ),
    );
  }

  return (
    <div className={failed ? "msg bot error" : "msg bot"} ref={ref}>
      {status && <p className="status">{status}</p>}
      {body && <p className="text">{body}</p>}
      {abstained && (
        <p className="abstain-note">
          The indexed sources don't cover this, so no answer is given rather than a guess. The closest passages are below.
        </p>
      )}
      {(done || failed) && sources.length > 0 && (
        <details className="sources" open={open} onToggle={(event) => setToggled(event.currentTarget.open)}>
          <summary>Sources ({sources.length})</summary>
          <ol>
            {sources.map((source) => (
              <Source key={source.n} id={sourceId(source.n)} source={source} />
            ))}
          </ol>
        </details>
      )}
      {done && (
        <p className="meta">
          {usageLine(usage)}
          {text && navigator.clipboard && <CopyButton text={text} />}
        </p>
      )}
      {failed && (
        <>
          <p>{error}</p>
          <button type="button" className="secondary retry" onClick={onRetry}>
            Try again
          </button>
        </>
      )}
    </div>
  );
}
