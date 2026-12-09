---
name: Drive report
about: Tell us whether a drive reports health correctly or incorrectly
title: "[Drive] <model> via <connection>: works / doesn't work"
labels: drive-report
assignees: ''
---

<!-- Thanks! Drive reports build our compatibility list. Please hide the serial number. -->

**Result**
- [ ] Health reports correctly
- [ ] Health reports incorrectly (wrong values / wrong status)
- [ ] Health shows UNKNOWN (no SMART data)
- [ ] Other feature problem (Fake Check / Speed test / Surface scan)

**Drive**
- Manufacturer and model (as shown in TrueDrive):
- Capacity:
- Type: internal Apple SSD / NVMe / SATA SSD / HDD / USB SSD / USB flash drive / SD / microSD / CF / CFexpress
- Firmware (if shown):

**Connection**
- How it's connected: internal / Thunderbolt / USB-C / USB-A / built-in SD reader / USB card reader / dock or hub
- Enclosure / adapter / reader model (if any):
- USB bridge chip (if known, e.g. from System Information → USB):

**System**
- macOS version:
- Mac model:
- TrueDrive version:
- smartmontools installed? yes / no

**What TrueDrive shows**
Status, health %, and any value that looks wrong. A screenshot of the Health tab is ideal.

**What you expected / reference values**
e.g. values from the manufacturer's tool, `smartctl -a`, or another OS.

<details>
<summary>Raw SMART table or <code>truedrive-cli health diskN</code> output (optional)</summary>

```
paste here
```

</details>
