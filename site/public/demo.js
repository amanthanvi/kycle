// Enhances the page; everything reads and downloads without it.
(() => {
  const root = document.documentElement;
  root.classList.add("js");
  const reduceMotion = matchMedia("(prefers-reduced-motion: reduce)");

  const header = document.querySelector(".top");
  const onScroll = () => header.classList.toggle("is-stuck", scrollY > 8);
  addEventListener("scroll", onScroll, { passive: true });
  onScroll();

  // The demo switcher. Like the app, a selection change is instant: the ring moves, nothing else does.
  const figure = document.querySelector(".plate-figure");
  const panel = figure && figure.querySelector(".switcher");
  if (panel) {
    const list = panel.querySelector(".tiles");
    const tiles = [...list.querySelectorAll(".tile")];
    const status = document.getElementById("demo-status");
    const visible = () => tiles.filter((t) => t.offsetParent !== null);
    let selected = tiles.find((t) => t.classList.contains("is-selected")) || tiles[0];

    panel.tabIndex = 0;
    panel.setAttribute("role", "listbox");
    panel.setAttribute("aria-label", "Demo switcher, open windows");
    list.setAttribute("role", "presentation");
    tiles.forEach((t) => {
      t.setAttribute("role", "option");
      t.setAttribute("aria-label", `${t.querySelector(".tile-title").textContent}, ${t.dataset.app}`);
    });

    const select = (tile) => {
      if (!tile) return;
      selected.classList.remove("is-selected");
      selected.setAttribute("aria-selected", "false");
      selected = tile;
      tile.classList.add("is-selected");
      tile.setAttribute("aria-selected", "true");
      panel.setAttribute("aria-activedescendant", tile.id);
    };
    tiles.forEach((t) => t.setAttribute("aria-selected", String(t === selected)));
    select(selected);

    const step = (by) => {
      const v = visible();
      const i = Math.max(0, v.indexOf(selected));
      select(v[(i + by + v.length) % v.length]);
    };
    // Up and down pick the nearest window in the row above or below, as in the app's grid.
    const vertical = (dir) => {
      const v = visible();
      const r = selected.getBoundingClientRect();
      const cx = r.left + r.width / 2;
      const rows = v.filter((t) => {
        const b = t.getBoundingClientRect();
        return dir > 0 ? b.top >= r.bottom - 2 : b.bottom <= r.top + 2;
      });
      if (!rows.length) return step(dir);
      const edge = dir > 0 ? Math.min(...rows.map((t) => t.getBoundingClientRect().top)) : Math.max(...rows.map((t) => t.getBoundingClientRect().top));
      const row = rows.filter((t) => Math.abs(t.getBoundingClientRect().top - edge) < 4);
      row.sort((a, b) => {
        const ca = a.getBoundingClientRect(), cb = b.getBoundingClientRect();
        return Math.abs(ca.left + ca.width / 2 - cx) - Math.abs(cb.left + cb.width / 2 - cx);
      });
      select(row[0]);
    };

    panel.addEventListener("keydown", (e) => {
      if (e.metaKey || e.ctrlKey) return;
      const style = panel.dataset.style;
      const horizontal = style !== "titles";
      switch (e.key) {
        case "Tab": e.preventDefault(); step(e.shiftKey ? -1 : 1); break;
        case "ArrowRight": if (horizontal) { e.preventDefault(); step(1); } break;
        case "ArrowLeft": if (horizontal) { e.preventDefault(); step(-1); } break;
        case "ArrowDown": e.preventDefault(); horizontal ? vertical(1) : step(1); break;
        case "ArrowUp": e.preventDefault(); horizontal ? vertical(-1) : step(-1); break;
        case "Enter": e.preventDefault(); status.textContent = `${selected.querySelector(".tile-title").textContent} would come to the front.`; break;
        case "Escape": e.preventDefault(); panel.blur(); status.textContent = "Left the demo switcher."; break;
      }
    });
    list.addEventListener("pointerdown", (e) => {
      const t = e.target.closest(".tile");
      if (t) select(t);
    });

    // Controls: style, theme and accent, the choices the app offers in Settings and System Settings.
    const controls = figure.querySelector(".demo-controls");
    controls.hidden = false;
    figure.querySelector(".caption-static").hidden = true;
    figure.querySelector(".caption-live").hidden = false;
    const pageDark = matchMedia("(prefers-color-scheme: dark)");
    const radio = (group, attr, apply) => {
      const buttons = [...group.querySelectorAll("button")];
      const set = (b) => {
        buttons.forEach((x) => { x.setAttribute("aria-checked", String(x === b)); x.tabIndex = x === b ? 0 : -1; });
        apply(b.dataset[attr]);
      };
      buttons.forEach((b) => b.addEventListener("click", () => set(b)));
      group.addEventListener("keydown", (e) => {
        const i = buttons.findIndex((b) => b.getAttribute("aria-checked") === "true");
        const d = e.key === "ArrowRight" || e.key === "ArrowDown" ? 1 : e.key === "ArrowLeft" || e.key === "ArrowUp" ? -1 : 0;
        if (!d) return;
        e.preventDefault();
        const next = buttons[(i + d + buttons.length) % buttons.length];
        set(next);
        next.focus();
      });
      return { buttons, set };
    };
    const [styleGroup, themeGroup] = controls.querySelectorAll(".seg");
    const styles = radio(styleGroup, "style", (v) => {
      panel.dataset.style = v;
      if (selected.offsetParent === null) select(visible()[0]);
    });
    const themes = radio(themeGroup, "theme", (v) => { panel.dataset.theme = v; });
    radio(controls.querySelector(".swatches"), "accent", (v) => { panel.dataset.accent = v; });
    themes.buttons.forEach((b) => { b.setAttribute("aria-checked", String(b.dataset.theme === (pageDark.matches ? "dark" : "light"))); });
    themes.buttons.forEach((b) => (b.tabIndex = b.getAttribute("aria-checked") === "true" ? 0 : -1));
    styles.buttons.forEach((b) => (b.tabIndex = b.getAttribute("aria-checked") === "true" ? 0 : -1));
    controls.querySelectorAll(".swatches button").forEach((b) => (b.tabIndex = b.getAttribute("aria-checked") === "true" ? 0 : -1));

    // One authored moment: the headline's keys press themselves once and the ring follows.
    const heroKeys = Object.fromEntries([...document.querySelectorAll(".hero-title [data-key]")].map((k) => [k.dataset.key, k]));
    const play = () => {
      const at = (ms, fn) => setTimeout(fn, ms);
      const down = (k, on) => heroKeys[k] && heroKeys[k].classList.toggle("is-down", on);
      at(0, () => down("Alt", true));
      at(380, () => { down("Tab", true); step(1); });
      at(520, () => down("Tab", false));
      at(900, () => { down("Tab", true); step(1); });
      at(1040, () => down("Tab", false));
      at(1500, () => down("Alt", false));
    };
    if (!reduceMotion.matches && "IntersectionObserver" in window) {
      const io = new IntersectionObserver((entries) => {
        if (!entries[0].isIntersecting) return;
        io.disconnect();
        setTimeout(() => { if (document.activeElement !== panel) play(); }, 700);
      }, { threshold: 0.6 });
      io.observe(panel);
    }
  }

  // The shortcut card lights the row for a key pressed anywhere on the page.
  const rows = [...document.querySelectorAll(".krow")];
  const heroCaps = [...document.querySelectorAll(".hero-title [data-key]")];
  const timers = new Map();
  const light = (row) => {
    row.classList.add("is-lit");
    clearTimeout(timers.get(row));
    timers.set(row, setTimeout(() => row.classList.remove("is-lit"), 650));
  };
  const codeFor = (e) => (e.key === "Shift" ? "Shift" : e.key === "Escape" ? "Escape" : e.key === "Enter" ? "Enter" : e.key === "Tab" ? "Tab" : e.code);
  addEventListener("keydown", (e) => {
    if (e.metaKey || e.ctrlKey || e.repeat) return;
    const code = codeFor(e);
    rows.forEach((r) => { if (r.dataset.keys.split(" ").includes(code)) light(r); });
    heroCaps.forEach((k) => { if (k.dataset.key === e.key) k.classList.add("is-down"); });
  });
  addEventListener("keyup", (e) => {
    if (e.key === "Alt") rows.forEach((r) => { if (r.dataset.keys.split(" ").includes("AltUp")) light(r); });
    heroCaps.forEach((k) => { if (k.dataset.key === e.key) k.classList.remove("is-down"); });
  });
  addEventListener("blur", () => heroCaps.forEach((k) => k.classList.remove("is-down")));
})();
