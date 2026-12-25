# Printers, Macs and Windows on ARM

## Why printers pile up

Every remote session can make a new printer port, and Windows does not always reuse the old ones. Microsoft reports slow sign-ins and [printers failing to appear once there are 250 or more](https://learn.microsoft.com/en-us/archive/blogs/supportingwindows/performance-issues-due-to-inactive-terminal-server-ports). The dead ones are marked "Inactive TS Port" [in the registry](https://woshub.com/inactive-ts-ports-printer-windows/). The helper deletes only those, then restarts the print service. No reboot.

The helper also removes a `Canon (redirected 5)` printer when nothing is running in session 5 any more.

## Try this before building a Pi print server

Take the Mac out of it. If the VM can reach the printer over the office network or VPN:

1. In the VM, add the Canon by its IP address, with Canon's own Windows driver.
2. In Windows App on the Mac, edit the PC, open **Devices & Audio**, and turn **Printers** off.
3. Print from the VM.

The job then goes straight from the VM to the printer. Nothing is redirected, so nothing piles up.

A Pi print server is worth it if this fails, for example if the printer sits somewhere the VMs cannot reach. A Pi alone does not cure the pile-up: if the Macs still redirect printers, the ports still build up.

## Windows on ARM: "Amyuni Document Converter 450 may not work correctly"

Lacerte prints to PDF through a printer driver made by Amyuni. Normal programs built for Intel run on ARM because Windows translates them. Drivers are not translated, so the Intel driver cannot load. **Add printer** in that window will not help. Press **Cancel**. In [one report](https://accountants.intuit.com/community/lacerte-product-discussions-2/possible-workaround-to-printing-to-pdf-using-parralles-on-mac-55158), Lacerte itself still ran.

Options, safest first:

1. Run Lacerte on an Intel or AMD VM, and use the Mac to connect to it.
2. Print to **Microsoft Print to PDF**. Intuit staff [suggest this](https://accountants.intuit.com/community/ideas/pdf-printer-does-not-work-with-arm-processor-22384). A user replied that sending to SmartVault and e-sign still failed.
3. Use Amyuni's ARM driver. Amyuni [does make one](https://www.amyuni.com/WebHelp/Amyuni_Document_Converter/Using_the_Developer_Amyuni_Converter.htm). Two people in the thread above got printing working with a newer Amyuni driver from another company's support page, and one of them got SmartVault and e-sign back. It has to be redone whenever Lacerte reinstalls its own. That driver is licensed to the other company, so ask Amyuni about a license before using it at work.
