# What is next

Version 0.1 is done when one test VM has run it for a week, and then all the VMs.

**Next**

1. Run on one VM for a week. Check that "Lacerte is looking on C:" lines up with real complaints.
2. Turn on alerts through n8n.
3. Decide on Firewalla MSP.

**Parked until 0.1 has run for a month**

- QuickBooks checks. It rarely breaks.
- Pi print server. Try the direct printer test in PRINTERS.md first.
- Automatic Firewalla changes. A wrong rule can cut off both offices.
- Watching CVE feeds. For now, raise `minimum_version` when Firewalla ships a security release.
- A helper for the Macs.
- Helpers that update themselves. That path could also be used to push bad code everywhere.
- Pressing Tool Hub buttons automatically.

To add a problem: write a check and a fix in `agent/SBSupport.Core.psm1`, add the fix to the list in `station/station.py`, and add a test. A test fails if the two lists differ.
