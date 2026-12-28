import { useEffect, useRef, useState } from "react";

const LINKS = [
  ["ask", "Ask"],
  ["how", "How it works"],
  ["covers", "What it covers"],
  ["faq", "FAQ"],
  ["resources", "Official sources"],
  ["about", "About"],
];
const THEMES = [
  ["system", "Match my device"],
  ["light", "Light"],
  ["dark", "Dark"],
];

export default function Header({ options, onClear }) {
  const [menuOpen, setMenuOpen] = useState(false);
  const panel = useRef(null);

  useEffect(() => {
    const closePanel = (event) => {
      if (panel.current?.open && !panel.current.contains(event.target)) panel.current.open = false;
    };
    const onKey = (event) => {
      if (event.key !== "Escape") return;
      if (panel.current) panel.current.open = false;
      setMenuOpen(false);
    };
    document.addEventListener("click", closePanel);
    document.addEventListener("keydown", onKey);
    return () => {
      document.removeEventListener("click", closePanel);
      document.removeEventListener("keydown", onKey);
    };
  }, []);

  return (
    <header className="site">
      <div className="bar">
        <a className="brand" href="#ask" aria-label="OPT Compass, home">
          <img src={`${import.meta.env.BASE_URL}logo.svg`} alt="" width="32" height="32" />
          <span>OPT Compass</span>
        </a>
        <button type="button" className="icon-btn menu-btn" aria-expanded={menuOpen} aria-controls="nav" onClick={() => setMenuOpen(!menuOpen)}>
          Menu
        </button>
        <nav id="nav" className={menuOpen ? "nav open" : "nav"} aria-label="Main">
          {LINKS.map(([id, label]) => (
            <a key={id} href={`#${id}`} onClick={() => setMenuOpen(false)}>
              {label}
            </a>
          ))}
        </nav>
        <details className="options" ref={panel}>
          <summary className="icon-btn">Options</summary>
          <div className="panel">
            <fieldset>
              <legend>Theme</legend>
              {THEMES.map(([value, label]) => (
                <label key={value}>
                  <input type="radio" name="theme" value={value} checked={options.theme === value} onChange={() => options.setTheme(value)} /> {label}
                </label>
              ))}
            </fieldset>
            <label className="check">
              <input type="checkbox" checked={options.sourcesOpen} onChange={(event) => options.setSourcesOpen(event.target.checked)} /> Open the
              source list under each answer
            </label>
            <label className="check">
              <input type="checkbox" checked={options.large} onChange={(event) => options.setLarge(event.target.checked)} /> Larger text
            </label>
            <button
              type="button"
              className="secondary"
              onClick={() => {
                panel.current.open = false;
                onClear();
              }}
            >
              Clear this conversation
            </button>
          </div>
        </details>
      </div>
    </header>
  );
}
