# Invites-only Chrome/Brave extension

See the root README for installation, pairing, session handling and limitations.
Only identity/profile reads and connection invitation writes are implemented.
No posting, post scheduling, browser-tab automation, or credentials export.

Local origins: localhost / 127.0.0.1, ports 3000 and 5006. To use a remote HTTPS app, explicitly update the origin allowlists in background.mjs and dashboard.js and the manifest host permissions/content-script matches. Rebuild the zip afterward.

Run `npm test --prefix extensions/linkedin-bridge` from the root directory. These tests use mocks and do not send live invitations.
