# Security

This runs on computers that hold tax returns, so the main question is: what if someone breaks into the station?

- **The station cannot send commands or scripts.** It can name one of five fixes that are already on the computer. The helper refuses anything else.
- **The station cannot change office settings on a computer.** It cannot point Y: at another server. Those are written once, by an administrator, at install.
- **No remote control, no file access, no screen viewing.** Those would make this worth breaking into.
- **Client data stays put.** The helper reports paths and file counts, never client names or file names. Typed questions have Social Security and EIN patterns removed. People can still type a client's name, so the window asks them not to.
- **Connections are encrypted**, and the installer checks the station's certificate against the dashboard before it sends anything.
- **Two passwords per computer.** The one for the part that runs as SYSTEM can be read only by administrators.
- **Firewalla is read-only.** The station never changes a rule. Firewalla tokens can do more than read, so protect `data/config.json` like a password.

Do these too:

- Keep the station reachable only from the office network and VPN. Never forward its port to the internet.
- Consider making this repo private. The code holds no secrets, but it does tell people how the office is looked after.
- Add the station to the firm's written security plan (WISP). It is a system that touches computers with taxpayer data.
