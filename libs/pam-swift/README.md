# PAMCore (Swift)

This package ports the CDE PAM framework core to Swift and exports the
traditional `pam_*` C ABI from `libpam-swift.so`. It includes classic
`pam.conf` parsing, service and `other` selection, transaction items and data
cleanup, PAM control-stack evaluation, conversation handling, dynamic provider
loading, and the two-phase password-change flow.

The legacy source remains in `libs/pam` and the CDE build copy remains in
`cde/lib/pam` as behavioral references. The CDE `make` step builds the Swift
shared library and `make install` installs `libpam-swift.so` plus isolated
headers under `include/pam-swift/security`; this does not replace the host's
`libpam.so`.

To link `dtlogin` against it for testing, install once, then reconfigure CDE
with `--with-pam-library=swift` and rebuild. The default remains system PAM.
The Swift bridge exposes the PAM calls used by CDE `dtlogin` and dynamically
loads provider modules through the CDE PAM module ABI. Providers must be built
for that ABI and resolve their PAM calls against `libpam-swift`. It also exports
the CDE module helpers for prompts, response cleanup, authentication-token
retrieval, and fallback message text so existing CDE modules can link against
the Swift framework.

This is an opt-in migration/testing path, not yet a drop-in replacement for
every Linux PAM stack. It parses the classic CDE/Solaris
`service type control module args...` syntax and Linux `pam.d` bracket
controls (`ok`, `done`, `bad`, `die`, `ignore`, `reset`, and numeric jumps).
Linux `include`/`substack` directives,
the legacy CDE `pam_unix` provider, and DCE providers are not implemented.
System Linux PAM modules are not drop-in providers for this framework. Use a
dedicated classic-format service configuration and a compatible provider, and
verify the full login and session flow before selecting it for `dtlogin`.
