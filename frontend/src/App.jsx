import { useRef } from "react";
import Chat from "./Chat.jsx";
import Header from "./Header.jsx";
import Sections from "./Sections.jsx";
import { useChat } from "./useChat.js";
import { useOptions } from "./useOptions.js";

export default function App() {
  const options = useOptions();
  const chat = useChat();
  const boxRef = useRef(null);

  return (
    <>
      <a className="skip" href="#ask">
        Skip to the chat
      </a>
      <Header
        options={options}
        onClear={() => {
          chat.clear();
          boxRef.current?.focus();
        }}
      />
      <main>
        <section id="ask" className="ask" aria-label="Ask a question">
          <div className="ask-inner">
            <div className="ask-head">
              <p className="eyebrow">F-1 · OPT · STEM OPT</p>
              <h1>Get answers from the regulation itself</h1>
              <p className="lede">
                Every answer cites the text of 8 CFR 214.2(f) and the 2016 STEM OPT rule. If the sources don't say, it tells you so.
              </p>
            </div>
            <Chat chat={chat} sourcesOpen={options.sourcesOpen} boxRef={boxRef} />
            <a className="scroll-cue" href="#how">
              How it works ↓
            </a>
          </div>
        </section>
        <Sections />
      </main>
      <footer className="site-foot">
        <div className="wrap">
          <p>
            General information, not legal advice. Not affiliated with DHS, ICE, SEVP or USCIS. Answers are written by a free-tier
            Gemini model and can be wrong; check the cited text. Free-tier prompts may be used by Google.
          </p>
          <p>This site counts visits and questions without cookies or third-party scripts, and does not store question text or IP addresses.</p>
        </div>
      </footer>
    </>
  );
}
