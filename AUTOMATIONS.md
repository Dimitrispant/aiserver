# Automations (n8n)

Six ready-made n8n workflows for your AI server. The **AI HAT** does the short, frequent jobs (sorting, one-sentence summaries,
alert texts); **Ollama** on the processor does the longer writing. Results come to you on **Telegram**.

| Workflow | What it does | Runs |
|---|---|---|
| **Morning briefing** | Weather, news feeds and news searches → a short briefing with links | every day at 07:30 |
| **Email triage** | Sorts new email. *Needs a reply* → summary and draft answer. *Bill* → a short note. The rest is left alone. Two versions: IMAP, or Gmail with Google sign-in | when mail arrives (Gmail: every 5 minutes) |
| **Weekly research digest** | Searches your topics over the past week → one message per topic, with links | Mondays at 08:00 |
| **Home documents** | Adds files from `n8n/files/inbox` to pgvector, and gives you a chat page that answers from them | every 10 minutes / when you ask |
| **Self-healing alerts** | When Uptime Kuma reports something down: restarts its container (at most once an hour) and tells you what happened | when a monitor goes down |
| **Weekly server report** | Monitors, containers, automatic restarts and model storage → five lines plus details | Mondays at 09:00 |

Everything runs on the Pi. What leaves it: the weather, feed and search requests, the connection to your mail server (or to
Gmail), and the messages to Telegram. Telegram keeps those messages on its servers, so email summaries and drafts end up there too.

The files are in `n8n/workflows/`. The research digest is a fixed *search, then summarise* chain rather than a free-roaming AI agent:
on the Pi that's several times faster and it can't get stuck.

---

## Set up (once)

### 1. A Telegram bot

Use the bot you made for Uptime Kuma, or make a new one: in Telegram open **@BotFather**, send `/newbot`, pick a name.
You don't need to type anything into `.env`: the import script asks for the bot's token and finds your chat ID.

### 2. Your mailbox (only for Email triage)

Email triage comes in two versions. Make **one** of these credentials and the import script picks the matching version:

- **`Mail` (IMAP)**: works with most providers. In n8n: **Credentials → Add credential → IMAP**. Name it exactly **`Mail`**,
  fill in your mail provider's IMAP server, port `993` and SSL on, then **Save** (n8n tests it). If your account uses two-step
  sign-in, your provider may want an *app password* for IMAP: its help pages say how. For Gmail that's `imap.gmail.com` with an
  app password from `myaccount.google.com/apppasswords`, which only works once 2-Step Verification is on.
- **`Gmail` (Google sign-in)**: for Gmail when Google won't give you an app password. It takes about 15 minutes once:
  see [Gmail with Google sign-in](#gmail-with-google-sign-in) below.

Skip this if you don't want email triage: the script then leaves both versions out.

### 3. Import

```bash
cd ~/ai-server
./scripts/n8n-import.sh
```

The script:

1. asks for the bot token (hidden while you type), checks it with Telegram, and finds your chat ID after you send the bot a message,
2. creates the credentials it can from `.env` (**Telegram bot**, **Portainer API**, **pgvector**, **Ollama CPU**) or uses yours if they exist,
3. imports the workflows and connects each one to its credentials,
4. prints two addresses you need below: the **Uptime Kuma webhook** and your **documents chat page**.

Run it again after you add the `Mail` or `Gmail` credential: it imports what's still missing and leaves the rest alone.
`./scripts/n8n-import.sh --force` replaces workflows that are already in n8n, so changes you made to them are lost.

### 4. Check, try, publish

Open n8n (`http://PI5_IP:5678`) and, for each new workflow:

1. Open the **Settings** node (second from the left) and check the values: see *What you can change* below.
2. Click **Execute workflow** to try it now. Nodes turn green one by one and the message arrives on Telegram.
3. Click **Publish**. From then on it runs by itself.

*Email triage* (IMAP) and *Self-healing alerts* wait for something to happen, so try those after publishing:
send yourself an email, or click **Test** in Uptime Kuma (step 5). *Email triage (Gmail)* can be tried at once:
**Execute workflow** (if n8n asks which trigger, pick **New email**) takes your newest Inbox email. You get a Telegram
message only if that email needs a reply or is a bill, so send yourself a question first.

### 5. Connect Uptime Kuma (for Self-healing alerts)

In Uptime Kuma: **Settings → Notifications → Setup Notification**

- **Notification Type**: Webhook · **Friendly Name**: `n8n`
- **Post URL**: the address the script printed, `http://n8n:5678/webhook/uptime-kuma-…` (also in `.env` as `N8N_UPTIME_WEBHOOK`)
- **Request Body**: *Preset – application/json*
- Tick **Default enabled** and **Apply on all existing monitors**, then **Test**: Telegram says *✅ Uptime Kuma can reach n8n*. **Save**.

Keep your Telegram notification in Uptime Kuma as well: if n8n itself is down, that one still reaches you.

### 6. Your documents

Put files into `~/ai-server/n8n/files/inbox` on the Pi: PDF, Word (`.docx`), text, Markdown or CSV. From your computer:

```bash
scp warranty.pdf dimitris@192.168.1.161:ai-server/n8n/files/inbox/
```

Within 10 minutes they're added and Telegram lists them. Then ask questions on your chat page, the address the script printed:
`http://PI5_IP:5678/webhook/<id>/chat` (the id is `N8N_DOCS_CHAT_ID` in `.env`). It works on your network and through Tailscale.
Anyone who has that link and can reach the Pi can ask questions, so keep it to yourself.

A file is added once. If you change it, the new version is added too and the old text stays (see *Start the documents over* below).

---

## Gmail with Google sign-in

For *Email triage (Gmail)*. n8n reads your Gmail through Google's own sign-in, so you need no app password. You make a small
"app" in Google Cloud that only you use (free), then sign in to it once from n8n.

Google only sends you back to `localhost` or a public `https://` address after sign-in, never to your Pi's IP address.
So n8n is given `http://localhost:5678` as its sign-in address, and you open n8n through an SSH tunnel for that one step.

**A. Give n8n the localhost sign-in address.** On the Pi:

```bash
cd ~/ai-server
sed -i '/^N8N_EDITOR_BASE_URL=/d' .env && echo 'N8N_EDITOR_BASE_URL=http://localhost:5678/' >> .env
docker compose up -d n8n
```

Everything else keeps working at `http://PI5_IP:5678`, webhooks and the chat page included.

**B. Make the Google app.** Open [console.cloud.google.com](https://console.cloud.google.com) signed in with your Gmail account.

1. Project menu at the top → **New project** → name it `n8n-ai-pi` → **Create**, and make sure it's selected.
2. **APIs & Services → Library** → search **Gmail API** → **Enable**.
3. **APIs & Services → OAuth consent screen** (it opens *Google Auth Platform*) → **Get started**: app name `n8n on ai-pi`,
   your Gmail as support email → Audience **External** → your Gmail as contact → accept the policy → **Create**.
4. **Audience → Test users → Add users**: your Gmail address → **Save**. Then, on the same page, **Publish app** → **Confirm**.
   A published app keeps you signed in. An app left in *Testing* is signed out by Google every 7 days. If Google won't let
   you publish, it still works, but you'll have to sign in again each week (the daily check tells you when).
5. **Clients → Create client**: type **Web application**, name `n8n`. Under **Authorized redirect URIs** → **Add URI**:
   `http://localhost:5678/rest/oauth2-credential/callback` → **Create**. Copy the **Client ID** and **Client secret** now:
   Google may not show the secret again.

**C. Sign in, from your computer.** Open a tunnel to the Pi and leave it running (it prints nothing):

```bash
ssh -N -L 5678:localhost:5678 dimitris@192.168.1.161
```

In your browser open **http://localhost:5678** (not the Pi's IP) and log in to n8n. Then **Credentials → Add credential →
Gmail OAuth2 API**, name it exactly **`Gmail`**, paste the Client ID and Client secret and click **Sign in with Google**.
Choose your account. Google warns *Google hasn't verified this app*: it's your own app, so click **Advanced → Go to n8n on
ai-pi (unsafe)**, allow the Gmail access it asks for, and **Continue**. n8n shows the account as connected. **Save**, then
stop the tunnel with **Ctrl+C**.

n8n's Gmail credential always asks for full Gmail access (n8n uses the same permissions for all its Gmail nodes). These
workflows only read your mail. You can remove the access any time at `myaccount.google.com/connections`.

**D. Import and publish.** On the Pi run `./scripts/n8n-import.sh`: it imports *Email triage (Gmail)*. Open it, check
**Settings**, try it (step 4) and **Publish**. If you imported the IMAP version earlier and it can't connect, delete it in n8n.

Every day at 09:00 the workflow asks Gmail for one label, as a check. If that fails, Telegram says *Email triage can't reach
Gmail*: open n8n through the tunnel again, open the **Gmail** credential and click **Sign in with Google**. Changing your
Google password also signs n8n out.

---

## What you can change

Every workflow starts with a **Settings** node. Change values there, then **Publish** again.

| Workflow | Settings worth knowing |
|---|---|
| Morning briefing | `city`, `latitude`, `longitude` · `language` (`English`, or `Greek` for a Greek briefing) · `feeds` (news feed addresses) · `newsTopics` (searched in the news of the last day) · `searchLanguage` (`en`, `el`, …). The time is in the first node: `30 7 * * *` = 07:30 |
| Email triage | `yourName` (signs the drafts) · `notifyBills` · drafts are written in the email's own language |
| Email triage (Gmail) | the same Settings. In **New email**: *Poll Times* (every 5 minutes) and *Filters → Search* (`-category:promotions -category:social` skips those two Gmail tabs; empty it to check them too) |
| Weekly research digest | `topics`: a list of `{"name": "…", "query": "…"}` · `language` · `timeRange` (`day`, `week`, `month`) · `resultsPerTopic` |
| Home documents | `inbox` · `notify` (the Telegram note when files are added) · `topK` (passages used per answer) |
| Self-healing alerts | `containers`: Uptime Kuma monitor name → container that may be restarted · `hints`: what to tell you for things n8n can't restart (the HAT, Ollama) · `restartLimitMinutes` |
| Weekly server report | `statusPageSlug` (your Uptime Kuma status page, `ai`) |

The monitor names in *Self-healing alerts* match the monitors from README step 10 (`Open WebUI`, `SearXNG`, `pgvector`,
`AI HAT models`, `Ollama`, `n8n`, `Internet`). If you name a monitor differently, change it here too.
n8n never restarts itself, Uptime Kuma or Portainer.

**Models.** Each Settings node names its models (`hatModel`, `writerModel`, `reportModel`). The HAT models must be ones
`./scripts/pull-models.sh hat --list` shows; for the processor use anything from `ollama list`. Greek text is much better with
`gemma3:4b` than with the small HAT models, which is why the HAT only does the internal steps.

## How long it takes on the Pi

Rough times with the default models:

| Workflow | Time |
|---|---|
| Morning briefing | 2–4 minutes (about 15 one-sentence summaries on the HAT, then the briefing) |
| Email triage | seconds to sort an email, about a minute for a draft (the Gmail version finds new mail within 5 minutes) |
| Weekly research digest | about a minute per topic |
| Home documents | seconds per file to add, 20–60 seconds per answer |
| Self-healing alerts | about 40 seconds when it restarts something (it waits 30 seconds, then checks) |
| Weekly server report | under a minute |

Within each workflow the HAT gets one request at a time. If two workflows (or Open WebUI) use it at the same moment,
their requests wait for each other, which is why the briefings run early in the morning.

## If something doesn't work

- **Nothing arrives on Telegram**: open the workflow → **Executions**. The failed run shows the node that failed in red.
  *chat not found* means the bot hasn't talked to you yet: send it `/start`.
- **AI steps fail** (*ECONNREFUSED* on port 8000 or 11434): run `./scripts/status.sh`. If the HAT is down, the alerts still
  arrive as plain text.
- **Email triage stays quiet**: it must be published, and it only checks mail that arrives *after* publishing.
  Check the `Mail` credential: open it and click **Test**. For the Gmail version, open the `Gmail` credential: if it asks
  you to reconnect, sign in again through the tunnel (*Gmail with Google sign-in*, step C).
- **Google says `redirect_uri_mismatch`**: the redirect URI in Google must be exactly
  `http://localhost:5678/rest/oauth2-credential/callback`, the same as the *OAuth Redirect URL* in n8n's Gmail credential.
  If n8n shows your Pi's IP there, `N8N_EDITOR_BASE_URL` isn't set (step A).
- **After *Allow*, the page says localhost refused to connect**: you opened n8n at the Pi's IP. Open the tunnel, use
  `http://localhost:5678` and click **Sign in with Google** again.
- **Google says *Access blocked* or `access_denied`**: while the app is in *Testing*, only test users may sign in. Add your
  Gmail address under **Audience → Test users**.
- **Telegram says *Email triage can't reach Gmail* every week**: your Google app is still in *Testing*. Publish it (step B4),
  then sign in again once.
- **Self-healing alerts does nothing**: check the Post URL in Uptime Kuma and that the workflow is published. Only *down* alerts are handled.
- **Portainer errors (401)**: the access token changed. In n8n open the **Portainer API** credential and paste the new token as *Value*.
- **The chat page says it has no documents**: put files into the inbox, wait 10 minutes, and look at *Home documents → Executions*.
- **Start the documents over**: `docker compose exec pgvector psql -U ai -d vectors -c 'DROP TABLE IF EXISTS home_documents'`.
  Then, so the files are read again, open *Home documents*, set the **Only new files** node's *Operation* to
  *Clear Deduplication History*, click **Execute step**, and set it back.
- **You turned on n8n's SSRF protection** (`N8N_SSRF_PROTECTION_ENABLED`): add `host.docker.internal,searxng,portainer,uptime-kuma,pgvector`
  to `N8N_SSRF_ALLOWED_HOSTNAMES`, or the workflows can't reach your own services.
