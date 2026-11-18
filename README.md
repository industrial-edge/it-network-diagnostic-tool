# Industrial Edge Quick Setup Network Diagnostic Tool for Information Technology (IT)

A self-contained PowerShell tool that checks the network path from an engineer's laptop to an Industrial Edge Device (IED) / Industrial Edge Virtual Device (IEVD) and the Industrial Edge Management (IEM) Cloud, layer by layer (Open Systems Interconnection (OSI) Layers 1-7), and produces a pass/warn/fail report with remediation suggestions.

> **Audience: IT / network-facing tool.** This is an **IT-side** diagnostic tool. Use it when the **Quick Set Up** tool fails or gets stuck onboarding an IED/IEVD to IEM Cloud, so you can pinpoint whether the problem is a network/firewall/Domain Name System (DNS)/proxy issue on the IT side **before** escalating to Siemens Support.

Below you can find the structure of this document:

- [Description](#description)
  - [Overview](#overview)
  - [Architecture](#architecture)
- [Prerequisites](#prerequisites)
- [Dependencies](#dependencies)
- [Installation](#installation)
- [Usage](#usage)
  - [Step-by-step](#step-by-step)
  - [Parameters](#parameters)
  - [Output](#output)
- [Diagnostic Coverage](#diagnostic-coverage)
- [Documentation](#documentation)
- [Support](#support)
- [Contribution](#contribution)
- [Licence and Legal Information](#licence-and-legal-information)

## Description

### Overview

When onboarding an Edge Device to IEM Cloud fails, the root cause is usually somewhere in the network path, and not in the IEM itself. This tool walks through that path in OSI layer order (Physical → Data Link → Network → Transport → Session → Application) from the machine it's run on, and reports a `PASS`, `WARN`, or `FAIL` for each check, with a short suggested fix for every failure.

It is intended to be handed to a field engineer, IT administrator, or support person to run **before** escalating an onboarding/connectivity issue, so the failing layer is already identified. In particular, if the **Quick Set Up** tool fails, times out, or can't reach/register the Edge Device, run this tool on the same laptop/network first. It will tell you whether the issue sits on the **IT side** (firewall, DNS, proxy, routing, Network Address Translation (NAT), Transport Layer Security (TLS) inspection, etc.) rather than in the Edge Device or IEM Cloud configuration itself.

### Architecture

The checks are the same regardless of device type, but the topology being diagnosed differs slightly depending on whether you're onboarding a physical IED or an IEVD:

> **The script itself has no IED/IEVD-specific logic and requires no changes for either.** Every check just tests the `-EdgeDeviceIP` you provide (ping, Address Resolution Protocol (ARP), DNS, Transmission Control Protocol (TCP) ports, Hypertext Transfer Protocol Secure (HTTPS)/TLS). It has no awareness of whether that Internet Protocol (IP) address belongs to a physical device or a Virtual Machine (VM). Whether the results are meaningful depends entirely on the network topology behind that IP (see the NAT vs. Bridge note below), not on the tool.

**Onboarding an IED (physical device)**

![IED network diagnosis architecture](docs/graphics/IED.png)

**Onboarding an IEVD (virtual device)**

![IEVD network diagnosis architecture](docs/graphics/IEVD.png)

> Note the NAT vs. Bridge distinction in the IEVD diagram: if the IEVD's virtual network adapter is in **NAT** mode, the engineer laptop reaches it through the hypervisor's internal Host Operating System (OS) path rather than the real Network Interface Card (NIC)/Plant Local Area Network (LAN), and so Layer 1/2 checks (link state, ARP, subnet match) won't reflect a real network path. Use **Bridge** mode so the IEVD gets a routable IP on the Plant LAN/Wide Area Network (WAN), matching the IED topology above.

## Prerequisites

- Windows laptop with network access to the Edge Device (local/Operational Technology (OT) network) and outbound access towards IEM Cloud (or the network path being diagnosed)
- The IP address of the Edge Device (IED or IEVD) you want to diagnose
- Administrator/elevated PowerShell session recommended (some checks, e.g. time sync via `w32tm`, are more reliable when elevated)

## Dependencies

No third-party installers or downloads required. Everything the tool uses comes built into Windows by default:

- PowerShell 5.1+ (included with Windows by default)
- Built-in Windows cmdlets/tools already present on any Windows machine: `Get-NetAdapter`, `Get-NetRoute`, `Get-NetIPAddress`, `Get-NetNeighbor`, `Test-Connection`, `Test-NetConnection`, `Resolve-DnsName`, `Invoke-WebRequest`, `arp`, `w32tm`

There is nothing extra to download or install before running the tool.

## Installation

There is nothing to install or compile. Just get a copy of the `src` folder onto the laptop you'll run the diagnostic from.

1. On the repository's web page, use **Code → Download ZIP** (or equivalent) to download the project as a ZIP file.
2. Extract the ZIP anywhere on the laptop.
3. You now have the `src` folder (containing `Run-Diagnostic.ps1` and the `Modules` subfolder) ready to run and no further setup needed.

## Usage

### Step-by-step

> **Shortcut:** You can skip steps 1-2 below by simply right-clicking `Run-Diagnostic.ps1` in File Explorer and choosing **Run with PowerShell** (or, if elevation is needed, open an Administrator PowerShell window first). You may still need step 3 if script execution is blocked, and you'll be prompted for the Edge Device IP as in step 5.

1. Open **Windows PowerShell** (right-click → *Run as Administrator* recommended) on the laptop.
2. Navigate to the `src` folder:
   ```powershell
   cd "C:\path\to\src"
   ```
3. If script execution is blocked on this machine, allow the script to run for this session only:
   ```powershell
   Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
   ```
4. Run the tool:
   ```powershell
   .\Run-Diagnostic.ps1
   ```
5. When prompted, enter the **Edge Device IP address** (e.g. `192.0.2.100`). This is the IED/IEVD you're trying to onboard/troubleshoot.

   ![Edge Device IP prompt](docs/graphics/enterIP.png)

6. Enter the optional **IEM Cloud HTTPS URL** when prompted, or press Enter to skip. After local device checks, the tool checks **IE Hub first**, followed by **IEM Cloud** if a URL was supplied. IEM Cloud checks cover DNS, the URL's TCP port, HTTPS, and TLS; they run from this machine and do not verify Edge Device registration or the Edge Device's own cloud connection. Each check prints `[PASS]`, `[WARN]`, `[FAIL]`, or `[SKIP]`; failures include a suggestion where available.

   ![Checks running in console](docs/graphics/working.png)
   ![Checks running in console continued](docs/graphics/working2.png)
   ![Checks running in console continued](docs/graphics/working3.png)

7. Review the **DIAGNOSTIC REPORT SUMMARY** table and totals printed at the end.
8. A Comma-Separated Values (CSV) report (`DiagnosticReport-<timestamp>.csv`) is automatically saved in the `src` folder. Attach this file when escalating an issue.

### Parameters

You can also supply parameters up front instead of being prompted, and override the defaults:

| Parameter | Default | Description |
|---|---|---|
| `-EdgeDeviceIP` | *(prompted if omitted)* | IP address of the Edge Device (IED/IEVD) to test |
| `-IEHubHost` | `iehub.eu1.edge.siemens.cloud` | IE Hub hostname, checked first. The former `-IEMHost` name remains an alias for this parameter. Supply a hostname only, not a URL. |
| `-IEMURL` | *(prompted if omitted; Enter skips)* | Optional actual IEM Cloud HTTPS URL, checked after IE Hub. Hostname and port are derived from this URL. Pass `-IEMURL ""` to skip without prompting. |
| `-RequiredEndpoints` | *(none)* | Additional hostnames to validate against the endpoint allowlist check |
| `-QualitySampleCount` | `10` | Number of Internet Control Message Protocol (ICMP) samples used for the optional IE Hub ICMP quality check. No replies results in `SKIP`, not an HTTPS failure. |
| `-NTPMaxSkewSeconds` | `120` | Max allowed clock skew (seconds) before the time sync check fails |
| `-MaxPacketLossPercent` | `20` | ICMP packet loss % threshold above which the optional ICMP quality check reports `WARN` when replies are available |
| `-MaxAvgLatencyMs` | `200` | Average ICMP latency (ms) threshold above which the optional ICMP quality check reports `WARN` |
| `-SkipSiemensDomainChecks` | `$false` | Switch to skip the built-in Siemens IEM↔IE Hub domain allowlist checks (e.g. for non-Siemens-cloud/fully on-prem setups) |
| `-CustomDNSServer` | *(none, skipped if omitted)* | IP address of a specific/internal DNS server to test `-IEHubHost` resolution against, in addition to the system-default and fallback (8.8.8.8) DNS checks. IEM Cloud uses the system resolver. |

Example:

```powershell
.\Run-Diagnostic.ps1 -EdgeDeviceIP 192.0.2.100 -IEMURL "https://<iem_cloud_name>-<iehub_name>.iem.eu1.edge.siemens.cloud" -CustomDNSServer 192.0.2.53
```

The meaning of `-IEMURL` has changed: it now selects the optional IEM Cloud target, not the IE Hub application check. Existing commands that pass an IE Hub URL to this parameter should remove it or replace it with the actual IEM Cloud URL. Report check names are prefixed with `IE Hub /` or `IEM Cloud /` to distinguish the targets.

### Output

- **Console**: live `[CHECK]` / `[PASS]` / `[WARN]` / `[FAIL]` output per layer, with a summary table and totals at the end.

  ![Diagnostic report summary](docs/graphics/Diagnosticreport.png)
  
  When failures occur, the summary table pinpoints exactly which layer and check failed. For example, Layer 5 (Session) failures indicate the Edge Device IP address is unreachable, suggesting you should verify the IP address is correct and the device is powered on.
  
  ![Diagnostic report with failures](docs/graphics/failure.png)

- **CSV report**: `DiagnosticReport-<yyyyMMdd-HHmmss>.csv`, saved next to `Run-Diagnostic.ps1`, containing `Layer`, `Check`, `Status`, and `Detail` for every check . This is useful for attaching to a support ticket or comparing runs over time.

  ![CSV report opened in Excel](docs/graphics/reportcsv.png)
  ![CSV report opened in Excel continued](docs/graphics/reportcsv2.png)
  ![CSV report opened in Excel continued](docs/graphics/reportcsv3.png)

  A sample CSV report (a healthy run, no failures) is included in the `src` folder for reference: [DiagnosticReport-20260924-134938.csv](src/DiagnosticReport-20260924-134938.csv).

> **Note:** `[WARN]` results indicate conditions to review in context (e.g., private IP requiring NAT or elevated ICMP latency). The optional `ICMP Quality (Optional)` check reports `SKIP` when no replies are received: latency and packet loss cannot be assessed, and this does not indicate an HTTPS failure. Use TCP/HTTPS results to assess service connectivity; ICMP results alone do not establish onboarding success or failure.

> **Privacy Note:** All screenshots and sample CSV reports in this repository use Request for Comments (RFC) 5737 documentation IP addresses (e.g., `192.0.2.x`) or have private IP addresses blurred for security. When you run the diagnostic, it will show your actual network IPs in the output.

## Diagnostic Coverage

A quick summary of what each layer checks:

| Layer | What's checked |
|---|---|
| Physical / Data Link | NIC/link state, ARP + subnet match to Edge Device |
| Network | Dynamic Host Configuration Protocol (DHCP)/Automatic Private IP Addressing (APIPA), gateway reachability, DNS + fallback DNS + custom DNS server (optional), routable IP/NAT, Virtual Private Network (VPN) route conflict, NTP time sync, optional ICMP quality (loss/latency/jitter; skipped if no replies) |
| Transport | Port 443 (HTTPS), proxy detection, endpoint allowlist validation, Siemens IEM↔IE Hub domain allowlist |
| Session | Engineer ↔ Edge Device reachability, Edge ↔ IEM Cloud (inferred), IEM Cloud registration (inferred) |
| Application | HTTPS connectivity, TLS certificate validity, TLS inspection heuristic |

For the full list of failure scenarios and which checks/features implement them, see [Scenarios.md](docs/Scenarios.md).

## Documentation

- [Scenarios.md](docs/Scenarios.md) — failure scenarios and diagnostic feature mapping
- [Industrial Edge Hub](https://iehub.eu1.edge.siemens.cloud/#/documentation)
- [Industrial Edge Documentation](https://docs.industrial-operations-x.siemens.cloud/p/industrial-edge)

## Support

Attach the generated `DiagnosticReport-<timestamp>.csv` file and the console output when raising an issue or escalating to Siemens Support.

## Contribution

Thank you for your interest in contributing. Anybody is free to report bugs, unclear documentation, and other problems regarding this repository in the Issues section. Additionally everybody is free to propose any changes to this repository using Pull Requests.

If you haven't previously signed the [Siemens Contributor License Agreement](https://cla-assistant.io/industrial-edge/) (CLA), the system will automatically prompt you to do so when you submit your Pull Request. This can be conveniently done through the CLA Assistant's online platform. Once the CLA is signed, your Pull Request will automatically be cleared and made ready for merging if all other test stages succeed.

## Licence and Legal Information

Please read the [Legal information](LICENSE.md).
