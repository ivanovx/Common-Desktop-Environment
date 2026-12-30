# dtsession: what is left

- [ ] Restore programs of other computers (`-host`) and of X screens other
  than 0; they are skipped.
- [ ] Lock before the computer goes to sleep.
- [ ] Show the user why a session could not be saved; today it is only in
  `~/.dt/startlog`.
- [ ] Confirm the lock and the savers on FreeBSD (`dtcheckpass`, libXScrnSaver).

Deliberate differences from the C program:

- `dtsession.db` values are written with Xrm escapes (`\\`, `\n`), so a value
  with a line break no longer breaks the file; C reads them back unchanged.
- C writes `dtsessiondisplayResolution<n>` (missing `*` and `: `);
  `dtsession*displayResolution: <n>` is written here.
- C's prune looks for "curr." (an old `tempnam` prefix) and so never prunes
  backups of "current"; the full "<session>." prefix is used here.
- The colour server falls back to `Default.dp` and reads several
  `paletteDirectories`.
- The lock is a program of its own, `dtlock`: when it fails, the session goes
  on and the screen stays locked.
