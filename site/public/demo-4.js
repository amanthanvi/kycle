// Enhances the page; everything reads and downloads without it.
(() => {
  const root = document.documentElement;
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

  const openLinkedAnswer = (hash) => {
    const target = document.getElementById(hash.slice(1));
    if (target?.matches(".about details")) target.open = true;
  };
  openLinkedAnswer(location.hash);
  addEventListener("hashchange", () => openLinkedAnswer(location.hash));
  // A second visit to the same fragment won't fire hashchange.
  header.querySelector('a[href="#privacy"]').addEventListener("click", (event) => {
    openLinkedAnswer(event.currentTarget.hash);
  });

  const watch = document.querySelector(".watch");
  const film = document.querySelector(".film");
  if (watch && film && typeof film.showModal === "function") {
    const player = film.querySelector("video");
    const message = film.querySelector(".film-error");
    watch.setAttribute("aria-haspopup", "dialog");
    film.hidden = false;
    watch.addEventListener("click", (event) => {
      if (event.ctrlKey || event.metaKey || event.shiftKey || event.altKey || event.button !== 0) return;
      event.preventDefault();
      // A pointer click in Safari can leave focus in the demo when the dialog records its return target.
      watch.focus({ preventScroll: true });
      film.showModal();
      message.hidden = true;
      player.poster = "/img/film-3.webp";
      player.src = watch.href;
      player.play().catch((error) => {
        // Playback restrictions leave the native play button available.
        if (film.open && error.name !== "NotAllowedError" && error.name !== "AbortError") message.hidden = false;
      });
    });
    player.addEventListener("error", () => { message.hidden = !film.open; });
    const isOutside = ({ target, clientX: x, clientY: y }) => {
      if (target !== film) return false;
      const box = film.getBoundingClientRect();
      return x < box.left || x > box.right || y < box.top || y > box.bottom;
    };
    // Selecting the credit can end outside the film, so a click there counts only if it also began there.
    let pressedOutside = false;
    film.addEventListener("pointerdown", (event) => { pressedOutside = isOutside(event); });
    film.addEventListener("click", (event) => { if (pressedOutside && isOutside(event)) film.close(); });
    film.addEventListener("close", () => {
      if (film.open) return;
      player.pause();
      player.removeAttribute("src");
      player.load();
    });
  }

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
  const S = () => cap(null, "S");
  const UP = () => cap("up", "Up");
  const DOWN = () => cap("down", "Down");
  const RET = () => cap("return", "Return");
  const ESC = () => cap(null, "esc");

  // Keep the Mac link available on phones even without a native share sheet.
  const shareUrl = "https://kycle.app/";
  const hasSheet = typeof navigator.share === "function";
  const canShare = hasSheet || !!(navigator.clipboard && navigator.clipboard.writeText);
  const gets = [...document.querySelectorAll("[data-get]")];
  if (!hasSheet) gets.forEach((g) => g.querySelector("[data-share]").classList.add("is-copy"));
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
    // Keep each label no wider than "Copy link for your Mac"; see .share-done and .share-status in the stylesheet.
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
    const field = plate.querySelector(".demo-search");
    const search = field.querySelector("input");
    const clear = field.querySelector("button");
    const empty = panel.querySelector(".demo-empty");

    let selected = null;
    let state = "open";
    let holding = false;
    let showTimer = 0;
    let returnFocus = null;
    let plainTabSeen = false;
    // During ⌥⇥ focus stays where it was, outside the window list, so the selected window is read out from here.
    const chordLive = document.createElement("div"); // no role, so it adds nothing to the page while empty
    chordLive.className = "sr-only";
    chordLive.setAttribute("aria-live", "polite");
    status.after(chordLive);

    list.tabIndex = 0;
    list.setAttribute("role", "listbox");
    list.setAttribute("aria-label", "Open windows in the demo switcher");
    list.setAttribute("aria-describedby", "demo-status");
    tiles.forEach((t) => {
      t.classList.remove("is-selected");
      t.setAttribute("aria-selected", "false");
      t.setAttribute("role", "option");
      t.setAttribute("aria-label", `${titleOf(t)}, ${t.dataset.app}`);
    });

    const visible = () => [...list.children].filter((t) => t.offsetParent !== null);

    // The selected window's title, whole: under its icon in App Icons, and in Thumbnails, where a narrow panel cuts
    // the title short, along the bottom edge of the selected window's picture, where it covers no other title.
    const placeIconsTitle = () => {
      if (state !== "open" || !selected) return;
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
      if (selected) {
        selected.classList.remove("is-selected");
        selected.setAttribute("aria-selected", "false");
      }
      selected = tile;
      if (!tile) {
        list.removeAttribute("aria-activedescendant");
        search.removeAttribute("aria-activedescendant");
        return;
      }
      tile.classList.add("is-selected");
      tile.setAttribute("aria-selected", "true");
      list.setAttribute("aria-activedescendant", tile.id);
      search.setAttribute("aria-activedescendant", tile.id);
      if (holding) chordLive.textContent = titleOf(tile);
      placeIconsTitle();
    };

    // When the switcher closes, hide any desktop title that would be clipped or covered.
    const meets = (a, b) => a.left < b.right && a.right > b.left && a.top < b.bottom && a.bottom > b.top;
    const within = (a, b) => b.left >= a.left - 0.5 && b.right <= a.right + 0.5 && b.top >= a.top - 0.5 && b.bottom <= a.bottom + 0.5;
    const stage = plate.querySelector(".stage");
    // Read frames front to back before changing any title visibility.
    const markCovered = () => {
      if (state === "open") return;
      const edge = stage.getBoundingClientRect();
      const above = [pill.getBoundingClientRect()];
      const titles = [];
      for (const tile of list.children) {
        const win = desk.get(tile.dataset.win);
        const frame = win.getBoundingClientRect();
        if (!frame.width) continue;
        const title = win.querySelector(".wt");
        const rect = title.getBoundingClientRect();
        const covered = !within(edge, rect) || above.some((frame) => meets(frame, rect));
        above.push(frame);
        titles.push({ title, covered });
      }
      for (const { title, covered } of titles) title.classList.toggle("is-covered", covered);
    };

    const say = (parts, live = true) => {
      status.setAttribute("aria-live", live ? "polite" : "off");
      const line = document.createElement("span");
      line.append(...parts.map((p) => (typeof p === "function" ? p() : p)));
      status.replaceChildren(line);
    };
    const openLine = () => {
      if (holding) return ["Press ", TAB, " to move, ", S, " to search, or release ", OPT, " to switch."];
      if (search.value.trim()) {
        const count = visible().length;
        const matches = count === 1 ? "1 match" : count + " matches";
        if (!count || touch.matches || document.activeElement !== search) return [matches];
        if (count === 1) return [matches, ". Press ", RET, " to switch."];
        return [matches, ". Use ", UP, " or ", DOWN, " to choose, then press ", RET, "."];
      }
      if (document.activeElement === list && !list.classList.contains("is-pointer")) return ["Use the arrow keys. ", RET, " switches, ", S, " searches, ", ESC, " closes."];
      if (touch.matches) return ["Tap a window."];
      return ['Choose a window or search for "launch".'];
    };

    // The real chord: ⌥ held and ⇥ pressed, only while the demo is on screen and focus is not somewhere
    // else on the page. Plain Tab always moves focus; after the first plain Tab the page stops answering
    // ⌥⇥ too, because Safari uses it to move between links. On screen means the middle of the capsule, where its
    // keycaps sit, in view below the header, or 40% of the plate in view. While no capsule is drawn (the switcher
    // open) the status line stands in for it. Never on a touch screen, where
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
      return !touch.matches && !plainTabSeen && !search.value && a !== search && (!a || a === document.body || hero.contains(a)) && (lineSeen() || seenShare() >= 0.4);
    };

    // Show the shortcut only while the demo handles it.
    const pillKeys = pill.querySelector(".pill-keys");
    const pillText = pill.querySelector(".pill-text");
    const applyPill = () => {
      const keys = chordAllowed();
      if (pillKeys.hidden === keys) pillKeys.hidden = !keys;
      const text = touch.matches ? "Open switcher" : "Try it";
      if (pillText.textContent !== text) pillText.textContent = text;
      if (touch.matches) pill.removeAttribute("aria-label");
      else if (pill.getAttribute("aria-label") !== "Try it: open the switcher") pill.setAttribute("aria-label", "Try it: open the switcher");
    };
    // Scrolling, a resize and focus moving decide whether the chord is answered, so the keycaps follow them.
    let pillFrame = 0;
    const followPill = () => { if (state === "closed" && !pillFrame) pillFrame = requestAnimationFrame(() => { pillFrame = 0; applyPill(); }); };
    addEventListener("scroll", followPill, { passive: true });
    addEventListener("resize", followPill);
    addEventListener("focusin", followPill);
    addEventListener("focusout", followPill);

    const show = () => {
      state = "open";
      plate.dataset.state = state;
      hit.hidden = true;
      placeIconsTitle();
      say(openLine(), false);
    };
    const hide = () => {
      const focusInPanel = document.activeElement === list || field.contains(document.activeElement);
      holding = false;
      clearTimeout(showTimer);
      state = "closed";
      plate.dataset.state = state;
      chordLive.textContent = "";
      hit.hidden = false;
      if (search.value) resetSearch();
      applyPill();
      markCovered();
      if (focusInPanel) {
        const back = returnFocus?.parentElement?.querySelector('[aria-checked="true"]') || pill;
        back.focus({ preventScroll: true });
        requestAnimationFrame(() => { if (document.activeElement === back) keepClear(back); });
      }
    };
    // Focus handed back on closing lands where the sticky header can't cover it, scrolling only as far as needed.
    const keepClear = (el) => {
      const r = el.getBoundingClientRect();
      const top = Math.max(0, header.getBoundingClientRect().bottom) + 8, bottom = innerHeight - 8; // a header that scrolled away covers nothing
      const by = r.top < top ? r.top - top : r.bottom > bottom ? Math.min(r.bottom - bottom, r.top - top) : 0;
      if (by) scrollBy({ top: by });
    };
    const switchTo = (tile) => {
      if (!tile) return;
      // Keep the list in most-recent order and the desktop in reverse paint order.
      const front = desk.get(list.firstElementChild.dataset.win);
      const chosen = desk.get(tile.dataset.win);
      if (chosen !== front) {
        front.classList.remove("is-front");
        chosen.classList.add("is-front");
        chosen.parentElement.append(chosen);
        list.prepend(tile);
      }
      hide();
      say([titleOf(tile), " is in front."]);
    };
    const cancel = () => {
      hide();
      say(["Closed without switching."]);
    };
    // A wide-screen window can stay in front after rotation but leave the shorter list.
    const selectDefault = (windows = visible()) => {
      const first = windows[0];
      select(first === list.firstElementChild ? windows[1] || first : first);
    };

    const step = (by) => {
      const v = visible();
      const i = Math.max(0, v.indexOf(selected));
      select(v[(i + by + v.length) % v.length]);
    };
    // Up and down pick the nearest window in the row above or below, as in the app's grid.
    const vertical = (dir) => {
      const current = selected.getBoundingClientRect();
      const centre = current.left + current.width / 2;
      const rows = visible().map((tile) => ({ tile, rect: tile.getBoundingClientRect() }))
        .filter(({ rect }) => dir > 0 ? rect.top >= current.bottom - 2 : rect.bottom <= current.top + 2);
      if (!rows.length) return step(dir);
      const tops = rows.map(({ rect }) => rect.top);
      const edge = dir > 0 ? Math.min(...tops) : Math.max(...tops);
      const row = rows.filter(({ rect }) => Math.abs(rect.top - edge) < 4);
      const distance = ({ rect }) => Math.abs(rect.left + rect.width / 2 - centre);
      row.sort((a, b) => distance(a) - distance(b));
      select(row[0].tile);
    };
    const arrow = (key) => {
      const grid = panel.dataset.style !== "titles";
      if (key === "ArrowRight") return grid ? step(1) : undefined;
      if (key === "ArrowLeft") return grid ? step(-1) : undefined;
      if (key === "ArrowDown") return grid ? vertical(1) : step(1);
      if (key === "ArrowUp") return grid ? vertical(-1) : step(-1);
    };

    // This small demo matches literal title and app fragments locally. The app also ranks fuzzy matches.
    const filter = () => {
      const query = search.value.trim().toLowerCase();
      clear.hidden = !search.value;
      for (const tile of tiles) {
        const label = tile.querySelector(".tile-title");
        const title = label.textContent;
        const start = title.toLowerCase().indexOf(query);
        tile.hidden = start < 0 && !tile.dataset.app.toLowerCase().includes(query);
        if (query && start >= 0) {
          const mark = document.createElement("mark");
          mark.textContent = title.slice(start, start + query.length);
          label.replaceChildren(title.slice(0, start), mark, title.slice(start + query.length));
        } else if (label.firstElementChild) {
          label.textContent = title;
        }
      }
      updateResults(true);
    };
    const updateResults = (changed = false) => {
      list.hidden = false;
      const matches = visible();
      const none = !matches.length;
      if (none && document.activeElement === list) search.focus({ preventScroll: true });
      list.hidden = none;
      search.setAttribute("aria-expanded", String(!none));
      panel.classList.toggle("is-empty", none);
      empty.hidden = !none;
      iconsTitle.hidden = none;
      if (changed || !matches.includes(selected)) {
        if (search.value.trim()) select(matches[0]);
        else selectDefault(matches);
      } else {
        placeIconsTitle();
      }
      if (state === "open") say(openLine(), changed);
    };
    const resetSearch = () => {
      search.value = "";
      filter();
    };
    const refreshLine = () => {
      if (state === "closed") applyPill();
      else if (!holding) say(openLine(), false);
    };
    const beginSearch = () => {
      holding = false;
      clearTimeout(showTimer);
      chordLive.textContent = "";
      if (state === "closed") show();
      search.focus({ preventScroll: true });
      say(openLine(), false);
      keepClear(search);
    };
    search.addEventListener("input", filter);
    search.addEventListener("focus", () => { if (holding) beginSearch(); else refreshLine(); });
    search.addEventListener("blur", refreshLine);
    clear.addEventListener("click", () => { resetSearch(); search.focus({ preventScroll: true }); });
    search.addEventListener("keydown", (e) => {
      if (e.isComposing || e.metaKey || e.ctrlKey || e.altKey) return;
      if (e.key === "Enter") { e.preventDefault(); switchTo(selected); }
      if (e.key === "ArrowDown" || e.key === "ArrowUp") {
        e.preventDefault();
        if (!selected) return;
        step(e.key === "ArrowDown" ? 1 : -1);
        keepClear(selected);
      }
    });

    const chordTab = () => {
      // Each step, and the opening, brings the selected window into view if it isn't (a short phone's screen can
      // end above the switcher's first row or the next), scrolling only as far as needed.
      if (holding) { step(1); if (state === "open") keepClear(selected); return; }
      holding = true;
      selectDefault();
      if (state === "open") { say(openLine()); keepClear(selected); return; }
      clearTimeout(showTimer);
      showTimer = setTimeout(() => { if (holding) { show(); keepClear(selected); } }, 100);
    };

    addEventListener("keydown", (e) => {
      if (film?.open || e.isComposing || e.metaKey || e.ctrlKey) return;
      if (e.key === "Tab") {
        // With ⇧ held as well, ⇥ does nothing, as in the app: ⌥⇧⇥ is not the "next window" shortcut, and
        // stepping back is ⇧ on its own (below).
        if (e.altKey && (holding || chordAllowed())) { e.preventDefault(); if (!e.shiftKey) chordTab(); return; }
        if (!e.altKey && !plainTabSeen) { plainTabSeen = true; applyPill(); }
        return;
      }
      if (holding) {
        if (codeFor(e) === "KeyS") { e.preventDefault(); beginSearch(); return; }
        // ⇧ on its own selects the previous window, as in the app, and repeats while held.
        if (e.key === "Shift") { if (state === "open") { step(-1); keepClear(selected); } return; }
        if (e.key.startsWith("Arrow")) { e.preventDefault(); if (state === "open") { arrow(e.key); keepClear(selected); } return; }
        if (e.key === "Enter") { e.preventDefault(); switchTo(selected); return; }
        if (e.key === "Escape") { e.preventDefault(); cancel(); return; }
        return;
      }
      if (e.key === "Escape" && state === "open" && demo.contains(document.activeElement)) {
        e.preventDefault();
        if (search.value || e.target === search) {
          resetSearch();
          list.classList.remove("is-pointer");
          list.focus({ preventScroll: true });
          keepClear(selected);
        } else cancel();
      }
    });
    addEventListener("keyup", (e) => {
      if (e.key !== "Alt" || !holding) return;
      if (film?.open) { cancel(); return; }
      holding = false;
      clearTimeout(showTimer);
      switchTo(selected);
    });
    addEventListener("blur", () => { if (holding) cancel(); });

    list.addEventListener("keydown", (e) => {
      if (list.classList.contains("is-pointer")) { list.classList.remove("is-pointer"); refreshLine(); }
      if (e.isComposing || holding || e.metaKey || e.ctrlKey || e.altKey) return;
      if (codeFor(e) === "KeyS") { e.preventDefault(); beginSearch(); }
      else if (e.key.startsWith("Arrow")) { e.preventDefault(); arrow(e.key); keepClear(selected); }
      else if (e.key === "Home" || e.key === "End") { e.preventDefault(); const v = visible(); select(e.key === "Home" ? v[0] : v[v.length - 1]); keepClear(selected); }
      else if (e.key === "Enter" || e.key === " ") { e.preventDefault(); switchTo(selected); }
    });

    // Focus can land between pointerdown and click. A longer keyboard hint would move the tile out
    // from under the pointer. Selection still waits for click so a swipe can scroll.
    list.addEventListener("pointerdown", () => list.classList.add("is-pointer"));
    // A swipe that scrolls gives the list no focus, so there is no blur to clear the mark.
    list.addEventListener("pointercancel", () => { if (document.activeElement !== list) list.classList.remove("is-pointer"); });
    // Selecting the search text can end outside the switcher, so a click there closes it only if it also began there.
    const isInside = (e) => e.target.closest(".switcher, .demo-search") !== null;
    let pressedInside = false;
    plate.addEventListener("pointerdown", (e) => { pressedInside = isInside(e); });
    plate.addEventListener("click", (e) => {
      if (e.target.closest(".desk-hit")) {
        returnFocus = pill;
        selectDefault();
        show();
        list.classList.toggle("is-pointer", e.detail > 0);
        list.focus({ preventScroll: true });
        requestAnimationFrame(() => { if (document.activeElement === list) keepClear(panel); });
        return;
      }
      if (state !== "open") return;
      const t = e.target.closest(".tile");
      if (t) { switchTo(t); return; }
      if (!pressedInside && !isInside(e)) cancel();
    });

    // The app's own choices: style and accent. Changing one shows the switcher, so the change is visible.
    const radio = (group, attr, apply) => {
      const buttons = [...group.querySelectorAll("button")];
      const set = (b) => {
        buttons.forEach((x) => { x.setAttribute("aria-checked", String(x === b)); x.tabIndex = x === b ? 0 : -1; });
        apply(b.dataset[attr]);
        if (state !== "open") { returnFocus = b; selectDefault(); show(); }
        else placeIconsTitle();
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
      return set;
    };
    const chooseStyle = radio(bar.querySelector(".seg"), "style", (v) => { panel.dataset.style = v; });
    radio(bar.querySelector(".swatches"), "accent", (v) => { panel.dataset.accent = v; });

    header.querySelector('a[href="#demo"]').addEventListener("click", () => {
      if (state === "closed") { selectDefault(); show(); }
    });

    for (const button of document.querySelectorAll("[data-example]")) {
      button.hidden = false;
      button.addEventListener("click", () => {
        if (film?.open) film.close();
        const example = button.dataset.example;
        const typing = example === "launch";
        const style = typing ? "thumbnails" : example;
        const choice = bar.querySelector(`button[data-style="${style}"]`);
        chooseStyle(choice);
        search.value = typing ? example : "";
        filter();
        demo.scrollIntoView({ block: "start" });
        if (typing) {
          search.focus({ preventScroll: true });
          search.select();
        } else {
          choice.focus({ preventScroll: true });
        }
      });
    }

    touch.addEventListener("change", refreshLine);
    list.addEventListener("focus", refreshLine);
    list.addEventListener("blur", () => { list.classList.remove("is-pointer"); refreshLine(); });

    // A narrower plate only shows four windows. Keep search results and keyboard focus in sync on rotation.
    let lastWidth = innerWidth;
    const layout = new ResizeObserver((entries) => {
      if (entries.some((e) => e.target === plate)) {
        updateResults();
        if (state === "closed") applyPill();
        const focus = document.activeElement;
        if (innerWidth !== lastWidth && plate.contains(focus)) keepClear(focus === list ? selected || search : focus);
        lastWidth = innerWidth;
      }
      markCovered();
    });
    layout.observe(plate);
    layout.observe(panel);
    updateResults();
  }

  // Text typed in search is not a shortcut.
  const rows = [...document.querySelectorAll(".krow")];
  const heroCaps = [...document.querySelectorAll(".hero-lead [data-key]")];
  // Each lit row has its own entry and timer: a new press replaces the entry, and a timer clears its row only
  // if its entry is still the current one, so a row always goes out and a newer press is never cut short.
  const lit = new Map();
  let layout;
  navigator.keyboard?.getLayoutMap?.().then((map) => { layout = map; }, () => {});
  const codeFor = (e) => {
    // ⌥⇧⇥ does nothing in the app (or the demo), so it lights no row.
    if (e.key === "Tab") return e.altKey && !e.shiftKey ? "AltTab" : "";
    if (e.key === "Shift" || e.key === "Escape" || e.key === "Enter") return e.key;
    // The letter the visitor's own layout has on the key; code only names the key's place on a US keyboard. Option
    // changes key, and hides keyCode too where it types a symbol or starts an accent. Only Chrome's layout map sees
    // through that, and only then is it asked: it dates from the page load.
    const hidden = !e.keyCode || e.keyCode === 229 || (e.altKey && /^[!-~]$/.test(e.key));
    const plain = e.keyCode >= 65 && e.keyCode <= 90 ? String.fromCharCode(e.keyCode) : "";
    const letter = [e.altKey ? "" : e.key, plain, hidden ? layout?.get(e.code) : ""].find((c) => /^[a-z]$/i.test(c));
    if (letter) return `Key${letter.toUpperCase()}`;
    return /^Key/.test(e.code) && !hidden ? "" : e.code;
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
  // Escape cancels the switch. Search also keeps the panel open on release of Option.
  let switching = false;
  addEventListener("keydown", (e) => {
    if (film?.open || e.isComposing || e.metaKey || e.ctrlKey || e.target instanceof HTMLInputElement) return;
    heroCaps.forEach((k) => { if (k.dataset.key === e.key) k.classList.add("is-down"); });
    if (e.repeat) return;
    const code = codeFor(e);
    if (e.key === "Alt" || e.key === "Escape" || code === "KeyS") switching = false;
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

  root.classList.add("js");
})();
