# Accessibility checklist (roadmap 8.1)

Re-check a screen when its layout changes. The automated checks run in CI. The manual ones are done on a device before each release.

## Automated

- **Accessibility Inspector audit**: `PlayerFlowTests.testAccessibilityAudit` runs `performAccessibilityAudit()` on Home, Library, Stats, Settings, Book detail, Player, Chapters, Speed and Sleep timer. It checks hit areas, element descriptions, traits, actions and parent/child structure. Contrast, clipping and Dynamic Type are excluded: the audit misreads text under floating glass and sheets mid-transition, and flags the generated cover art and system controls. The checks below cover those instead.
- **Contrast**: `ContrastTests` holds every text/background token pair to AA (4.5:1) in light and dark, and `textSecondary` to AAA (7:1) with Increase Contrast.
- **Dynamic Type and Increase Contrast**: `SnapshotTests` renders Home, Library, Book detail, Player, Chapters and Sleep timer at AX3 and with Increase Contrast.
- **Flows**: `PlayerFlowTests` drives the player by its accessibility labels, so a renamed or missing label fails the test.

## Per screen

| Screen | VoiceOver | Dynamic Type to AX5 | Reduce Transparency / Motion | 44 pt targets |
|---|---|---|---|---|
| Import guide (empty Home and Library) | Headings marked; icons hidden; each step reads as one element | Scrolls and wraps | No glass of our own | System buttons |
| Home | Row titles are headings; cards read title, author, progress | Continue Listening card stacks at accessibility sizes | — | Play button 44+ |
| Library (all tabs) | Rows combine title, author, narrator, progress; missing audio announced | Rows wrap (titles to 2 lines) | — | System rows |
| Book detail | Progress read from the summary text; description toggle labeled | Wraps | Backdrop is system glass | Description toggle 44 pt |
| Full player | Scrubber is adjustable: swipes skip by the back/forward intervals; time-left toggle has a hint; sleep pill reads time left | Title wraps to 3 lines at accessibility sizes | Solid backdrop with Reduce Transparency; no zoom transition or glass morph with Reduce Motion | Chapter buttons, scrubber toggle and AirPlay 44 pt |
| Mini player | One element "Now playing" with chapter value and hint | Fixed by the system accessory | — | Play and skip 44 pt |
| Chapters | Rows read number, title, duration; current one is Selected; finished ones say Played | Rows stack at accessibility sizes | System sheet | System rows |
| Bookmarks, Speed, Sleep timer | Labeled buttons; speed and timer read their values | System lists | System sheets | System controls |
| Stats, Settings, Search | System charts, forms and lists | System | — | System |

## Manual, on a device, before release

- [ ] VoiceOver walk through: import a book, play, jump to a chapter, add a bookmark, set a sleep timer
- [ ] AX5: no key information truncated on Home, Library, Book detail, Player
- [ ] Reduce Transparency: player backdrop turns solid; glass turns frosted
- [ ] Reduce Motion: player opens without the zoom; sleep pill doesn't morph
- [ ] Increase Contrast: secondary text darkens (light) or brightens (dark)
