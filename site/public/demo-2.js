// Enhances the page; everything reads and downloads without it.
(() => {
  const root = document.documentElement;
  const reduceMotion = matchMedia("(prefers-reduced-motion: reduce)");
  const touch = matchMedia("(hover: none) and (pointer: coarse)");

  const header = document.querySelector(".top");
  const onScroll = () => header.classList.toggle("is-stuck", scrollY > 8);
  addEventListener("scroll", onScroll, { passive: true });
  onScroll();
  // A section reached from a link lands clear of the sticky header however tall enlarged text makes it (two rows
  // at 200% text), and no further down than that; the stylesheet's value is its estimate for a page without this.
  // Where the stylesheet stops the header sticking (a short window), its own small offset stands.
  const sticks = () => getComputedStyle(header).position === "sticky";
  const clearOfHeader = () => { root.style.scrollPaddingTop = sticks() ? `max(5rem, ${Math.round(header.getBoundingClientRect().height) + 19}px)` : ""; };
  clearOfHeader();
  if (typeof ResizeObserver === "function") new ResizeObserver(clearOfHeader).observe(header);
  addEventListener("resize", clearOfHeader); // a change of height can start or stop it sticking

  // A keycap for the status line, built the way the page writes them.
  const cap = (symbol, name) => {
    const k = document.createElement("kbd");
    k.className = "key";
    if (symbol) {
      const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
      svg.setAttribute("aria-hidden", "true");
      const use = document.createElementNS("http://www.w3.org/2000/svg", "use");
      use.setAttribute("href", `#k-${symbol}`);
      svg.append(use);
      const label = document.createElement("span");
      label.className = "sr-only";
      label.textContent = name;
      k.append(svg, label);
    } else {
      k.classList.add("key-word");
      k.textContent = name;
    }
    return k;
  };
  const OPT = () => cap("option", "Option");
  const TAB = () => cap("tab", "Tab");
  const RET = () => cap("return", "Return");
  const ESC = () => cap(null, "esc");

  // On a phone or tablet the download goes nowhere useful, so offer to send the page to a Mac first: through
  // the share sheet where there is one, or else by copying the link, and the button says which.
  const shareUrl = "https://kycle.app/";
  const hasSheet = typeof navigator.share === "function";
  const canShare = hasSheet || !!(navigator.clipboard && navigator.clipboard.writeText);
  const gets = [...document.querySelectorAll("[data-get]")];
  // Each button holds both labels with their icons, so it is as wide as the longer one whichever it shows.
  if (!hasSheet) gets.forEach((g) => g.querySelector("[data-share]").classList.add("is-copy"));
  // The stylesheet makes every Download quiet on a touch screen; what the browser can do decides only whether the
  // button is there, in the place the sentence held.
  const applyTouch = () => {
    const on = touch.matches && canShare;
    gets.forEach((g) => {
      g.querySelector("[data-share]").hidden = !on;
      if (!on) { const st = g.querySelector("[data-share-status]"); st.textContent = ""; st.classList.remove("is-shown"); }
    });
  };
  gets.forEach((g) => {
    const share = g.querySelector("[data-share]");
    const status = g.querySelector("[data-share-status]");
    // For eight seconds the button's label says how it went (as wide as its others at most, so nothing moves) and
    // screen readers hear the whole sentence from the status line, which shows on screen only when nothing was
    // copied: then it says where to go instead, over the notes under the buttons.
    const done = share.querySelector(".share-done");
    let clearing = 0;
    const reset = () => { share.classList.remove("is-done"); done.textContent = ""; status.textContent = ""; status.classList.remove("is-shown"); };
    const tell = (label, said, shown = "") => {
      reset();
      done.textContent = label;
      share.classList.add("is-done");
      const quiet = document.createElement("span");
      quiet.className = "sr-only";
      quiet.textContent = said + (shown ? " " : "");
      status.append(quiet, shown);
      status.classList.toggle("is-shown", !!shown);
      clearTimeout(clearing);
      clearing = setTimeout(reset, 8000);
    };
    share.addEventListener("click", async () => {
      clearTimeout(clearing);
      reset();
      let shareFailed = false;
      if (hasSheet) {
        try {
          await navigator.share({ title: "Kycle", text: "Kycle, a free window switcher for macOS", url: shareUrl });
          return;
        } catch (e) {
          if (e && e.name === "AbortError") return; // the visitor closed the share sheet
          shareFailed = true;
        }
      }
      try {
        await navigator.clipboard.writeText(shareUrl);
        if (shareFailed) tell("Link copied instead", "Sharing failed. The link is copied. Send it to your Mac.");
        else tell("Link copied", "Link copied. Send it to your Mac.");
      } catch (e) {
        if (hasSheet) tell("Couldn’t send the link", "Couldn’t send the link.", "On your Mac, go to kycle.app.");
        else tell("Couldn’t copy the link", "Couldn’t copy the link.", "On your Mac, go to kycle.app.");
      }
    });
  });
  applyTouch();
  touch.addEventListener("change", applyTouch);

  // The demo: a small desktop with the switcher over it. Like the app, nothing animates: the panel appears
  // 100 ms after the chord, the ring jumps, and on release the chosen window is simply in front.
  const demo = document.querySelector(".demo");
  const plate = demo && demo.querySelector(".plate");
  if (plate) {
    // If the script was slow enough that the page already shows its still picture (styles-2.css), the demo starts
    // from that picture: the switcher stays open where it is, and the intro is skipped for this visit.
    const late = getComputedStyle(plate.querySelector(".stage")).visibility === "visible";
    const panel = plate.querySelector(".switcher");
    const list = panel.querySelector(".tiles");
    const hit = plate.querySelector(".desk-hit");
    const pill = hit.querySelector(".pill");
    const bar = demo.querySelector(".demo-bar");
    const status = plate.querySelector(".demo-status");
    const iconsTitle = panel.querySelector(".icons-title");
    const hero = document.querySelector(".hero");
    const tiles = [...list.querySelectorAll(".tile")];
    const desk = new Map([...plate.querySelectorAll(".dwin")].map((w) => [w.dataset.win, w]));
    const titleOf = (t) => t.querySelector(".tile-title").textContent;
    const heroKeys = Object.fromEntries([...document.querySelectorAll(".hero-title [data-key]")].map((k) => [k.dataset.key, k]));
    const press = (key, down) => heroKeys[key] && heroKeys[key].classList.toggle("is-down", down);

    let order = tiles.map((t) => t.dataset.win);
    let selected = tiles.find((t) => t.classList.contains("is-selected")) || tiles[1];
    let state = "open";
    let mode = "pointer";
    let holding = false;
    let showTimer = 0;
    let returnFocus = null;
    let plainTabSeen = false;
    // During ⌥⇥ focus stays where it was, outside the window list, so the selected window is read out from here.
    const chordLive = document.createElement("div"); // no role, so it adds nothing to the page while empty
    chordLive.className = "sr-only";
    chordLive.setAttribute("aria-live", "polite");
    status.after(chordLive); // inside the plate: the figure's caption stays its last child
    let intro = [];

    list.tabIndex = 0;
    list.setAttribute("role", "listbox");
    list.setAttribute("aria-label", "Open windows in the demo switcher");
    list.setAttribute("aria-describedby", "demo-status");
    tiles.forEach((t) => {
      t.setAttribute("role", "option");
      t.setAttribute("aria-label", `${titleOf(t)}, ${t.dataset.app}`);
    });

    const visible = () => [...list.children].filter((t) => t.offsetParent !== null);

    // The selected window's title, whole: under its icon in App Icons, and in Thumbnails, where a narrow panel cuts
    // the title short, along the bottom edge of the selected window's picture, where it covers no other title.
    const placeIconsTitle = () => {
      if (state !== "open") return;
      const own = selected.querySelector(".tile-title");
      const cut = panel.dataset.style === "thumbnails" && own.scrollWidth > own.clientWidth + 0.5;
      iconsTitle.classList.toggle("is-cut", cut);
      if (panel.dataset.style !== "app-icons" && !cut) return;
      iconsTitle.textContent = titleOf(selected);
      const p = panel.getBoundingClientRect();
      const w = iconsTitle.offsetWidth;
      const pad = parseFloat(getComputedStyle(panel).fontSize) * 0.9;
      const fit = (x) => Math.min(Math.max(x, pad), p.width - pad - w);
      if (cut) {
        const r = selected.getBoundingClientRect(), t = selected.querySelector(".thumb").getBoundingClientRect();
        iconsTitle.style.left = `${fit(r.left - p.left + r.width / 2 - w / 2)}px`;
        iconsTitle.style.top = `${t.bottom - p.top - iconsTitle.offsetHeight - pad / 3}px`;
        return;
      }
      const r = selected.getBoundingClientRect();
      iconsTitle.style.left = `${fit(r.left - p.left + r.width / 2 - w / 2)}px`;
      // Centred in the lane under the selected icon's row.
      const lane = parseFloat(getComputedStyle(list).rowGap) || 0;
      iconsTitle.style.top = `${r.bottom - p.top + Math.max(2, (lane - iconsTitle.offsetHeight) / 2)}px`;
    };

    const select = (tile) => {
      if (!tile) return;
      selected.classList.remove("is-selected");
      selected.setAttribute("aria-selected", "false");
      selected = tile;
      tile.classList.add("is-selected");
      tile.setAttribute("aria-selected", "true");
      list.setAttribute("aria-activedescendant", tile.id);
      if (holding) chordLive.textContent = titleOf(tile);
      placeIconsTitle();
    };
    tiles.forEach((t) => t.setAttribute("aria-selected", String(t === selected)));
    select(selected);

    // A window's title is hidden where a window above it, the open panel, the capsule or the edge of the desktop
    // covers any of it, so the desktop never shows a title cut mid-word. Nothing is above the front window.
    const meets = (a, b) => a.left < b.right && a.right > b.left && a.top < b.bottom && a.bottom > b.top;
    const within = (a, b) => b.left >= a.left - 0.5 && b.right <= a.right + 0.5 && b.top >= a.top - 0.5 && b.bottom <= a.bottom + 0.5;
    const stage = plate.querySelector(".stage");
    const markCovered = () => {
      const wins = [...desk.values()];
      const open = plate.dataset.state === "open" ? panel.getBoundingClientRect() : null;
      const capsule = !open && !hit.hidden ? pill.getBoundingClientRect() : null;
      const edge = stage.getBoundingClientRect();
      for (const w of wins) {
        const t = w.querySelector(".wt");
        const r = t.getBoundingClientRect();
        const z = +w.style.zIndex || 0;
        const behind = !w.classList.contains("is-front");
        const above = behind && wins.some((o) => o !== w && (+o.style.zIndex || 0) > z && meets(o.getBoundingClientRect(), r));
        t.classList.toggle("is-covered", (open && meets(open, r)) || (behind && capsule && meets(capsule, r)) || !within(edge, r) || above);
      }
    };

    // Most recently used first, as the app orders them; the first one is the window in front.
    const applyOrder = () => {
      order.forEach((id, i) => {
        list.append(tiles.find((t) => t.dataset.win === id));
        const w = desk.get(id);
        w.style.zIndex = String(order.length - i);
        w.classList.toggle("is-front", i === 0);
      });
      markCovered();
    };
    applyOrder();

    const say = (parts, live = true) => {
      status.setAttribute("aria-live", live ? "polite" : "off");
      const line = document.createElement("span");
      line.append(...parts.map((p) => (typeof p === "function" ? p() : p)));
      status.replaceChildren(line);
    };
    const openLine = () => {
      // During the intro the page holds the keys, so the line describes rather than instructs; on a touch
      // screen, where nobody is holding keys, it says where the keys would be held.
      if (mode === "intro") return touch.matches ? ["On a Mac you hold ", OPT, ", and each ", TAB, " selects the next window."] : [OPT, " is held. Each ", TAB, " selects the next window; letting go switches to it."];
      // Opened by the chord, it says what the keys do, on a touch screen with a keyboard too.
      if (mode === "chord") return ["Press ", TAB, " to move along, and let go of ", OPT, " to switch."];
      // The keys work only while the window list has focus, so they are offered only then; on a touch screen,
      // only when a keyboard put focus there (a tap on the capsule focuses the list too).
      if (document.activeElement === list && (!touch.matches || !list.classList.contains("is-pointer"))) return ["Click a window, or use the arrow keys. ", RET, " switches, ", ESC, " closes."];
      if (touch.matches) return ["Tap a window to switch to it."];
      return ["Click a window to switch to it."];
    };
    const frontLine = (title) => [`“${title}” is in front.`];

    // The real chord: ⌥ held and ⇥ pressed, only while the demo is on screen and focus is not somewhere
    // else on the page. Plain Tab always moves focus; after the first plain Tab the page stops answering
    // ⌥⇥ too, because Safari uses it to move between links. On screen means the middle of the capsule, where its
    // keycaps sit, in view below the header, or 40% of the plate in view. While no capsule is drawn (the switcher
    // open, as it starts with reduced motion) the status line stands in for it. Never on a touch screen, where
    // the capsule shows no keycaps: a keyboard attached to one keeps ⌥⇥ for the browser.
    const seenShare = () => {
      const r = plate.getBoundingClientRect();
      return (Math.min(r.bottom, innerHeight) - Math.max(r.top, 0)) / r.height;
    };
    const lineSeen = () => {
      const p = pill.getBoundingClientRect();
      const r = p.height ? p : status.getBoundingClientRect();
      const middle = (r.top + r.bottom) / 2;
      return middle > Math.max(0, header.getBoundingClientRect().bottom) && middle < innerHeight;
    };
    const chordAllowed = () => {
      const a = document.activeElement;
      return !touch.matches && !plainTabSeen && (!a || a === document.body || hero.contains(a)) && (lineSeen() || seenShare() >= 0.4);
    };

    // While the switcher is closed, a capsule in the status line invites a try: the chord on a keyboard, a tap on touch.
    // It shows the chord's keycaps exactly when the page answers the chord (never on a touch screen). Their room is
    // kept when they go (styles-2.css), so the capsule keeps its size and place.
    const pillKeys = pill.querySelector(".pill-keys");
    const pillText = pill.querySelector(".pill-text");
    const applyPill = () => {
      const keys = chordAllowed();
      if (pillKeys.hidden === keys) pillKeys.hidden = !keys;
      const text = touch.matches ? "Tap to open the switcher" : "Try it";
      if (pillText.textContent !== text) pillText.textContent = text;
      if (touch.matches) pill.removeAttribute("aria-label");
      else if (pill.getAttribute("aria-label") !== "Try it: open the switcher") pill.setAttribute("aria-label", "Try it: open the switcher");
    };
    applyPill();
    // Scrolling, a resize and focus moving decide whether the chord is answered, so the keycaps follow them.
    let pillFrame = 0;
    const followPill = () => { if (!pillFrame) pillFrame = requestAnimationFrame(() => { pillFrame = 0; applyPill(); }); };
    addEventListener("scroll", followPill, { passive: true });
    addEventListener("resize", followPill);
    addEventListener("focusin", followPill);
    addEventListener("focusout", followPill);

    const show = (how, quiet = false) => {
      mode = how;
      state = "open";
      plate.dataset.state = "open";
      hit.hidden = true;
      placeIconsTitle();
      markCovered();
      if (how !== "intro" && !quiet) say(openLine());
    };
    // When the switcher closes, the capsule comes back 600 ms later, so a window that came to the front is seen
    // first (with keyboard focus on it, the capsule shows at once).
    let pillTimer = 0;
    const hide = (wait = true) => {
      state = "closed";
      clearTimeout(pillTimer);
      hit.classList.toggle("is-waiting", wait);
      if (wait) pillTimer = setTimeout(() => hit.classList.remove("is-waiting"), 600);
      holding = false;
      clearTimeout(showTimer);
      const listHadFocus = document.activeElement === list;
      chordLive.textContent = "";
      plate.dataset.state = "closed";
      // Once the visitor has used the switcher, the desktop is drawn as it is, pictures or not.
      if (plate.classList.contains("is-chosen")) plate.classList.add("has-desk");
      hit.hidden = false;
      markCovered();
      if (listHadFocus) {
        let back = returnFocus && returnFocus.isConnected && returnFocus.offsetParent !== null ? returnFocus : pill;
        // Opened from a style or accent, focus goes back to the one that is checked now.
        if (back.getAttribute("role") === "radio") back = back.parentElement.querySelector('[aria-checked="true"]') || back;
        back.focus({ preventScroll: true });
        requestAnimationFrame(() => keepClear(back)); // after the status line has its new words (and height)
      }
    };
    // Focus handed back on closing lands where the sticky header can't cover it, scrolling only as far as needed.
    const keepClear = (el) => {
      const r = el.getBoundingClientRect();
      const top = Math.max(0, header.getBoundingClientRect().bottom) + 8, bottom = innerHeight - 8; // a header that scrolled away covers nothing
      const by = r.top < top ? r.top - top : r.bottom > bottom ? Math.min(r.bottom - bottom, r.top - top) : 0;
      if (by) scrollBy({ top: by });
    };
    const switchTo = (tile, quiet = false) => {
      const id = tile.dataset.win;
      order = [id, ...order.filter((x) => x !== id)];
      applyOrder();
      hide();
      // Only a switch the visitor made is reported; the intro's own switch leaves the line empty, since the window in
      // front shows itself.
      say(quiet ? [] : frontLine(titleOf(tile)), !quiet);
    };
    const cancel = () => {
      hide();
      say(["Closed without switching."]);
    };
    // Opening selects the window behind the front one, as ⌥⇥ does.
    const selectSecond = () => { const v = visible(); select(v[1] || v[0]); };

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
      const tops = rows.map((t) => t.getBoundingClientRect().top);
      const edge = dir > 0 ? Math.min(...tops) : Math.max(...tops);
      const row = rows.filter((t) => Math.abs(t.getBoundingClientRect().top - edge) < 4);
      const dist = (t) => { const b = t.getBoundingClientRect(); return Math.abs(b.left + b.width / 2 - cx); };
      row.sort((a, b) => dist(a) - dist(b));
      select(row[0]);
    };
    const arrow = (key) => {
      const grid = panel.dataset.style !== "titles";
      if (key === "ArrowRight") return grid ? step(1) : undefined;
      if (key === "ArrowLeft") return grid ? step(-1) : undefined;
      if (key === "ArrowDown") return grid ? vertical(1) : step(1);
      if (key === "ArrowUp") return grid ? vertical(-1) : step(-1);
    };

    // One authored moment: the headline's keys press themselves and the switch completes, once, on load.
    let introPlanned = 0;
    let leadIn = false;
    let introDone = reduceMotion.matches; // with reduced motion there is no intro
    const stopIntro = () => {
      if (!introDone || intro.length) hit.classList.remove("is-waiting"); // the visitor cancelled it: the capsule comes back
      introDone = true;
      clearTimeout(introPlanned);
      leadIn = false;
      if (!intro.length) return;
      intro.forEach(clearTimeout);
      intro = [];
      press("Alt", false);
      press("Tab", false);
      if (state === "open") { mode = "pointer"; say(openLine()); }
    };
    const playIntro = () => {
      const at = (ms, fn) => intro.push(setTimeout(fn, ms));
      at(0, () => { press("Alt", true); press("Tab", true); selectSecond(); mode = "intro"; say(openLine(), false); });
      at(100, () => show("intro"));
      at(160, () => press("Tab", false));
      at(800, () => { press("Tab", true); step(1); });
      at(960, () => press("Tab", false));
      at(1500, () => { press("Tab", true); step(1); });
      at(1660, () => press("Tab", false));
      at(2400, () => { intro = []; introDone = true; press("Alt", false); switchTo(selected, true); });
    };

    // A new chord starts from the window behind the front one, even if the panel is already open, as it is
    // with reduced motion: that panel is a preview, not a chord in progress.
    const startChord = () => { const v = visible(); select(v[1] || v[0]); };
    const chordTab = () => {
      stopIntro();
      plate.classList.add("is-chosen"); // the switcher shows at once, even before the desktop's pictures are in
      // Each step, and the opening, brings the selected window into view if it isn't (a short phone's screen can
      // end above the switcher's first row or the next), scrolling only as far as needed.
      if (holding) { step(1); if (state === "open") keepClear(selected); return; }
      holding = true;
      startChord();
      if (state === "open") { mode = "chord"; say(openLine()); keepClear(selected); return; }
      clearTimeout(showTimer);
      showTimer = setTimeout(() => { if (holding) { show("chord"); keepClear(selected); } }, 100);
    };

    addEventListener("keydown", (e) => {
      if (e.metaKey || e.ctrlKey) return;
      if (e.key === "Tab") {
        // With ⇧ held as well, ⇥ does nothing, as in the app: ⌥⇧⇥ is not the "next window" shortcut, and
        // stepping back is ⇧ on its own (below).
        if (e.altKey && (holding || chordAllowed())) { e.preventDefault(); if (!e.shiftKey) chordTab(); return; }
        if (!e.altKey && !plainTabSeen) { plainTabSeen = true; applyPill(); }
        return;
      }
      if (holding) {
        // ⇧ on its own selects the previous window, as in the app, and repeats while held.
        if (e.key === "Shift") { if (state === "open") { step(-1); keepClear(selected); } return; }
        if (e.key.startsWith("Arrow")) { e.preventDefault(); if (state === "open") { arrow(e.key); keepClear(selected); } return; }
        if (e.key === "Enter") { e.preventDefault(); switchTo(selected); return; }
        if (e.key === "Escape") { e.preventDefault(); cancel(); return; }
        return;
      }
      if (e.key === "Escape" && state === "open" && demo.contains(document.activeElement)) { e.preventDefault(); stopIntro(); cancel(); }
    });
    addEventListener("keyup", (e) => {
      if (e.key !== "Alt" || !holding) return;
      holding = false;
      clearTimeout(showTimer);
      switchTo(selected);
    });
    addEventListener("blur", () => { if (holding) cancel(); });

    list.addEventListener("keydown", (e) => {
      if (list.classList.contains("is-pointer")) { list.classList.remove("is-pointer"); refreshLine(); }
      if (holding || e.metaKey || e.ctrlKey || e.altKey) return;
      if (e.key.startsWith("Arrow")) { e.preventDefault(); stopIntro(); arrow(e.key); keepClear(selected); }
      else if (e.key === "Home" || e.key === "End") { e.preventDefault(); const v = visible(); select(e.key === "Home" ? v[0] : v[v.length - 1]); keepClear(selected); }
      else if (e.key === "Enter" || e.key === " ") { e.preventDefault(); stopIntro(); switchTo(selected); }
    });

    // Pointer and touch act on click, so a swipe that starts on a window scrolls the page instead.
    plate.addEventListener("click", (e) => {
      if (e.target.closest(".desk-hit")) {
        stopIntro();
        returnFocus = pill;
        selectSecond();
        // The list takes focus at once, so the line is written for it (the list reads it as its description).
        // Opened by a click or a tap (not Return on the capsule), it shows no focus ring until a key is pressed.
        show("pointer", true);
        list.classList.toggle("is-pointer", e.detail > 0);
        list.focus({ preventScroll: true });
        say(openLine(), false);
        // Then, once the line has its new words (and height), the whole panel is brought into view if it isn't, by the
        // least scroll, its top under the header if it is taller than the room (on a phone's first screen the capsule
        // opens a panel that runs below the fold). The selected window is in its first row, so it shows too; one scroll
        // only, since a second smooth scroll started in the same frame would replace the first.
        requestAnimationFrame(() => keepClear(panel));
        return;
      }
      if (state !== "open") return;
      const t = e.target.closest(".tile");
      if (t) { stopIntro(); select(t); switchTo(t); return; }
      if (!e.target.closest(".switcher")) { stopIntro(); cancel(); }
    });
    plate.addEventListener("pointerdown", stopIntro);
    // Any key, keyboard focus inside the demo, or a pointer anywhere while the intro plays ends it for good, so
    // it never changes the selection, switches or moves focus under the visitor.
    addEventListener("keydown", (e) => { if (e.isTrusted) stopIntro(); }, true);
    demo.addEventListener("focusin", stopIntro);
    addEventListener("pointerdown", () => { if (intro.length) stopIntro(); }, true);
    // A click anywhere during the 1.2 s before it starts cancels it too (a swipe to scroll does not).
    addEventListener("click", () => { if (leadIn) stopIntro(); }, true);

    // The app's own choices: style and accent. Changing one shows the switcher, so the change is visible.
    const radio = (group, attr, apply) => {
      const buttons = [...group.querySelectorAll("button")];
      const set = (b) => {
        buttons.forEach((x) => { x.setAttribute("aria-checked", String(x === b)); x.tabIndex = x === b ? 0 : -1; });
        apply(b.dataset[attr]);
        stopIntro();
        plate.classList.add("is-chosen"); // shown even if the desktop's pictures are still on their way
        if (state !== "open") { returnFocus = b; selectSecond(); show("pointer"); }
        if (selected.offsetParent === null) selectSecond();
        placeIconsTitle();
        markCovered(); // the panel's size changes with the style
      };
      buttons.forEach((b) => {
        b.tabIndex = b.getAttribute("aria-checked") === "true" ? 0 : -1;
        b.addEventListener("click", () => set(b));
      });
      group.addEventListener("keydown", (e) => {
        const d = e.key === "ArrowRight" || e.key === "ArrowDown" ? 1 : e.key === "ArrowLeft" || e.key === "ArrowUp" ? -1 : 0;
        if (!d) return;
        e.preventDefault();
        const i = buttons.findIndex((b) => b.getAttribute("aria-checked") === "true");
        const next = buttons[(i + d + buttons.length) % buttons.length];
        set(next);
        next.focus();
      });
    };
    radio(bar.querySelector(".seg"), "style", (v) => { panel.dataset.style = v; });
    radio(bar.querySelector(".swatches"), "accent", (v) => { panel.dataset.accent = v; });

    // A narrower plate shows fewer windows; keep the selection on one that is still there.
    const keepSelectionShown = () => { if (selected.offsetParent === null) selectSecond(); };
    new ResizeObserver(() => {
      keepSelectionShown();
      placeIconsTitle();
      markCovered();
      followPill();
    }).observe(plate);
    // A rotation or a resize to another width can carry the focused capsule, or the selected window of the focused
    // list, under the header or off the screen. Only the width counts: a phone's toolbar collapsing as the page
    // scrolls changes the height, and that must not pull the page back.
    let lastWidth = innerWidth;
    addEventListener("resize", () => {
      if (innerWidth === lastWidth) return;
      lastWidth = innerWidth;
      const a = document.activeElement;
      // The selection moves first if its window is no longer shown, so the scroll is worked out for the one that is.
      if (a === pill || a === list) requestAnimationFrame(() => { if (a === list) keepSelectionShown(); keepClear(a === list ? selected : pill); });
    });

    const refreshLine = () => { applyPill(); if (!holding && !intro.length && state === "open") say(openLine(), false); };
    touch.addEventListener("change", refreshLine);
    // Focus moving into or out of the window list changes which keys work, so the line follows it.
    list.addEventListener("focus", refreshLine);
    list.addEventListener("blur", () => { list.classList.remove("is-pointer"); refreshLine(); });

    // Until the desktop's pictures are in, the line says so; then, unless the visitor has already changed it, it
    // says how to use the switcher if it is open, and nothing while it is closed (the window in front shows itself,
    // and the line would only label the picture).
    const LOADING = "Loading the demo…";
    const restLine = () => (state === "open" ? openLine() : []);
    if (late) {
      introDone = true;
      plate.classList.add("is-chosen", "has-desk"); // the still's desktop stays drawn, pictures or not
      show("pointer", true);
      say(openLine(), false);
    } else {
      if (reduceMotion.matches) show("pointer", true);
      else hide(false);
      say([LOADING], false);
    }

    // The desktop is shown only once its pictures have decoded (or after 6 s, whatever arrived), and the intro
    // starts 1.2 s after the plate is ready and in view (half of it; on plates of 600px or less, where the
    // switcher fills the plate, 95%), once, unless the visitor has already used the demo. It is checked again
    // as it starts, and the intro stops where it is if less than half the plate stays in view.
    const pictures = [...plate.querySelectorAll(".dwin img")].map((img) => (img.decode ? img.decode() : Promise.resolve()).catch(() => {}));
    const fonts = document.fonts && document.fonts.ready ? document.fonts.ready : Promise.resolve();
    Promise.race([Promise.all([...pictures, fonts]), new Promise((r) => setTimeout(r, 6000))]).then(() => {
      plate.classList.add("is-ready");
      markCovered();
      if (status.textContent === LOADING) say(restLine(), false);
      if (introDone || reduceMotion.matches) return;
      const need = () => (plate.offsetWidth <= 600 ? 0.95 : 0.5);
      if (state === "closed" && seenShare() >= need()) hit.classList.add("is-waiting"); // before the observer's first report
      const io = new IntersectionObserver((entries) => {
        const e = entries[entries.length - 1];
        if (intro.length) { if (!e.isIntersecting || e.intersectionRatio < 0.5) stopIntro(); return; }
        clearTimeout(introPlanned);
        const wasLeadIn = leadIn;
        leadIn = false;
        if (introDone) { io.disconnect(); return; }
        // The plate left the view, so the intro is off for now and a capsule held back for it comes back. A lead-in
        // that only restarts (the plate crossed a threshold but stays in view) keeps it held back.
        if (!e.isIntersecting || e.intersectionRatio < need()) { if (wasLeadIn) hit.classList.remove("is-waiting"); return; }
        // A capsule already showing stays through the lead-in and goes when the intro opens the switcher; one not
        // drawn yet (the plate was in view at load, above) waits until after the intro.
        leadIn = true;
        introPlanned = setTimeout(() => {
          leadIn = false;
          const go = !(introDone || state !== "closed" || holding || reduceMotion.matches) && seenShare() >= need() - 0.01;
          if (!go) hit.classList.remove("is-waiting");
          if (introDone || state !== "closed" || holding || reduceMotion.matches) { io.disconnect(); return; }
          if (!go) return;
          introDone = true;
          playIntro();
        }, 1200);
      }, { threshold: [0, 0.5, 0.95, 1] });
      io.observe(plate);
    });
    reduceMotion.addEventListener("change", () => {
      stopIntro();
      if (reduceMotion.matches && state === "closed") {
        // The capsule goes as the switcher opens; if it had keyboard focus, the list that opens takes it.
        const hadFocus = document.activeElement === pill;
        show("pointer");
        if (hadFocus) { returnFocus = pill; list.classList.remove("is-pointer"); list.focus({ preventScroll: true }); }
        say(openLine(), false);
        // Then, once the line has its new words (and height), the panel is brought into view as from the capsule.
        if (hadFocus) requestAnimationFrame(() => { if (document.activeElement === list) keepClear(panel); });
      }
    });
  }

  // The shortcut card lights the row for a key pressed anywhere on the page, for as long as it is held.
  const rows = [...document.querySelectorAll(".krow")];
  const heroCaps = [...document.querySelectorAll(".hero-title [data-key]")];
  // Each lit row has its own entry and timer: a new press replaces the entry, and a timer clears its row only
  // if its entry is still the current one, so a row always goes out and a newer press is never cut short.
  const lit = new Map();
  const codeFor = (e) => {
    // ⌥⇧⇥ does nothing in the app (or the demo), so it lights no row.
    if (e.key === "Tab") return e.altKey && !e.shiftKey ? "AltTab" : "";
    if (e.key === "Shift" || e.key === "Escape" || e.key === "Enter") return e.key;
    return e.code;
  };
  const rowsFor = (code) => rows.filter((r) => code && r.dataset.keys.split(" ").includes(code));
  const on = (code) => rowsFor(code).forEach((r) => {
    const was = lit.get(r);
    if (was) clearTimeout(was.timer);
    r.classList.add("is-lit");
    lit.set(r, { since: performance.now(), timer: 0 });
  });
  const off = (code, hold = 0) => rowsFor(code).forEach((r) => {
    const entry = lit.get(r);
    if (!entry) return;
    clearTimeout(entry.timer);
    entry.timer = setTimeout(() => {
      if (lit.get(r) !== entry) return;
      r.classList.remove("is-lit");
      lit.delete(r);
    }, Math.max(0, Math.ceil(hold - (performance.now() - entry.since))));
  });
  const held = new Map();
  // Letting go of ⌥ switches only after ⌥⇥ in the same hold, and not after esc closed the switcher, so only then
  // does it light the row it shares with Return.
  let switching = false;
  addEventListener("keydown", (e) => {
    if (e.metaKey || e.ctrlKey) return;
    heroCaps.forEach((k) => { if (k.dataset.key === e.key) k.classList.add("is-down"); });
    if (e.repeat) return;
    const code = codeFor(e);
    if (e.key === "Alt" || e.key === "Escape") switching = false;
    else if (code === "AltTab") switching = true;
    held.set(e.code, code);
    on(code);
  });
  addEventListener("keyup", (e) => {
    heroCaps.forEach((k) => { if (k.dataset.key === e.key) k.classList.remove("is-down"); });
    off(held.get(e.code) || codeFor(e), 280);
    held.delete(e.code);
    if (e.key === "Alt") { if (switching) { on("AltUp"); off("AltUp", 650); } switching = false; }
  });
  addEventListener("blur", () => {
    heroCaps.forEach((k) => k.classList.remove("is-down"));
    rows.forEach((r) => r.classList.remove("is-lit"));
    lit.forEach((entry) => clearTimeout(entry.timer));
    lit.clear();
    held.clear();
    switching = false;
  });

  // Smooth scrolling starts a frame after the page has loaded, once the browser has jumped to any section named
  // in the address, so arriving there never scrolls the whole page past the visitor.
  const settled = () => requestAnimationFrame(() => root.classList.add("is-loaded"));
  if (document.readyState === "complete") settled(); else addEventListener("load", settled, { once: true });

  // Last, once everything above has run: the page's own styles stop holding the demo back, and a still picture
  // shown in its place gives way to the live demo.
  root.classList.add("js");
})();
