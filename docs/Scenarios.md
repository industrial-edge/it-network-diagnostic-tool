# Network Diagnostic Tool Features based on Failure Scenarios Observed in the Quick Setup Tool 

In this document we outline the representative Information Technology (IT) network failure scenarios we identified during functional testing of the Quick Setup Tool, and the diagnostic features actually implemented in the tool (`Run-Diagnostic.ps1` / `Modules/*.psm1`) to address each scenario.

> Note: the tool runs on the **engineer's machine**, not on the Edge Device itself. Checks described as verifying "the edge device" configuration below actually verify the local machine's network configuration on the path to the Edge Device / Industrial Edge Management (IEM) Cloud, since the tool has no direct access to the Edge Device's Operating System (OS). Checks about the Edge Device's own cloud connection/registration are **inferred**, not directly queried.

## Scenario 1 — Dynamic Host Configuration Protocol (DHCP) Failure

**Root Causes**
- Edge device not configured for DHCP
- DHCP server down or unreachable

**Diagnostic Features**
- Verify this machine has a valid Internet Protocol (IP) address (not Automatic Private IP Addressing (APIPA) 169.254.x.x)

---

## Scenario 2 — Firewall Blocking Outbound Traffic

**Root Causes**
- Firewall blocking required outbound ports
- IEM Cloud endpoints not allow-listed

**Diagnostic Features**
- Verify outbound Transmission Control Protocol (TCP) 443 (Hypertext Transfer Protocol Secure (HTTPS)) is open to the IEM Cloud host
- Test HTTPS connectivity to the IEM Cloud endpoint
- Validate reachability of required endpoints against an allowlist (Domain Name System (DNS) resolution + port check)
- Detect system-level proxy configuration (registry-based) that may affect outbound routing

---

## Scenario 3 — DNS Resolution Failure

**Root Causes**
- DNS server unreachable or down
- Corporate DNS blocking public IEM Cloud endpoints
- DNS requests blocked by firewall

**Diagnostic Features**
- Resolve the IEM Cloud hostname via the system-configured DNS
- Test resolution using fallback public DNS (8.8.8.8) for comparison

---

## Scenario 4 — Routing / Gateway Misconfiguration

**Root Causes**
- Wrong default gateway configured
- Router not forwarding traffic to internet
- Missing static routes on router

**Diagnostic Features**
- Verify a default gateway is configured on this machine
- Test reachability (ping) of the default gateway
- Test whether the gateway subnet has outbound internet access (TCP to 8.8.8.8:53)

--- 

## Scenario 5 — End-to-End Connectivity Awareness

**Root Causes**
- Engineer device cannot reach Edge Device on local network
- Edge Device not registered or connected to IEM Cloud
- IEM Cloud does not show Edge Device as online

**Diagnostic Features**
- Verify engineer device can reach Edge Device locally (ICMP)
- Infer Edge Device → IEM Cloud connectivity based on local Edge reachability + this machine's HTTPS reachability to IEM Cloud (not a direct check of the Edge Device)
- Infer IEM Cloud registration/reachability status based on the cloud endpoint's Hypertext Transfer Protocol (HTTP) response (not a direct registration check)

---

## Scenario 6 — No Internet Access / Private IP Without Gateway Connectivity

**Root Causes**
- Device assigned a private IP with no internet-routable path
- Subnet gateway does not have internet access

**Diagnostic Features**
- Verify this machine's IP is publicly routable, or flag it as private (requires Network Address Translation (NAT) at the gateway)
- Test if the gateway subnet has internet access

---

## Additional Checks Implemented 

These checks exist in the tool as general Open Systems Interconnection (OSI)-layer diagnostics and aren't mapped to one of the specific scenarios above:

- **Physical/Data Link**: active Network Interface Card (NIC) and link-state detection, Address Resolution Protocol (ARP) reachability to the Edge Device, subnet match between this machine and the Edge Device
- **Network**: Virtual Private Network (VPN) route conflict detection, system time synchronization (Network Time Protocol (NTP)) status/skew, Internet Control Message Protocol (ICMP)-based network quality (packet loss, latency, jitter)
- **Application**: Transport Layer Security (TLS) certificate validity/expiry for the IEM Cloud endpoint, and a TLS inspection heuristic to flag corporate Secure Sockets Layer (SSL)-inspecting proxies