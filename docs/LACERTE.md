# How Lacerte finds its files

`YY` is the tax year. `N` is its last digit, so 2024 files end in `.w4`.

1. The program runs from the local folder, `C:\Lacerte\YYtax`. From 2024 on, the program itself sits one level down, in a folder named after its version. [Intuit: background updates](https://accountants.intuit.com/support/en-us/help-article/update-products/new-2024-lacerte-silent-updater/L5Wm9Gxsx_US_en_US)
2. `NETDIR.wN` in that folder holds the **system file path**, for example `Y:\24tax`. [Community thread](https://accountants.intuit.com/community/lacerte-tax-discussions/discussion/where-does-lacerte-store-the-system-file-path-and-option-path/00/37385)
3. Inside the system file path, `OptionYY\OPINDEX` says which settings file belongs to which user. It is binary. **Never edit it.**
4. `OPT001.wN`, `OPT002.wN` and so on each hold one person's settings. `OPMaster.wN` holds the settings that new users start with. All are plain text.
5. In each section of those files, line `1=` is the data path and `1395=` is the shared K-1 path. [LacerteTaxTools](https://github.com/keithrlucier/LacerteTaxTools)

| Folder | Returns | | Folder | Returns |
|---|---|---|---|---|
| IDATA | Individual | | FDATA | Fiduciary |
| PDATA | Partnership | | RDATA | Exempt organization |
| CDATA | Corporation | | TDATA | Estate |
| SDATA | S corporation | | | |

So "Lacerte went back to C:" usually means a line in an `OPTnnn` file says C:. Each year and each kind of return has its own line, which is why one year can break while the others work.

## A likely cause

Intuit's own steps for a [data path error](https://accountants.intuit.com/support/en-us/help-article/system-responses/insufficient-user-rights-data-path-drive-path/L8oY53fRm_US_en_US) have the user disconnect the drive, open Lacerte, and pick a C: path when it asks. So opening Lacerte while Y: is down can lead a user to C:. If that is what happens here, keeping Y: connected prevents most of it. **This is a guess until the logs show it.** On the dashboard, look for "Y: is not connected" shortly before "Lacerte is looking on C:" on the same computer. If the C: path shows up without a drive drop, suspect a new user copied from `OPMaster`, or a reinstall.

## What the fix does

"Point Lacerte back at the shared drive" changes a line only when all of these are true:

- It points inside the local Lacerte folder.
- The matching folder on the shared drive exists.
- There are no client files in the local folder.
- Lacerte is closed on this computer, and nobody has the settings file open.

It copies the old file to `%LocalAppData%\SB-Support\backups` first. To undo, copy it back.

Have everyone who uses that year close Lacerte first. The settings files are shared, and a copy that is still running could write its old settings back when it closes. We have not been able to test that.

## Other known fixes

| Problem | Fix |
|---|---|
| Will not update, or e-file error 702 | Tool Hub, or `WebSetupYY.exe /force`. Or rename `SetupYY` in the system file path. |
| "Shared File Path is being Updated" | Only one computer may update at a time. Restart the workstations, then the server if needed. |
| Error 12002 or "timed out" | Firewall or internet. Try updating another year to tell which. |
| One user only | Rename that user's `wYYtax.ini` in `%AppData%\Lacerte`. |
| Duplicate clients, database errors | Tool Hub, Data tab, CLPack. Back up first. |

Sources: [update problems](https://accountants.intuit.com/support/en-us/help-article/update-products/troubleshooting-update-issues-lacerte/L1C0iuuRx_US_en_US), [Tool Hub](https://accountants.intuit.com/support/en-us/help-article/system-responses/fix-common-problems-errors-lacerte-tool-hub/L9R7PETvi_US_en_US), [ini files](https://accountants.intuit.com/support/en-us/help-article/file-management/locating-lacerte-ini-files/L6bswd7h5_US_en_US).

The Tool Hub is a program with buttons. We found no documented way to run its tools from a script, so the helper does not press them.
