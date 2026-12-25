# SB Support

A main station with a dashboard, and a small helper on each Windows computer. The helper checks for the problems that keep coming back in a small tax office, fixes the safe ones by itself, and asks you about the rest.

**This repo is public.** Server names, IP addresses, tokens and passwords go in `data/config.json` on the station. That folder is never committed.

## What it does

| Problem | What happens |
|---|---|
| Shared drive (Y:) dropped | Reconnects it by itself. Waits if Lacerte or QuickBooks is open, because forcing it could damage files. |
| Server not answering | Tells you. If several computers see it, it says to check the server and not the computers. |
| Lacerte looking on `C:\Lacerte\24tax\IDATA` and not `Y:\24tax\IDATA` | Finds it for every year. You press one button to fix it. Old settings are saved first. |
| Returns saved on C: by mistake | Tells you, and leaves the path alone so the returns are not hidden. |
| Leftover printers from old remote sessions | Removes them by itself. |
| Old printer ports piling up | Clears them when nobody is signed in, or when you press the button. |
| Print service stopped | Starts it. |
| Office printer not answering | Tells you. |
| C: nearly full | Tells you. |
| Lacerte's PDF printer missing, or on Windows ARM | Tells you what to do. |
| Firewalla offline or on old software | Tells you. Needs a paid Firewalla MSP plan for the API. |

A fix that fails three times in an hour stops and comes to you. A fix that worked three or more times in a week shows under **Keeps coming back**, because the cause is still there.

## The Help button

Each person gets a **Help** icon on the desktop. Opening it runs every check and the safe fixes. If they are still stuck, they type what is wrong and it goes to the dashboard. You can answer there, and the answer shows in their window.

## Try it with made-up computers

```
python3 station/station.py demo
```

Open http://127.0.0.1:8099. The password is `demo`.

## Set up the station

Any always-on Linux box with Docker works. Use the name or IP address that the office computers will use to reach it.

```
git clone https://github.com/erikerikerik/sb-support && cd sb-support
mkdir -p data && sudo chown 1000 data
docker compose run --rm station init --name 192.0.2.5
sudo nano data/config.json
docker compose up -d
```

In `data/config.json`, set these under `office`:

- `drives`: the letter, and the real path. In JSON every backslash is doubled: `"\\\\SERVER\\Share"`.
- `lacerte.network_root`: what comes before `24tax`. It is `Y:\\` if your folders look like `Y:\24tax\IDATA`.
- `printers`: name and IP address.

These office settings are copied to each computer when you add it. If you change them later, add the computer again. The station cannot change them from afar, on purpose.

Optional: `alert_webhook` (an n8n webhook address), `firewalla`, `ollama_url` (a model on your own hardware that suggests causes for typed questions), `alert_when_offline`, and `always_ask` (fixes that should wait for you even though they are normally automatic).

Open `https://<station>:8443`. The browser warns once about the certificate, because the station made its own.

## Add a computer

1. Copy the `agent` folder to the computer.
2. Press **Add a computer** on the dashboard.
3. Paste the line it gives you into PowerShell, opened as administrator, inside that folder.
4. Sign out and back in.

Start with one test VM.

**Renew the certificate** (about every two years, the dashboard reminds you): run the `init --name` line again, restart the station, and add each computer again.

## More

- [How Lacerte finds its files](docs/LACERTE.md)
- [Printers, Macs and Windows on ARM](docs/PRINTERS.md)
- [Security](docs/SECURITY.md)
- [What is next](docs/NEXT.md)
