<div align="center">

# X Followers → LinkedIn Connections

### Your audience shouldn’t live on just one platform.

Find your new X followers on LinkedIn and invite them to connect.<br>
Open source. Self-hosted. Built for one job: porting your audience.

[Get started](#get-started) · [How it works](#how-it-works) · [Running costs](#running-costs) · [FAQ](#faq)

**MIT licensed · Rails + PostgreSQL · Chrome & Brave**

</div>

---

You’ve already done the hard part: getting people to follow you.

This tool helps you build those connections on LinkedIn too. It checks your X followers, finds corroborated LinkedIn profiles, and queues connection invitations for your browser extension to send.

You run the app. You bring your API key. Your database stays with you.

## What you get

| Feature | What it does |
| --- | --- |
| Daily discovery | Compares complete follower snapshots to identify newly observed followers. |
| Profile matching | Uses a LinkedIn link from the X profile, or Google results with supporting company or brand evidence. |
| Invitation queue | Shows matched profiles, confidence scores, available profile pictures, and invitation status. |
| Invites-only extension | Sends connection invitations using the LinkedIn session in your own browser. |
| Timing controls | Set your timezone, invitation window, weekdays, and daily invitation rate. |
| Pause and disconnect | Sending starts paused. You decide when to enable it. |
| Your own installation | One owner, one X account, and one paired LinkedIn account. |

The app focuses on audience porting. It has no post composer, content generator, or post publishing features. Its calendar controls **invitation timing**.

## How it works

```mermaid
flowchart LR
    X[Your X followers] --> S[Full follower snapshot]
    S --> D[Compare with previous snapshot]
    D --> N[Newly observed followers]
    N --> M[Find corroborated LinkedIn profiles]
    M --> Q[Invitation queue]
    Q --> E[Your browser extension]
    E --> L[LinkedIn connection invitations]
```

### 1. Establish a baseline

The first run fetches your full follower list and saves the follower IDs in PostgreSQL. This gives future scans something to compare against.

**The first run does not match or invite your existing followers.** Full historical audience matching is not implemented in this version.

### 2. Discover new followers

An hourly background dispatcher checks whether the last complete snapshot is at least 24 hours old. When it is, the worker fetches the **entire follower list again** and compares IDs.

A new follower means “first observed since the previous complete snapshot.” X follow timestamps are not verified. Failed or incomplete scans resume before replacing the saved baseline.

### 3. Match profiles

The matcher first looks for a LinkedIn profile linked in the follower’s X bio or website field.

If there is no direct profile link, it can search Google through treg. A Google match requires an exact full-name match and supporting company or brand evidence from the X profile. Multiple plausible results stay unqueued.

These checks reduce mistakes; they do not guarantee identity. Review matches before enabling sending.

### 4. Send invitations from your browser

The extension pairs with your app using a short-lived code. Sending starts paused. Once you enable it, the extension sends queued invitations during your configured hours.

Chrome or Brave must be running, your computer awake, and your LinkedIn session signed in. The dashboard and LinkedIn tabs can be closed.

## Get started

### You’ll need

- Docker with Compose.
- Chrome or Brave.
- A LinkedIn account signed into that browser.
- Your own [treg](https://treg.to) API key with credit for follower discovery and search.

### 1. Download the project

```sh
git clone https://github.com/alexwestco/x-followers-to-linkedin-connections.git
cd x-followers-to-linkedin-connections
cp .env.example .env
```

Generate a session secret and a separate owner password:

```sh
openssl rand -hex 64
openssl rand -hex 24
```

Edit `.env`:

| Variable | Set it to |
| --- | --- |
| `APP_USERNAME` | Your chosen dashboard username. |
| `APP_PASSWORD` | The generated owner password; at least 16 characters. |
| `SECRET_KEY_BASE` | The generated 64-byte session secret. |
| `TREG_TOKEN` | Your own treg API key. |
| `TREG_ORG` | Your treg organization, if required; otherwise leave blank. |

Keep `.env` private. It is excluded from Git and the Docker build context.

### 2. Start the app

```sh
docker compose build
docker compose run --rm web bin/rails db:prepare
docker compose up -d
```

Open **http://localhost:3000/linkedin-bridge/dashboard**.

The browser will ask for your `APP_USERNAME` and `APP_PASSWORD`. This installation is for a single owner; there is no public registration flow.

### 3. Add your X account

Open **Account**, enter your X username, and save it. Discovery is enabled automatically when the account is first created; the hourly worker picks up a saved username.

To dispatch a due scan immediately:

```sh
docker compose exec web bin/rails runner 'LinkedinBridgeDiscoveryDispatchJob.perform_now'
```

The initial baseline can take time for larger accounts. You do not need to repeatedly launch extra scans.

### 4. Install and pair the extension

1. In **Account**, download the extension ZIP and unzip it.
2. Open `chrome://extensions` or `brave://extensions`.
3. Enable **Developer mode**, choose **Load unpacked**, and select the unzipped folder.
4. Sign into LinkedIn in the same browser.
5. Return to **Account** and click **Connect LinkedIn**.
6. Review your settings and queue, then click **Start sending** when ready.

Keep the worker running for discovery and the browser running for invitations.

## Running costs

**The software is free. API usage and hosting are paid by you.**

The discovery adapter uses your treg key for these endpoints:

| Endpoint | Used for |
| --- | --- |
| `tikhub.x.twitter-web-fetch-user-followers` | Paginated follower snapshots. |
| `anyapi.x.user.profile` | Audience size when needed and additional follower profile fields. |
| `anyapi.google.serp.organic` | Finding LinkedIn profiles through Google. |

Each request has a route-price ceiling. Returned API costs are recorded on discovery runs. A per-request ceiling is **not a total monthly spending cap**; check current provider pricing and manage your credit budget.

Larger follower lists require more pages. **The app scans the full list on every completed discovery cycle**, even after the monthly matching allowance is reached.

### Matching limits

The current defaults stop matching when either limit is reached:

- **300 profiles researched per calendar month.**
- **100 confirmed profile matches per calendar month.**

These are research and matching limits, not guarantees of 100 sent invitations or accepted connections. They are defined in [`LinkedinBridgeDailyDiscovery`](app/services/linkedin_bridge_daily_discovery.rb). Invitation timing and daily limits are separate settings in the dashboard.

## Privacy and control

| Data | Where it goes |
| --- | --- |
| Follower snapshots, profile data, and invitation state | Your PostgreSQL database. |
| X usernames, profile lookup requests, and search queries | treg and its upstream providers. |
| Connection invitations | From your browser directly to LinkedIn. |
| Pairing token and invitation results | From the extension to your app. |

The open-source app contains no 10X.ing email capture, newsletter integrations, billing, or telemetry.

The extension reads LinkedIn’s `JSESSIONID` cookie for its CSRF header in worker memory. It does **not** read or export the `li_at` authentication cookie. Your browser attaches the signed-in session to LinkedIn requests; cookies and CSRF values are not sent to the app.

Pairing leaves sending paused. An uncertain invitation write pauses sending and is not automatically repeated, reducing the risk of duplicate invitations.

> The extension uses undocumented LinkedIn Voyager endpoints. They may change or stop working, and automated invitations can lead to account restrictions. Review the platform’s terms and choose conservative invitation settings.

## Day-to-day operation

View background-worker logs:

```sh
docker compose logs -f worker
```

Stop the app and worker:

```sh
docker compose stop
```

Start them again:

```sh
docker compose up -d
```

PostgreSQL data lives in a named Docker volume. Back it up if the queue and follower history matter to you.

**Pause sending** stops invitations. It does not stop discovery. To disable discovery explicitly:

```sh
docker compose exec web bin/rails runner 'LinkedinBridgeAccount.update_all(discovery_enabled: false)'
```

Set it back to `true` to re-enable discovery.

## FAQ

<details>
<summary><strong>Will it port my entire existing audience?</strong></summary>

Not in this version. The first complete scan establishes a baseline without matching historical followers. Subsequent scans match newly observed followers, subject to the monthly limits.

</details>

<details>
<summary><strong>Does it fetch only the last 24 hours of followers?</strong></summary>

It fetches the full follower list and compares it with the previous complete snapshot. The 24-hour rule determines when a new scan is due; it is not a provider-side timestamp filter.

</details>

<details>
<summary><strong>Does it need my LinkedIn password?</strong></summary>

The app does not ask for your LinkedIn password. Sign into LinkedIn normally in Chrome or Brave, then pair the extension. Invitations use that browser’s existing session.

</details>

<details>
<summary><strong>Will invitations send while my laptop is asleep?</strong></summary>

No. The browser must be running and the computer awake. Discovery can continue on a separate server if its worker is running there, but invitation sending still depends on your browser.

</details>

<details>
<summary><strong>Can I use it on a remote server?</strong></summary>

Yes, with additional configuration. The default Compose setup publishes the dashboard only on your computer’s loopback interface. For a remote server, use HTTPS, strong owner credentials, restricted access, and backups. Set `FORCE_SSL=true` and `APP_HOST` to your hostname.

You must also add your HTTPS origin to the allowlists in `extensions/linkedin-bridge/background.mjs` and `dashboard.js`, update the extension manifest’s host permissions and content-script matches, then rebuild and reload the extension. The bundled extension accepts localhost and 127.0.0.1 on ports 3000 and 5006.

Do not expose the database port or commit `.env`, credentials, cookies, logs, or database exports.

</details>

<details>
<summary><strong>Is this a hosted service?</strong></summary>

This repository is the self-hosted edition. You operate the app, database, worker, and API account. It contains no hosted-service signup or payment flow.

</details>

## Development

Requires Ruby 3.2+, PostgreSQL, and Python 3. Node.js is needed for the extension tests. Docker includes the Ruby, PostgreSQL, and Python runtime dependencies.

For a native installation, export `APP_USERNAME`, `APP_PASSWORD`, `SECRET_KEY_BASE`, and `TREG_TOKEN` in your shell. Native Rails does not automatically load `.env`.

```sh
bundle install
bin/rails db:prepare
python3 script/package_linkedin_bridge_extension.py
bin/rails server -b 127.0.0.1 -p 3000
```

In another terminal with the same environment:

```sh
bin/jobs
```

### Project map

| Location | Responsibility |
| --- | --- |
| `app/services/linkedin_bridge_daily_discovery.rb` | Snapshot comparison, recovery, and monthly matching limits. |
| `app/services/linkedin_bridge_discovery_source.rb` | Provider requests and recorded API costs. |
| `app/services/linkedin_bridge_follower_match.rb` | Direct-link and corroborated search matching. |
| `app/services/linkedin_bridge_runner.rb` | Pairing, authorization, and invitation state. |
| `extensions/linkedin-bridge/` | Invites-only browser extension and tests. |
| `config/recurring.yml` | Hourly discovery dispatch. |
| `compose.yml` | Web, worker, and PostgreSQL services. |

### Checks

```sh
RAILS_ENV=test bin/rails db:prepare
bin/rails test
npm test --prefix extensions/linkedin-bridge
python3 script/package_linkedin_bridge_extension.py
```

Tests use synthetic data and mocked provider calls. They do not send real invitations or spend API credits. The standalone extraction passed 38 Rails tests and 21 extension tests; the Docker image has not yet been tested end to end.

## Contributing

Bug reports, reproducible failures, and focused pull requests are welcome.

For a bug report, include your app/extension version, the action you took, and redacted error details. Never include API keys, cookies, pairing codes, runner tokens, or personal database exports.

For code changes, describe the user-visible behavior and run the relevant Rails and extension tests. Preserve the invites-only scope, explicit sending controls, credential boundaries, and duplicate protection.

## License

[MIT](LICENSE) © 2026 Alex West.

Built by [Alex West](https://github.com/alexwestco) · [10X.ing](https://10x.ing)
