"use strict";
const $ = id => document.getElementById(id);
// All text goes in as text, never as HTML, because some of it comes from users.
function el(tag, props = {}, ...kids) {
  const e = document.createElement(tag);
  for (const [k, v] of Object.entries(props)) k in e ? (e[k] = v) : e.setAttribute(k, v);
  e.append(...kids.filter(k => k !== null && k !== undefined));
  return e;
}
const AREAS = [["drive", "Shared drive"], ["lacerte", "Lacerte"], ["printing", "Printing"], ["computer", "Computer"]];
const drafts = {};
let state = null;

async function api(path, body) {
  const r = await fetch(path, body ? {method: "POST", headers: {"Content-Type": "application/json"}, body: JSON.stringify(body)} : {});
  const data = await r.json();
  if (r.status === 401) { $("desk").hidden = true; $("login").hidden = false; $("pw").focus(); }
  if (!r.ok) throw new Error(data.error || "Station error");
  return data;
}
function toast(t) { $("toast").textContent = t; clearTimeout(toast.t); toast.t = setTimeout(() => $("toast").textContent = "", 5000); }
async function act(fn, done) { try { await fn(); toast(done); await refresh(); } catch (e) { toast(e.message); } }
function ago(ts) {
  const s = Math.max(0, state.now - ts);
  if (!ts) return "never";
  return s < 90 ? "just now" : s < 5400 ? Math.round(s / 60) + " min ago" : s < 129600 ? Math.round(s / 3600) + " hr ago" : Math.round(s / 86400) + " days ago";
}
function show(...kids) { $("dialog-body").replaceChildren(...kids); $("dialog").showModal(); }

function fixButton(m, f) {
  if (!f.fix) return null;
  const c = f.command;
  if (c && (c.state === "waiting" || c.state === "sent")) return el("button", {disabled: true}, "Fix is on its way");
  return el("button", {className: "go", onclick: () => act(() => api("/api/run-fix", {machine: m.name, fix: f.fix}), "Sent to " + m.name)}, f.fix_label);
}
const needsYou = f => !f.ignored && (f.gave_up || !f.fix || f.tier === "ask" || (f.command && f.command.state === "failed"));
function ignoreButton(m, f) {
  return el("button", {onclick: () => { $("dialog").close(); act(() => api("/api/ignore", {machine: m.name, id: f.id, undo: f.ignored}), f.ignored ? "It will show again" : "Hidden. It is still on the board below."); }}, f.ignored ? "Show this again" : "Stop showing this");
}

function needCard(cls, title, detail, ...buttons) {
  return el("article", {className: "need " + cls}, el("strong", {}, title), el("p", {}, detail), el("div", {className: "act"}, ...buttons));
}
function ticketCard(t) {
  const box = el("textarea", {placeholder: "Write an answer. It shows up in their Help window.", value: drafts[t.id] || "", oninput: e => drafts[t.id] = e.target.value});
  box.setAttribute("aria-label", "Answer for " + t.machine);
  const send = close => act(async () => { await api("/api/answer", {id: t.id, reply: box.value, close}); delete drafts[t.id]; }, close ? "Question closed" : "Answer sent");
  const c = needCard("ask", `${t.user || "Someone"} on ${t.machine} asks: ${t.text}`, t.note || "No matching problem was found on that computer.",
    el("button", {className: "go", onclick: () => send(false)}, "Send answer"), el("button", {onclick: () => send(true)}, "Close question"));
  c.append(box);
  return c;
}

function draw() {
  const s = state, needs = [];
  const sharedTitles = new Set(s.shared.map(x => x.title));
  for (const x of s.shared) needs.push(needCard("", x.title, `${x.machines.length} computers see this at once (${x.machines.join(", ")}), so check the server, printer or network first, not the computers.`));
  for (const t of s.tickets) needs.push(ticketCard(t));
  for (const m of s.machines) for (const f of m.findings)
    if (needsYou(f) && !sharedTitles.has(f.title))
      needs.push(needCard(f.level === "bad" ? "" : "warn", `${m.name}: ${f.title}`,
        f.detail + (f.command && f.command.state === "failed" ? "\nLast try failed: " + (f.command.detail || "no reason given") : ""), fixButton(m, f), ignoreButton(m, f)));
  for (const b of s.firewalls) for (const p of b.problems) needs.push(needCard("", `Firewalla ${b.name}: ${p}`, "Open the Firewalla app, pick this box, then Settings, to update or check it."));
  if (s.cert_expires && s.cert_expires - s.now < 30 * 86400) needs.push(needCard("warn", "The station's certificate runs out soon", "Follow 'Renew the certificate' in the setup guide, or the helpers will stop reporting."));

  $("headline").textContent = !s.machines.length ? "No computers added yet"
    : needs.length ? `${needs.length} ${needs.length === 1 ? "thing needs" : "things need"} you` : "Nothing needs you";
  $("subline").textContent = !s.machines.length ? "Press Add a computer to connect the first one."
    : `${s.fixed_week} ${s.fixed_week === 1 ? "problem" : "problems"} fixed without you in the last 7 days.`;
  // Do not redraw under someone who is typing an answer.
  if (!(document.activeElement && document.activeElement.tagName === "TEXTAREA")) $("needs").replaceChildren(...needs);

  $("board").replaceChildren(
    el("thead", {}, el("tr", {}, el("th", {}, "Computer"), ...AREAS.map(a => el("th", {}, a[1])))),
    el("tbody", {}, ...s.machines.map(m => el("tr", {},
      el("th", {scope: "row"}, el("button", {className: "name", onclick: () => show(el("h2", {}, m.name),
        el("p", {}, `${m.os || "Unknown Windows version"}, ${m.arch === "ARM64" ? "ARM" : "Intel or AMD"} processor`),
        el("p", {}, "Removing it here stops it reporting. To take the helper off that computer too, run Uninstall-SBSupport.ps1 on it."),
        el("button", {onclick: () => { $("dialog").close(); act(() => api("/api/remove-computer", {machine: m.name}), m.name + " removed"); }}, "Remove from dashboard"))}, m.name), el("small", {}, `${m.user || "Nobody signed in"}, seen ${ago(m.seen)}`)),
      ...AREAS.map(([a]) => {
        if (!m.online) return el("td", {}, el("span", {className: "off"}, "Not reporting"));
        const fs = m.findings.filter(f => f.area === a);
        if (!fs.length) return el("td", {}, (a === "drive" || a === "lacerte") && !m.helper
          ? el("span", {className: "off"}, "No one signed in") : el("span", {className: "ok"}, "OK"));
        const quiet = fs.every(f => f.ignored), bad = fs.some(f => f.level === "bad" && !f.ignored);
        return el("td", {}, el("button", {className: quiet ? "off" : bad ? "bad-cell" : "warn-cell", onclick: () => show(
          el("h2", {}, m.name), ...fs.flatMap(f => [el("p", {}, el("strong", {}, f.title)), el("p", {}, f.detail), fixButton(m, f), f.ignored ? ignoreButton(m, f) : null].filter(Boolean)))},
          quiet ? "Hidden problem" : fs.length > 1 ? `See ${fs.length} problems` : "See problem"));
      })))));

  $("firewalls").replaceChildren(...(s.firewalls.length ? s.firewalls.map(b => el("div", {className: "row"},
      el("span", {}, b.name, el("small", {}, `${b.model}, version ${b.version}`)),
      el("span", {className: b.problems.length ? "alert" : ""}, b.problems.length ? "Needs attention" : "Up to date", el("small", {}, `${b.alarms} alarms, ${b.rules} rules`)))) : []),
    ...(s.firewall_error === "not-connected" && !s.firewalls.length ? [el("p", {className: "empty"}, "Not connected. Add your Firewalla MSP address and token to the station's settings file.")]
      : s.firewall_error && s.firewall_error !== "not-connected" ? [el("p", {className: "empty"}, s.firewall_error)] : []));
  $("repeats").replaceChildren(...(s.repeats.length ? s.repeats.map(r => el("div", {className: "row"},
      el("span", {}, r.machine, el("small", {}, r.label)), el("span", {}, `${r.n} times this week`)))
    : [el("p", {className: "empty"}, "Nothing has needed the same fix three times this week. When something does, it shows here so you can go after the cause.")]));
  $("log").replaceChildren(...s.events.slice(0, 25).map(e => el("li", {}, el("time", {}, ago(e.ts)), el("span", {}, e.machine),
    el("span", {}, ({found: "Found: ", cleared: "Gone: ", fixed: "Fixed. ", failed: "Fix failed. ", queued: "Sent fix: ", asked: "Asked: "}[e.kind] || "") + e.text))));
}

async function refresh() {
  try { state = await api("/api/state"); $("login").hidden = true; $("desk").hidden = false; draw(); }
  catch (e) { if (state && $("login").hidden) $("subline").textContent = "The station is not answering. This page is showing old information."; }
}
$("login").onsubmit = async e => {
  e.preventDefault();
  try { await api("/api/login", {password: $("pw").value}); $("pw").value = ""; $("login-error").textContent = ""; refresh(); }
  catch (x) { $("login-error").textContent = x.message; }
};
$("add").onclick = async () => {
  try {
    const r = await api("/api/add-computer", {});
    show(el("h2", {}, "Add a computer"),
      el("p", {}, "On that computer, open PowerShell as administrator inside the agent folder and paste this. The code works once and lasts an hour."),
      el("pre", {}, `powershell -ExecutionPolicy Bypass -File .\\Install-SBSupport.ps1 -Station ${location.origin} -Code ${r.code} -Thumbprint ${r.thumbprint}`));
  } catch (e) { toast(e.message); }
};
refresh();
setInterval(refresh, 10000);
