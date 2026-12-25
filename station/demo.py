"""Made-up office for looking at the dashboard. Nothing here is real."""
import json, time


def fill(s):
    def add(name, user, arch="AMD64"):
        s.q("INSERT INTO machines(name,user,os,arch,seen_system,seen_user,system_hash,user_hash) VALUES(?,?,?,?,?,?,?,?)",
            name, user, "Windows 11 Pro", arch, time.time(), time.time(), name + "s", name + "u")

    def find(m, role, fid, area, level, title, detail, fix=None):
        s.report(m, role, {"os": "Windows 11 Pro", "arch": "AMD64", "user": dict(names)[m], "findings": [dict(
            id=fid, area=area, level=level, title=title, detail=detail, fix=fix)]})
    names = [("TAXVM-01", "Avery"), ("TAXVM-02", "Jordan"), ("TAXVM-03", "Sam"), ("TAXVM-04", "Riley"), ("MACWIN-01", "Casey")]
    for n, u in names:
        add(n, u, "ARM64" if n.startswith("MAC") else "AMD64")
    find("TAXVM-02", "user", "lacerte-local-path", "lacerte", "bad", "Lacerte 2024 is looking on C: instead of Y:",
         "Individual: C:\\Lacerte\\24tax\\IDATA should be Y:\\24tax\\IDATA. The folder on Y: exists. "
         "Close Lacerte on this computer first.", "lacerte-paths")
    find("TAXVM-04", "system", "disk-low", "computer", "warn", "Only 14 GB free on C:",
         "Lag has started here before when space ran out. Make room or grow the virtual disk.")
    find("MACWIN-01", "system", "pdf-printer-arm", "printing", "warn", "Lacerte's PDF printer cannot install on this computer",
         "This is Windows on ARM. Lacerte's installer brings a PDF driver that does not work here.")
    for m, fix, n, d in (("TAXVM-01", "map-drive", 6, "Y: is back"), ("TAXVM-03", "remove-dead-redirects", 4, "Removed 3 leftover printers")):
        for _ in range(n):
            s.report(m, "system" if fix.startswith("remove") else "user", {"user": dict(names)[m], "os": "Windows 11 Pro",
                     "arch": "AMD64", "fixes": [{"fix": fix, "ok": True, "detail": d}]})
    s.ticket("TAXVM-02", {"user": "Jordan", "text": "My Lacerte client list is empty for 2024"})
    s.save_boxes([dict(gid="1", name="Main office", model="gold_pro", version="1.984", online=True, alarmCount=12, ruleCount=41),
                  dict(gid="2", name="Satellite office", model="gold", version="1.983", online=True, alarmCount=3, ruleCount=18)])
