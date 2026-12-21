# Briff Markdown repository instructions

## Match verification to the change

Do not run the full test suite for a cosmetic-only edit. Pick the lightest
verification that can catch a regression.

- **Copy, font, color, spacing or small icon polish:** no `make test` run and no
  Release rebuild unless the user asks. Use a lightweight compile/build check
  when useful and inspect the affected view or screenshot.
- **Confined logic change:** run only the narrowest relevant unit or UI test.
- **Shared behavior, model, persistence, preview runtime, window lifecycle or
  cross-component changes:** run the relevant test target. Use the full
  `make test` suite when the change crosses layers or before a requested
  release.
- **Release packaging:** rebuild `build/BriffMarkdown.app` and its zip only when the
  user asks for a build/distributable or when preparing a release.

Be explicit about which verification ran; do not imply a changed view was
inspected in a built app when only the source was checked.
