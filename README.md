# Raspberry Pi 5 AI server

Private, local AI for the house on a **Raspberry Pi 5 (16 GB)** with the **Raspberry Pi AI HAT+ 2** (Hailo-10H).
Small chat models run on the HAT, newer and bigger ones on the Pi's processor, and the apps below use both.
It is **self-contained**: it has its own dashboard, monitoring, container manager and backups, and doesn't need any other server in the house.

| App | What it does | Open it at | Runs as |
|---|---|---|---|
| **hailo-ollama** | Runs chat models on the AI HAT+ 2 | `http://PI5_IP:8000` (for apps) | Pi service |
| **Ollama** | Runs models on the Pi's processor: newer models, tool calling, document search, your own fine-tuned models | `http://PI5_IP:11434` (for apps) | Pi service |
| **Open WebUI** | ChatGPT-style chat, chat with your documents, web search | `http://PI5_IP:8080` | Docker |
| **n8n** | Automations that use the models | `http://PI5_IP:5678` | Docker |
| **SearXNG** | Private web search for Open WebUI, n8n and the dashboard | `http://PI5_IP:8888` | Docker |
| **pgvector** | Database n8n uses to search your documents | – | Docker |
| **Homepage** | Dashboard: every app, the HAT, temperature, memory, disk | `http://PI5_IP:3000` | Docker |
| **Uptime Kuma** | Checks the apps and the HAT, alerts you (e.g. on Telegram) when one goes down | `http://PI5_IP:3001` | Docker |
| **Portainer** | Manage the containers from your browser | `https://PI5_IP:9443` | Docker |
| *Optional:* **Piper + Whisper** | Speech for Home Assistant's voice assistant | ports `10200` / `10300` | Docker |
| *Optional:* **Home Assistant** | Smart-home hub with a local voice assistant | `http://PI5_IP:8123` | Docker |

`PI5_IP` = this Pi's address, for example `192.168.1.60`. The apps use about 2 GB of RAM; models come on top (see **[MODELS.md](MODELS.md)**).

**Which models run where, in short:** the HAT is good for short everyday jobs (summarise, sort, draft) without loading the processor.
The processor (Ollama) handles longer conversations, documents, web search, images and n8n agents that use tools.
Details, speeds and how to find new models: **[MODELS.md](MODELS.md)**.

## What's in this repository

```
ai-server/
├── docker-compose.yml          the apps in Docker
├── .env.example                template for your settings (copy to .env)
├── MODELS.md                   which models to use, how fast they are, how to find new ones
├── AUTOMATIONS.md              the six ready-made n8n automations and how to set them up
├── host/                       service files for hailo-ollama and Ollama (used by setup-host.sh)
├── scripts/
│   ├── setup-host.sh           sets up hailo-ollama + Ollama as services
│   ├── pull-models.sh          downloads the models
│   ├── status.sh               one look at everything
│   ├── backup.sh               nightly backup
│   ├── n8n-import.sh           imports the automations into n8n
│   └── lib.sh                  shared helpers for the scripts
├── models/                     the model lists pull-models.sh uses (edit freely)
├── homepage/config/            the dashboard: tiles, top bar, links, look
├── searxng/settings.yml        web search settings
├── pgvector/init/              turns on vector search once
├── n8n/workflows/              the automations, plus a small example workflow
├── training/                   optional: fine-tune your own small model
├── .gitignore                  keeps secrets and app data out of git
└── README.md
```

On first start the apps create their data folders here (`pgvector/data/`, and with the extras `piper/`, `whisper/`, `homeassistant/`).
Open WebUI, n8n, Uptime Kuma and Portainer keep their data in Docker volumes (`open-webui`, `n8n_data`, `uptime-kuma`, `portainer_data`).
Those and your `.env` hold passwords, keys and databases, so **`.gitignore` only lets the files above into git**.

---

## Step 1 – Install Raspberry Pi OS on the SD card

You need the Pi 5 with the AI HAT+ 2 fitted, the official 27 W power supply, a fast microSD card (marked **A2**) of **64 GB or more**
(128 GB leaves room for more models), a network cable (Wi-Fi works too) and a computer with a card reader.

> ⚠️ Writing the card erases everything on it, including anything you set up before. If there's something you want to keep (an n8n workflow, say), download it first.

1. On your computer, install **Raspberry Pi Imager** (from `raspberrypi.com/software`) and insert the card.
2. Choose the device **Raspberry Pi 5**, the operating system **Raspberry Pi OS (other) → Raspberry Pi OS Lite (64-bit)** (no desktop, so more memory is left for models), and your SD card.
3. In the customisation steps set: hostname **`ai-pi`** (this guide uses that name), your capital city (time zone and keyboard), a username and password,
   your Wi-Fi (skip it if you use a cable) and, under *Remote access*, **Enable SSH** with password login.
4. Write the card, put it in the Pi, connect the cable and switch on. The first start takes 2–3 minutes.
5. From your computer: `ssh YOURNAME@ai-pi.local`
   Same Pi as before? If SSH refuses with *"REMOTE HOST IDENTIFICATION HAS CHANGED"*, that's the fresh install, not an attack: run `ssh-keygen -R ai-pi.local` on your computer and connect again.
6. Bring everything up to date, as Raspberry Pi asks before installing the HAT software:

```bash
sudo apt update && sudo apt full-upgrade -y
sudo rpi-eeprom-update -a
sudo reboot
```

No card reader? The Pi 5 can also install itself over the network (*Network Install*: needs a keyboard, a screen and a network cable; see Raspberry Pi's Imager documentation).

## Step 2 – Install the AI HAT software

```bash
sudo apt install -y dkms
sudo apt install -y hailo-h10-all
sudo reboot
```

After the reboot, check that the HAT answers:

```bash
hailortcli fw-control identify
```

It prints the firmware version. *N/A* for the serial number, part number and product name is normal on the AI HAT+ 2.

Then install **hailo-ollama**, the HAT's chat server. It comes in Hailo's GenAI model zoo, whose version must match HailoRT's (today both are 5.1.1):

```bash
curl -fLO https://dev-public.hailo.ai/2025_12/Hailo10/hailo_gen_ai_model_zoo_5.1.1_arm64.deb
sudo apt install -y ./hailo_gen_ai_model_zoo_5.1.1_arm64.deb
rm hailo_gen_ai_model_zoo_5.1.1_arm64.deb
```

A note that the download was performed *unsandboxed* is harmless. Don't start `hailo-ollama` by hand: step 7 makes it a service that starts at boot.

**HAT software versions.** `dpkg -l | grep -E 'hailo|h10-'` shows both versions. Hailo has newer releases (up to 5.5.0, which adds tool calling and an OpenAI-compatible API), but **don't install those by hand**:
the model zoo must match HailoRT exactly, and hand-installed Hailo drivers have broken after ordinary kernel updates.
When an update brings a new `hailo-h10-all`, install the matching model zoo the same way (Raspberry Pi's AI documentation names it), then run `./scripts/setup-host.sh` and `./scripts/pull-models.sh hat` again.

## Step 3 – Check the Pi, fix its address and DNS

```bash
dpkg --print-architecture                     # must say arm64
tr -d '\0' </proc/device-tree/model; echo     # Raspberry Pi 5 Model B ...
free -h                                       # Mem: total about 16Gi
hostname -I                                   # the first address is your PI5_IP
ls /dev/hailo0                                # must exist: the HAT's driver is loaded
dpkg -l | grep -E 'hailo|h10-'                # HailoRT and the GenAI model zoo, same version
df -h /                                       # Avail: at least 30 GB for the apps and models
```

**Give the Pi a fixed address.** In your router, look for *DHCP reservation*, *static lease* or *address reservation*, and reserve the Pi's current IP. n8n, the dashboard tiles and your devices all use it.

**Give the Pi its own DNS servers.** If your router hands out a Pi-hole as the house's DNS server, this Pi can't look up any name (model downloads, updates, web search) while the Pi-hole is down.
This gives this Pi two public DNS servers, whether it uses the cable or Wi-Fi:

```bash
printf '[global-dns-domain-*]\nservers=1.1.1.1,9.9.9.9\n' | sudo tee /etc/NetworkManager/conf.d/90-dns.conf
sudo reboot
```

After the reboot, `cat /etc/resolv.conf` should show `nameserver 1.1.1.1` and `nameserver 9.9.9.9`. Your other devices keep using Pi-hole as before.

## Step 4 – Install Docker

```bash
curl -fsSL https://get.docker.com -o get-docker.sh
sudo sh get-docker.sh
sudo usermod -aG docker $USER
```

Close the SSH session and reconnect so the group change applies, then check: `docker compose version`.

## Step 5 – Get the files

```bash
sudo apt install -y git unzip
```

**From the ZIP:** on your computer, in the folder that holds `ai-server.zip`, run `scp ai-server.zip YOURNAME@ai-pi.local:`. Then on the Pi:

```bash
unzip ~/ai-server.zip -d ~ && rm ~/ai-server.zip
cd ~/ai-server
chmod +x scripts/*.sh training/*.sh
```

**Or from your own GitHub copy:** `git clone https://github.com/YOUR_USER/ai-server.git ~/ai-server`, then the same `cd` and `chmod`.

## Step 6 – Enter your settings

```bash
cp .env.example .env
nano .env
chmod 600 .env
```

Change `PI5_IP`, and replace the three keys (`WEBUI_SECRET_KEY`, `SEARXNG_SECRET`, `PGVECTOR_PASSWORD`) with random values.
To make one: `openssl rand -hex 32`. The rest can stay as it is for now.

## Step 7 – Set up the two model engines

```bash
./scripts/setup-host.sh
```

Run it as your normal user (it asks for your password when needed). It:

1. checks the Pi, the HAT and that HailoRT and the model zoo versions match,
2. installs **hailo-ollama as a service** that starts at boot,
3. installs **Ollama** and sets it up from `.env`: reachable from Docker and your network, an 8192-token context, models kept in memory for 30 minutes,
4. checks that Docker apps can reach both.

Every line should end with a green ✓. You can run it again any time, for example after changing the Ollama values in `.env`.

## Step 8 – Download the models

```bash
./scripts/pull-models.sh hat --list      # what your HAT software offers
./scripts/pull-models.sh hat             # 4 HAT models: general, fast, coding, reasoning
./scripts/pull-models.sh cpu             # 6 processor models, about 12 GB
```

`cpu minimal` downloads only the two essentials (about 4 GB), `cpu full` adds three more (about 22 GB in total).
On a 64 GB card the default sets fit; on a 32 GB card use `cpu minimal`. The script checks the free space before each download.
The lists live in `models/` and you can edit them. What each model is for: **[MODELS.md](MODELS.md)**.

From an SD card a model takes a while to load the first time you use it. After that it stays in memory for 30 minutes (`OLLAMA_KEEP_ALIVE`).

## Step 9 – Start everything

```bash
docker compose up -d
docker compose ps
```

The first start downloads a few GB, so give it a few minutes. Every app should show `Up` / `running` (pgvector `healthy`).
Then run `./scripts/status.sh` for one look at everything, and open the dashboard at **`http://PI5_IP:3000`**.
The Uptime Kuma and Portainer tiles say *API Error* until step 10. That's expected.

## Step 10 – First-time setup of each app

### Portainer – `https://PI5_IP:9443` (do this one first)

Portainer only accepts its first setup **within 5 minutes of starting**. If more time has passed, run `docker restart portainer` first.

1. Get the one-time setup token: `docker logs portainer 2>&1 | grep setup_token`
2. Open `https://PI5_IP:9443`. The browser warns about the certificate (Portainer makes its own), so choose *Advanced → Continue*.
3. Paste the token and create your admin user. The password must be at least 12 characters.
4. Click **Get Started** to manage the Docker on this Pi.

If you see *"timed out for security purposes"*: `docker restart portainer`, get the **new** token and try again.

**For the dashboard tile**, fill in the two lines at the bottom of `.env`, then run `docker compose up -d` (only the dashboard restarts):

| `.env` line | Where to find it |
|---|---|
| `PORTAINER_API_KEY` | User menu (top right) → *My account* → *Access tokens* → *Add access token* (starts with `ptr_`) |
| `PORTAINER_ENV_ID` | Click your environment. In `.../#!/3/docker/dashboard` the ID is **3**. |

### Open WebUI – `http://PI5_IP:8080`

Create your account: the first one becomes the admin. Then in **Admin Panel → Settings**:

1. **Connections → Ollama API.** You need two entries:
   - `http://127.0.0.1:8000`: the AI HAT. Leave its *Prefix ID* **empty**.
   - `http://127.0.0.1:11434`: Ollama. Open its settings (gear icon) and set *Prefix ID* to **`cpu`**.

   Without the prefix, a model with the same name on both servers would appear once and Open WebUI would send each message to either one at random.
   Turn **OpenAI API** off unless you use it.
2. **Models → each HAT model** (the names *without* `cpu.`): under *Advanced Params* set **Function Calling** to **Default** (some versions call it *Legacy*),
   and under *Capabilities* untick **Builtin Tools**. Save. Otherwise these models answer with *"Server Connection Error"*: the HAT software rejects tool requests.
3. **Models → the `cpu.` models**: untick **Builtin Tools** for these too. The tool descriptions fill much of a small model's context and make the first answer
   of every chat very slow on a Pi. Web search still works through the *Web Search* switch (item 5). Leave **Context Length** switched off: Ollama already uses the 8192 from `.env`.
   For **`cpu.qwen3.5:4b`** also switch off **think** under *Advanced Params*: otherwise it writes long hidden reasoning first, which takes minutes on a Pi.
4. **Interface**: set *Local Task Model* to **`cpu.gemma3:1b`** (it writes chat titles quickly), and keep *Follow-Up*, *Tags* and *Autocomplete Generation* off.
5. **Web Search**: on, engine **searxng**, *Searxng Query URL* `http://127.0.0.1:8888/search?q=<query>`, *Search Result Count* **3**.
   In a chat, turn on **Web Search** in the message box's menu. Use a `cpu.` model for it: web results don't fit in the HAT models' 2048 tokens.
6. **Documents**: *Embedding Model Engine* **Ollama**, URL `http://127.0.0.1:11434`, *Embedding Model* **`embeddinggemma:300m`**. Save.
   If you uploaded documents before with another embedding model, upload them again.
7. **Audio**: *Speech-to-Text Engine* **Whisper (Local)**, model **base**, for the microphone button. It runs on the processor.

`docker-compose.yml` already fills in the two connections, web search and the documents settings. The `cpu` prefix and items 2, 3, 4 and 7 are yours to do.

### n8n – `http://PI5_IP:5678`

Log in, or create the owner account. Then **Credentials → Add credential**:

| Credential | Type | Fill in |
|---|---|---|
| AI HAT | **Ollama** | Base URL `http://host.docker.internal:8000` (if the connection test fails, save anyway: the HAT server doesn't offer every Ollama endpoint) |
| Ollama CPU | **Ollama** | Base URL `http://host.docker.internal:11434` |
| pgvector | **Postgres** | Host `pgvector`, Database `vectors`, User `ai`, Password = `PGVECTOR_PASSWORD`, Port `5432`, SSL *disable* |

Which pieces to use:

| You want | Use |
|---|---|
| A quick answer from a prompt | **Basic LLM Chain** + **Ollama Chat Model** (either credential), or an **HTTP Request** like the example workflow below |
| An **AI Agent** that uses tools | **Ollama CPU** with `qwen3.5:4b` or `granite4:3b`. HAT models can't use tools with HAT software 5.1.1 |
| Questions about your documents | **Postgres PGVector Store** (pgvector credential) + **Embeddings Ollama** (Ollama CPU, `embeddinggemma:300m`) |
| Web results | **HTTP Request** GET `http://searxng:8080/search?q=YOUR+SEARCH&format=json` |

**Try the example workflow**, which asks the HAT a question:

```bash
docker compose exec -u node n8n n8n import:workflow --input=/workflows/ask-the-ai-hat.json
```

Reload n8n, open **Ask the AI HAT**, click **Execute workflow**. The **Answer** node shows the reply.
If the HAT doesn't offer `qwen2:1.5b`, change the model in the **Question** node to a name from `./scripts/pull-models.sh hat --list`.

### SearXNG – `http://PI5_IP:8888`

Search for something to check it works. The JSON version that Open WebUI and n8n use:
`curl -s "http://localhost:8888/search?q=raspberry+pi&format=json" | head -c 300`

### Uptime Kuma – `http://PI5_IP:3001`

If it asks which database to use, pick **SQLite**. Create your admin user, then add monitors with **Add New Monitor**:

| Name | Monitor type | What to fill in |
|---|---|---|
| Internet | Ping | Hostname `1.1.1.1` |
| AI HAT models | HTTP(s) | URL `http://PI5_IP:8000/hailo/v1/list` |
| Ollama | HTTP(s) | URL `http://PI5_IP:11434/api/version` |
| Open WebUI | HTTP(s) | URL `http://PI5_IP:8080/health` |
| n8n | HTTP(s) | URL `http://PI5_IP:5678/healthz` |
| SearXNG | HTTP(s) | URL `http://PI5_IP:8888` |
| pgvector | TCP Port | Hostname `pgvector`, Port `5432` |

**Alerts on Telegram** (free):
1. In Telegram, open **@BotFather** (blue verified tick), send `/newbot`, choose a name and a username ending in `bot`.
2. Copy the **token** it gives you. Treat it like a password. (A bot you already made for another server works too: use its token.)
3. Open your bot from BotFather's message and press **Start**.
4. In Uptime Kuma: *Settings → Notifications → Set Up Notification* → Notification Type **Telegram** → paste the **Bot Token** → click **Auto Get** next to Chat ID.
5. Tick **Default enabled** and **Apply on all existing monitors**, click **Test**, then **Save**.

If *Auto Get* says *"Chat ID is not found"*, send your bot any message and click it again.

**For the dashboard tile:** *Status Pages → New Status Page*, name `AI server`, slug **`ai`**, add your monitors, *Save*.

Uptime Kuma runs on this Pi, so it can't warn you when the whole Pi is off or frozen. If the dashboard doesn't load at all, check the Pi itself first (power, network cable).

### Dashboard – `http://PI5_IP:3000`

With Portainer's key in `.env` and the `ai` status page made, every tile shows live data: a dot per app (green = running), how many models the HAT has, how many Ollama models are in memory right now.
The search box at the top uses your SearXNG. To change tiles or links, edit the files in `homepage/config/` and save: the page updates by itself.

## Step 11 – Use it from anywhere (optional, Tailscale)

Tailscale connects your phone and laptop to the Pi securely from anywhere, without opening ports on your router.

```bash
curl -fsSL https://tailscale.com/install.sh | sh
sudo tailscale up
```

Open the link it prints and sign in. Install the Tailscale app on your phone with the same account.
Then use `http://HOSTNAME:8080`, where HOSTNAME is this Pi's name (`hostname` shows it), or the address from `tailscale ip -4`.

The dashboard only opens at addresses it knows. Add both to `.env`, for example `HOMEPAGE_EXTRA_HOSTS=HOSTNAME:3000,100.101.102.103:3000`, then `docker compose up -d`.

---

## Automations

Six ready-made n8n workflows are in `n8n/workflows/`: a morning briefing, email triage (over IMAP, or Gmail with Google sign-in), a weekly research digest,
searchable home documents with a chat page, self-healing alerts and a weekly server report. They use the HAT for short jobs,
Ollama for writing, and send their results to Telegram. **[AUTOMATIONS.md](AUTOMATIONS.md)** explains each one; setting them up takes one script:

```bash
./scripts/n8n-import.sh
```

## Optional extras

### Move to a USB SSD later

An SSD loads models several times faster and lasts much longer than an SD card. The HAT uses the Pi's only PCIe connector, so it has to be a **USB 3 SSD**
(128 GB or more) in one of the **blue** ports, and the Pi needs the official 27 W power supply to start from it. Copy the running system to the SSD with rpi-clone:

```bash
cd ~/ai-server && docker compose stop        # stop the apps so their databases are copied cleanly
sudo systemctl stop hailo-ollama ollama
git clone https://github.com/geerlingguy/rpi-clone.git /tmp/rpi-clone
sudo cp /tmp/rpi-clone/rpi-clone /tmp/rpi-clone/rpi-clone-setup /usr/local/sbin/
lsblk                                        # the SSD is usually "sda"
sudo rpi-clone sda
```

Then `sudo poweroff`, take out the SD card and switch on: without a card, the Pi 5 starts from USB. `findmnt -no SOURCE /` should now show `/dev/sda2`. Keep the card as a spare.

### Voice for Home Assistant (Piper + Whisper)

Set `COMPOSE_PROFILES=voice` in `.env` (choose a voice and your language there too), then `docker compose up -d`.
In Home Assistant: *Settings → Devices & services → Add integration → **Wyoming Protocol*** twice: host `PI5_IP`, port `10200` (Piper) and `10300` (Whisper).

Both run on the processor. Hailo has Whisper models for the HAT, but with HAT software 5.1.1 hailo-ollama can't share the HAT with other programs
(that option arrived in 5.3.0), so speech stays on the processor for now. When Raspberry Pi ships 5.3 or newer, see the comment in `host/hailo-ollama.service`.

### Home Assistant

Set `COMPOSE_PROFILES=smarthome` (or `voice,smarthome`) in `.env`, then `docker compose up -d` and open `http://PI5_IP:8123`.
For its voice assistant, add the **Ollama** integration with URL `http://PI5_IP:11434` and a tool-capable model (`qwen3.5:4b` or `granite4:3b`).
Don't point it at the HAT (port 8000): Assist sends tool requests, which HAT software 5.1.1 rejects.
For its dashboard tile, delete the `# ` in front of the six *Home Assistant* lines in `homepage/config/services.yaml`.

### Cameras

The HAT runs camera AI (object detection, poses) as well as the 26 TOPS AI HAT+. Two current limits:
Frigate (the popular camera recorder) officially supports only the older Hailo-8 chips so far, and with HAT software 5.1.1 only one program can use the HAT at a time.
To try Raspberry Pi's camera demos, stop the chat server first: `sudo systemctl stop hailo-ollama` (start it again afterwards).

### Fine-tune your own small model

See **[training/README.md](training/README.md)**: LoRA training of models under 1B on this Pi, and how to add the result to Ollama.

---

## Everyday use (run inside `~/ai-server`)

| What | Command |
|---|---|
| One look at everything | `./scripts/status.sh` |
| What's running in Docker | `docker compose ps` |
| Update the apps (about once a month) | `docker compose pull && docker compose up -d && docker image prune -f` |
| Update Ollama (keeps models and settings) | `curl -fsSL https://ollama.com/install.sh \| sh` |
| Update the Pi and the HAT driver | `sudo apt update && sudo apt full-upgrade -y`, then `sudo reboot` |
| Add models | edit `models/*.txt`, then `./scripts/pull-models.sh cpu` (or `hat`) · or `ollama pull MODEL` |
| Remove a model | `ollama rm MODEL` |
| Read an app's log | `docker compose logs -f --tail 50 open-webui` (Ctrl+C to exit) |
| Read the engines' logs | `journalctl -u hailo-ollama -f` · `journalctl -u ollama -f` |
| Restart an engine | `sudo systemctl restart hailo-ollama` · `sudo systemctl restart ollama` |
| Restart one app | `docker compose restart n8n` |
| Import or update the automations | `./scripts/n8n-import.sh` (see AUTOMATIONS.md) |
| Change the dashboard | edit `homepage/config/services.yaml` (tiles) or `bookmarks.yaml` (links) and save |

After `apt full-upgrade` installs a new kernel, the HAT driver rebuilds itself during the update (DKMS). If `/dev/hailo0` is missing after the reboot, run `sudo apt install --reinstall h10-hailort-pcie-driver` and reboot.

## Backup (optional)

```bash
./scripts/backup.sh
```

It saves Open WebUI (users, chats, documents), n8n (workflows, credentials, encryption key), Uptime Kuma (monitors, alerts), Portainer, the pgvector database,
your `.env` and settings (dashboard included), and the list of installed models (the models themselves can be downloaded again).
Those four apps pause for a few seconds during the copy; Uptime Kuma pauses first and starts last, so the pause doesn't trigger alerts.
It keeps the newest 3 backups (`BACKUP_KEEP` in `.env`) in `~/ai-backups`.

To run it every night at 03:30, run it once by hand first (that creates `~/ai-backups`), then `crontab -e` and add (with your username):

```
30 3 * * * /home/YOU/ai-server/scripts/backup.sh >> /home/YOU/ai-backups/backup.log 2>&1
```

**A backup on the SD card doesn't survive a dead card.** Without a second drive, copy the folder to your computer now and then.
On your computer (Windows, macOS and Linux all have `scp`):

```
scp -r YOURNAME@ai-pi.local:ai-backups .
```

With a USB stick in the Pi, you can instead set `BACKUP_DIR` in `.env` to a folder on it.
**No backups at all** works too: a dead card then means following this guide again and losing your chats, workflows and monitors. The models simply download again.
A backup contains your passwords and keys, so keep it private and **don't** put it on GitHub.

**Restoring** Open WebUI (the same for `n8n_data`, `uptime-kuma` and `portainer_data`, with the matching app and file name):

```bash
docker compose stop open-webui
docker run --rm -v open-webui:/data -v /path/to/the/backup:/backup busybox \
  sh -c "find /data -mindepth 1 -delete && tar xzf /backup/open-webui.tar.gz -C /data"
docker compose start open-webui
```

## If something doesn't work

- **Open WebUI: "Server Connection Error"** with a HAT model: do item 2 of step 10's Open WebUI list for that model. If all models fail: `./scripts/status.sh`, is hailo-ollama running?
- **"The prompt is longer than the context length…"**: on a `cpu.` model, untick *Builtin Tools* (step 10, Open WebUI item 3), keep *Context Length* off in Open WebUI, start a new chat. On a HAT model the limit of 2048 tokens is fixed: start a new chat and keep HAT chats short.
- **n8n can't reach a model** (*ECONNREFUSED*, *connection refused*): use `http://host.docker.internal:…`, never `localhost`, in n8n. Run `./scripts/setup-host.sh`: its last step checks exactly this.
- **n8n AI Agent fails with a HAT model** (*500*): HAT software 5.1.1 doesn't support tools. Use the Ollama CPU credential with `qwen3.5:4b` or `granite4:3b`.
- **n8n says "Mismatching encryption keys"**: something changed n8n's key. Don't add `N8N_ENCRYPTION_KEY` to the compose file. Restore `n8n_data` from a backup.
- **SearXNG gives "403 Forbidden" for `format=json`**: `json` is missing under `formats:` in `searxng/settings.yml`. Fix it, then `docker compose restart searxng`.
- **n8n can't log in to pgvector**: the password is fixed when the database is first created. Use the same `PGVECTOR_PASSWORD`, or start over (this deletes its data): `docker compose stop pgvector && sudo rm -rf pgvector/data && docker compose up -d`.
- **hailo-ollama won't start after an update**: `./scripts/setup-host.sh` shows whether HailoRT and the model zoo versions still match. `journalctl -u hailo-ollama -n 50` says why. A reboot often helps after a kernel update.
- **Camera demos or other HAT programs fail**: hailo-ollama is using the HAT. `sudo systemctl stop hailo-ollama` first.
- **Dashboard says "Host validation failed"**: you opened it at an address it doesn't know. Add that address with its port to `HOMEPAGE_EXTRA_HOSTS` in `.env`, then `docker compose up -d`.
- **Dashboard tile says "API Error"**: Portainer: check `PORTAINER_API_KEY` and `PORTAINER_ENV_ID` in `.env` (step 10), then `docker compose up -d`. Uptime Kuma: the status page with slug `ai` is missing.
- **Portainer: "timed out for security purposes"**: `docker restart portainer`, then get the new token with `docker logs portainer 2>&1 | grep setup_token` and finish the setup within 5 minutes.
- **Answers are very slow**: thinking models (`qwen3.5`, `deepseek-r1`) reason before answering: switch *think* off (step 10, Open WebUI item 3). Check `./scripts/status.sh`: two big models in memory, or throttled flags not `0x0` (heat or power).
- **Disk full**: `docker system df`, `docker image prune -a`, and `ollama rm` for models you don't use.
- **"Permission denied" when editing `searxng/settings.yml`**: the SearXNG container owns it. Use `sudo nano`.
- **An app keeps restarting**: `docker compose logs --tail 100 APPNAME` usually says why.
