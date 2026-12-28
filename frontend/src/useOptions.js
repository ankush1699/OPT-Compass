import { useEffect, useState } from "react";

// Options are kept in this browser only, if it lets us (private mode or blocked storage: they apply for this visit).
function recall(key) {
  try {
    return localStorage.getItem(key);
  } catch {
    return null;
  }
}

function useStored(key, fallback) {
  const [value, setValue] = useState(() => recall(key) ?? fallback);
  const set = (next) => {
    setValue(next);
    try {
      localStorage.setItem(key, next);
    } catch {
      /* see above */
    }
  };
  return [value, set];
}

export function useOptions() {
  const [theme, setTheme] = useStored("theme", "system");
  const [large, setLarge] = useStored("large", "0");
  const [sourcesOpen, setSourcesOpen] = useStored("sources-open", "0");

  useEffect(() => {
    const root = document.documentElement;
    if (theme === "light" || theme === "dark") root.setAttribute("data-theme", theme);
    else root.removeAttribute("data-theme");
  }, [theme]);
  useEffect(() => {
    if (large === "1") document.documentElement.setAttribute("data-large", "1");
    else document.documentElement.removeAttribute("data-large");
  }, [large]);

  return {
    theme,
    setTheme,
    large: large === "1",
    setLarge: (on) => setLarge(on ? "1" : "0"),
    sourcesOpen: sourcesOpen === "1",
    setSourcesOpen: (on) => setSourcesOpen(on ? "1" : "0"),
  };
}
