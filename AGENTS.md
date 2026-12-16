# DN Smart Print — Engineering Rules

- Native macOS app in Swift 6 and SwiftUI; minimum target macOS 13 unless a feature requires otherwise.
- Keep views focused on presentation. Put CUPS, PDF, profile, and history operations behind services.
- Invoke system programs with `Foundation.Process` and argument arrays; never build shell command strings from user input.
- Pass printer options with every job. Never alter global CUPS defaults.
- Preserve the real driver option keys and values; present them in Brazilian Portuguese using friendly labels when the meaning is known, and keep unknown driver options clearly identified as advanced settings.
- Printing is an explicit user action. Automated tests must never send physical jobs.
- Persist profiles as versioned JSON with atomic writes. Keep profile settings independent of driver transforms.
- Use English identifiers and Brazilian Portuguese user facing text.
- Keep all document operations local and offline. No telemetry or backend. Any bundled third-party runtime must remain local, documented, and accompanied by its license.

## Official visual reference

- The approved visual source of truth is `docs/design/dn-smart-print-v2.html` and its rendered references `docs/design/dn-smart-print-v2-escuro.png` and `docs/design/dn-smart-print-v2-claro.png`. These replace earlier design references.
- Reproduce the reference in native SwiftUI. Do not use a WebView or retain prototype-only simulated behavior.
- Keep the three-panel composition: approximately 240 pt sidebar, flexible central workspace, and approximately 320 pt settings/print panel. Keep the print controls fixed at the bottom of the right panel.
- Match the reference's light and dark palettes, typography hierarchy, spacing, selection states, document canvas, rulers/grid, and compact controls. Both appearances must remain usable and legible.
- Wire controls to the existing CUPS, profile, history, PDF, and ZPL services. Avoid changing document or print processing unless a visible setting requires a corresponding real behavior.
- When changing the interface, build and inspect screenshots in both appearances against the supplied PNG references; refine visible mismatches before completion.
