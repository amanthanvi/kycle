# Notice

Kycle is a modified version of [AltTab](https://github.com/lwouis/alt-tab-macos), a macOS window switcher.

- **Original work:** AltTab, copyright Louis Pontoise (GitHub: lwouis) and the AltTab contributors, released under the GNU General Public License v3.0. The upstream source files carry no per-file copyright headers; the contributors are listed in [docs/contributors.md](docs/contributors.md).
- **Fork point:** upstream commit `950c1a4e`, dated 2026-11-17 (AltTab 11.10.2 plus one later commit that only changed its readme and the sponsor graphic the readme shows). Kycle was forked from it on 2026-11-29. The full upstream history is preserved in this repository.
- **Modifications**, all made on or after 2026-11-29, in summary:
  - removal of the licence, trial and paywall code, so that every feature is available without payment;
  - removal of the third-party crash-reporting service, of the feedback upload to AltTab's server (feedback now opens a prefilled GitHub issue form once you confirm, and GitHub receives the title and as much of the text as fits in the page address when the form opens), and of links to the upstream website and donation prompts;
  - renaming from AltTab to Kycle, with a new bundle identifier, app icon and menu bar icons (AltTab's own logo is no longer offered as a menu bar icon);
  - a new update feed and update-signing key, pointing at this repository's releases;
  - an import of existing AltTab settings on first launch;
  - removal of the bundled Apple SF Pro font (icons are drawn with the system's own symbols at run time) and replacement of the illustration photographs with original artwork;
  - full licence notices in the app: the GPL text, this notice, and the licences of the bundled third-party libraries;
  - a macOS crash report on crashes, and a prompt offering to quit AltTab when both apps are running;
  - replacement of upstream's release tooling, and the documentation and build files that go with all of the above.

  The git history is the complete record, and each change is dated there.
- **Licence:** Kycle remains licensed under the GNU General Public License v3.0. See [LICENCE.md](LICENCE.md). Under section 5 of that licence, modified versions must carry prominent notices that they were changed and when; this file is that notice.

"AltTab" is the name of the upstream project. It is used here only to describe the origin of this work. Kycle is not affiliated with or endorsed by the AltTab project or its authors.
