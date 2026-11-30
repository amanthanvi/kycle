# Kycle design direction

Kycle is a tool someone uses hundreds of times a day for under a second each time, and configures
once. Its interface should feel like part of macOS and still be recognisably Kycle. These principles
and tokens are what changes to the interface are judged against.

## Principles

1. **The switcher is felt, not looked at.** It appears instantly, shows the selection unmistakably,
   and leaves. No entrance animation, blur stack or per-frame work is added to summoning it. Its
   identity comes from proportion and the selection treatment, not from decoration.
2. **Settings reads like System Settings, written by someone who uses the app.** Native controls,
   grouped rows, one idea per row. Labels say what happens in the user's terms ("Delay before the
   switcher appears"), never the implementation's ("Apparition delay of Switcher").
3. **Say things once, in one place.** A setting has one home. A button that opens more settings sits
   inside the group it extends, not floating below another group.
4. **Explanations are reachable by everyone.** Anything shown on hover is also available to
   VoiceOver and the keyboard. Image-only controls carry an accessibility label.
5. **Colour carries meaning, not mood.** The user's accent colour marks selection and the primary
   action; red marks only what destroys data; green and orange mark granted and skipped
   permissions. Kycle's violet lives in the app icon and the illustrations, not in controls.
6. **Every surface holds up in 21 languages and both directions.** Layout uses leading and trailing,
   labels wrap or truncate deliberately, and nothing depends on English word lengths.

## Tokens

Settings, sheets and secondary windows (points):

| Token | Value | Use |
|---|---|---|
| Spacing scale | 4, 8, 12, 16, 20, 28 | gaps between related items step up the scale; groups are 20 apart, sections 28 |
| Row inset | 10 horizontal | content inside a grouped row (`TableGroupView.padding`) |
| Radius, control | system | native controls keep their own shape |
| Radius, group | 10 | grouped rows (`TableGroupView`), permission steps |
| Radius, artwork | 12 per 320 wide | illustrations in Settings |
| Type, body | 13 regular | row labels, controls |
| Type, secondary | 11–12 regular, `secondaryLabelColor` | subtitles, explanations |
| Type, group title | 13 semibold | sheet and group headings |
| Type, section title | 15 medium | Settings section headings |
| Type, window title | 19.5 semibold | onboarding and feedback headers |
| Colour | system semantic colours only | `labelColor`, `secondaryLabelColor`, `separatorColor`, `controlAccentColor` |
| Motion, state change | 0.15–0.2 s ease-out | sheets, popovers, selection; none when Reduce Motion is on, unless it is a cross-fade |

The switcher keeps its own scale in `src/switcher/Appearance.swift` (per style and size), with these
fixed points: the selection is the accent colour (3pt border, 2pt for Titles, over a 20% accent
fill), hover is the same at lower strength, and the panel radius follows the macOS release (23pt
before macOS 26, larger with Liquid Glass).

## Copy

- Sentence case for labels, buttons and window titles. Title case for menu bar menu items, as macOS
  does.
- Name the action: "Reset settings and restart", not "OK".
- An alert has a title that states the question. The detail text says what happens next.
- An ellipsis (…) only on a control that opens something needing more input.
