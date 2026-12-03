# Publishing a script hotfix

The GitHub assistant can receive cumulative Lua revisions between full releases. The first full release with `hotfixSchema: 1` in its packaged `app/version.json` can start a series. Earlier assistants receive the feature through their usual full update. The Nexus package contains the full fixes when rebuilt.

1. Start from the current stable game scripts. Commit and test the fix. Keep the stable build label. Use a full release for new files, configuration changes, UI or desktop changes.
2. Write a UTF-8 JSON file with `zh` and `en` lists describing this revision. Use the original official ZIP and an immutable source commit containing the full cumulative script set. Generate the feed locally, for example:

   ```text
   python -I tools/release/hotfix.py . stable.zip SOURCE_COMMIT 1 notes.json hun_look.lua hun_visual_rig.lua
   ```

3. Review the generated `release/safe/hotfix.json`. Compare the intended source changes and run the relevant regressions. Publish the source commit on the configured project repository so its raw URLs resolve. Fetch every listed file at the pinned commit and verify its exact SHA-256 and size before promoting the manifest to `main`. The generator does not publish or contact players.
4. For the next revision, increase the number by one. Earlier files and notes are retained. If a previously patched file changes again, list it explicitly. To withdraw a faulty change, publish a higher cumulative revision with the corrected or restored script; clients can skip intermediate revisions.
5. For the next full release, include those fixes in the release checkout and run the usual `tools/release/changelog.py`. When a hotfix series is present, it adds each revision's bilingual notes to the changelog, updates the input notes JSON and writes a sibling `github-notes.md` for the release body. Full packaging verifies the rollup, including on the Nexus channel. Publish the generated notes with the ordinary full package and updater manifest.

The current feed can continue serving the previous base until the first hotfix for the new stable base. Its notes are already archived in the full release. Each full package contains the complete Lua files, so installing it works equally for players who enabled or disabled hotfixes.
