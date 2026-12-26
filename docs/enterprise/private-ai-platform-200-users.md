# Private AI Platform for a 200-User Organisation — Solution Design

> Design for an in-house, agentic AI platform running open-weight models inside the company's own
> Azure subscription in the UAE, with a costed alternative on company-owned servers.
>
> **Status:** Draft for review · **Date:** 2026-12-25 · **Type:** Design only, no implementation
>
> Prices are public list prices in USD, excluding VAT and enterprise discounts, checked in December 2026.
> Items marked ⚠ must be confirmed before money is committed.

## Contents

1. [Executive summary](#1-executive-summary)
2. [Scope, inputs and assumptions](#2-scope-inputs-and-assumptions)
3. [Requirements](#3-requirements)
4. [Architecture](#4-architecture)
5. [Models](#5-models)
6. [Capacity and system requirements](#6-capacity-and-system-requirements)
7. [Hosting: Azure or owned servers](#7-hosting-azure-or-owned-servers)
8. [Security design](#8-security-design)
9. [Agentic way of working](#9-agentic-way-of-working)
10. [Chat interface and IDE access](#10-chat-interface-and-ide-access)
11. [Knowledge and company data](#11-knowledge-and-company-data)
12. [Tools and technology choices](#12-tools-and-technology-choices)
13. [Availability, backup and recovery](#13-availability-backup-and-recovery)
14. [Compliance](#14-compliance)
15. [Cost](#15-cost)
16. [Implementation plan](#16-implementation-plan)
17. [Operating model](#17-operating-model)
18. [Risks](#18-risks)
19. [Decisions and open questions](#19-decisions-and-open-questions)
20. [What can be reused from PAIEP](#20-what-can-be-reused-from-paiep)
21. [Future improvements](#21-future-improvements)
22. [References](#22-references)

---

## 1. Executive summary

**Recommendation:** run the platform in a locked-down Azure subscription in **UAE North**, on Kubernetes
(AKS), with **six full GPUs plus two half GPUs spread over two availability zones**. Prove it with a
25-user pilot before reserving any hardware.

| Topic | Recommendation |
|-------|----------------|
| Hosting | Azure UAE North, private network only, no public endpoints |
| GPUs | NVIDIA RTX PRO 6000 (96 GB): 6 full + 2 half |
| Models | Qwen3.8-27B for coding and agents; gpt-oss-120b for general work. Both Apache 2.0 |
| Chat | A private web chat for everyone, similar to ChatGPT, Claude or Gemini (Open WebUI) |
| IDEs | Yes: VS Code, Visual Studio, JetBrains and OpenCode can all use the private models ([section 10](#10-chat-interface-and-ide-access)) |
| Agents | Work in isolated sandboxes with the user's own permissions; people approve every change |
| Year-one cost | **About $527,000 (AED 1.94 million)**, or roughly $220 per user per month, excluding staff |
| Pilot cost | About $50,000 for three months |

**Four points for decision makers**

1. **The case for this is data control, not savings.** Commercial AI subscriptions will usually cost less
   per user. Self-hosting is justified only if company policy rules them out.
2. **Open models are strong but not equal to the best commercial ones.** The pilot must measure this on
   your own work.
3. **Buying servers may cost less, but it is slower and needs a US export licence.** Advanced GPUs shipped
   to the UAE generally need one unless every end user is on an approved list ([section 7](#7-hosting-azure-or-owned-servers)).
4. **"Private Azure" still means trusting Microsoft.** GPUs that keep data encrypted while in use have no
   published price in UAE North today ([section 8.5](#85-residual-risk-microsoft-as-the-host)).

---

## 2. Scope, inputs and assumptions

### 2.1 Confirmed inputs

| Input | Answer |
|-------|--------|
| Users | About 200: 100 IT (developers, security, data and AI engineers, data scientists) and 100 business (stakeholders, engineers) |
| Data boundary | The company's own private Azure subscription is acceptable |
| Location | UAE |
| Availability | 24/7, high availability |
| Regulation | GDPR, UAE PDPL; others not yet known |
| Existing tools | Entra ID, Microsoft 365, Azure DevOps, GitHub Enterprise, Sentinel/Defender, Databricks/Fabric, AKS |
| Budget | Not set; options required |

### 2.2 Assumptions

| # | Assumption | If wrong |
|---|------------|----------|
| A1 | At peak, half of IT users have an agent session open and 25% of business users are chatting | GPU count changes ([section 6](#6-capacity-and-system-requirements)) |
| A2 | Users work in English and Arabic | A smaller embedding model would do |
| A3 | No classified or export-controlled data goes on the platform | A separate, isolated environment is needed |
| A4 | A VPN, ExpressRoute or Entra Private Access already connects staff to Azure | Add its cost |
| A5 | One region with three zones meets the 24/7 need; a second live site is not required | Cost rises sharply ([section 13](#13-availability-backup-and-recovery)) |
| A6 | The company is a mainland UAE entity | DIFC and ADGM companies follow different data laws |

### 2.3 Out of scope

Training models from scratch, customer-facing AI, and automated decisions about people (hiring, credit,
performance).

---

## 3. Requirements

### 3.1 By user group

| Group | Main uses | Tools they need |
|-------|-----------|-----------------|
| Software developers | Agentic coding, tests, reviews, documentation | Their usual IDE, GitHub, Azure DevOps |
| Cyber security | Alert triage, log queries, policy and code review | Sentinel (read-only), separate restricted workspace |
| Data engineers and scientists | SQL, pipelines, notebooks, analysis | Databricks/Fabric with the user's own permissions |
| AI engineers | Model testing, prompts, new agents | API access, evaluation tools, non-production environment |
| Business users and engineers | Search, summaries, drafting, document Q&A | Web chat, SharePoint knowledge, ready-made agents |

### 3.2 Non-functional targets

These are proposed targets to agree with stakeholders, not measured results.

| ID | Requirement | Target |
|----|-------------|--------|
| N1 | Data stays in the approved boundary | No prompts, files or outputs leave the platform without an approved rule |
| N2 | Availability of chat and API | 99.5% a month at launch; 99.9% once operations are mature |
| N3 | First response, chat | Under 5 seconds for 95% of requests |
| N4 | First response, coding agent | Under 10 seconds for 95% of requests |
| N5 | Loss of one GPU server | No visible outage |
| N6 | Loss of one zone | Service continues at about half capacity |
| N7 | Audit | Every model call, retrieval and tool action is traceable to a person |
| N8 | Access removal | Leavers lose access as soon as their Entra account is disabled and tokens expire |

---

## 4. Architecture

### 4.1 Principles

1. **One front door.** Every request passes one gateway that checks identity, limits and policy.
2. **Agents never have more rights than the user they act for.**
3. **Models are untrusted.** Security comes from permissions and network rules, not from prompts.
4. **No internet by default.** Exceptions are named, approved and logged.
5. **Replaceable parts.** Models and tools sit behind standard APIs, so the platform can move on-premises later.

### 4.2 Logical view

```mermaid
flowchart TB
    subgraph Users["Users on managed company devices"]
        Biz["Business users<br/>web chat"]
        Dev["IT users<br/>VS Code, Visual Studio,<br/>JetBrains, OpenCode"]
    end

    Entra["Microsoft Entra ID<br/>SSO, MFA, groups"]

    subgraph Platform["Private AI platform"]
        GW["AI gateway<br/>identity, quotas, routing, audit"]
        UI["Open WebUI"]
        Orch["Agent service<br/>LangGraph + approvals"]
        Guard["Safety checks<br/>input and output"]
        Tools["Tool gateway<br/>approved MCP servers"]
        Sand["Isolated sandboxes<br/>code execution"]
        RAG["Knowledge service<br/>permission-aware search"]
        subgraph Models["Model serving: vLLM"]
            Code["Coding / agent model"]
            Gen["General model"]
            Emb["Embedding, reranking,<br/>safety models"]
        end
        Data[("PostgreSQL, Qdrant,<br/>Blob storage")]
    end

    subgraph Company["Company systems"]
        SP["SharePoint / Teams"]
        Git["GitHub / Azure DevOps"]
        Lake["Databricks / Fabric"]
    end

    SIEM["Sentinel + Grafana"]

    Biz --> UI
    Dev --> GW
    UI --> GW
    Entra -.verifies.-> UI
    Entra -.verifies.-> GW
    GW --> Guard
    GW --> Models
    GW --> Orch
    Orch --> GW
    Orch --> Tools
    Orch --> Sand
    Tools --> RAG
    Tools --> Company
    RAG --> Data
    SP --> RAG
    GW -.logs.-> SIEM
    Orch -.logs.-> SIEM
    Tools -.logs.-> SIEM
```

### 4.3 Azure deployment view

```mermaid
flowchart TB
    Staff["Staff devices<br/>VPN / ExpressRoute / Entra Private Access"]

    subgraph Region["Azure UAE North - private network"]
        subgraph Hub["Hub network"]
            FW["Azure Firewall Premium<br/>default deny outbound"]
            WAF["Application Gateway + WAF<br/>private address only"]
            Bas["Azure Bastion<br/>admin access"]
        end
        subgraph Spoke["AI production network - AKS"]
            subgraph Z1["Zone 1"]
                G1["3 full GPUs + 1 half GPU"]
                C1["App and sandbox nodes"]
                D1[("PostgreSQL primary<br/>Qdrant 1")]
            end
            subgraph Z2["Zone 2"]
                G2["3 full GPUs + 1 half GPU"]
                C2["App and sandbox nodes"]
                D2[("PostgreSQL standby<br/>Qdrant 2")]
            end
            subgraph Z3["Zone 3"]
                C3["App and sandbox nodes"]
                D3[("Qdrant 3")]
            end
        end
        PE["Private endpoints<br/>Key Vault, Blob, Container Registry"]
        NP["Non-production network<br/>separate subscription"]
    end

    Back[("Encrypted backups<br/>UAE Central, subject to access")]

    Staff --> WAF
    WAF --> Z1
    WAF --> Z2
    WAF --> Z3
    Spoke --> PE
    Spoke -->|"approved destinations only"| FW
    Bas --> Spoke
    D1 <-->|"synchronous copy"| D2
    PE -.-> Back
```

**Placement rules**

- Use separate subscriptions for production, non-production and shared networking.
- Give GPU, application, data and sandbox workloads separate node pools and subnets.
- Sandboxes cannot reach databases, Key Vault, the Azure metadata address or the Kubernetes API.
- All Azure services use private endpoints, with public access disabled by Azure Policy.

---

## 5. Models

### 5.1 Selection

| Role | First choice | Licence | Why | Fallback |
|------|--------------|---------|-----|----------|
| Coding and agents | **Qwen3.8-27B** (FP8) | Apache 2.0 | Strong published coding scores; fits one GPU with room for long sessions | GLM-5.3-Flash (MIT) on an 8-GPU server |
| General and reasoning | **gpt-oss-120b** | Apache 2.0 | Runs on one GPU; different vendor, so one supplier issue does not stop everything | Mistral Small 4 (Apache 2.0) |
| Embedding | **Qwen3-Embedding-4B** | Apache 2.0 | Over 100 languages | BGE-M3 (MIT) |
| Reranking | **Qwen3-Reranker-4B** | Apache 2.0 | Long inputs, multilingual | bge-reranker-v2-m3 (Apache 2.0) |
| Safety classifier | Chosen in the pilot ⚠ | — | Must be tested in Arabic and English | Rule-based filters |

Published scores come largely from the model makers. Treat them as a shortlist and let the pilot decide.

### 5.2 Model origin

Qwen and GLM come from Chinese companies. Running the weights privately sends nothing to the vendor, but
some customers and security teams restrict them by policy. **Decide this before the pilot.** If they are not
allowed, use gpt-oss-120b and Mistral Small 4 and re-check coding quality.

### 5.3 Rules for bringing a model in

1. Download in an isolated import environment, never directly to production.
2. Accept only `safetensors` files; keep `trust_remote_code` off. A model that needs custom code gets a
   code review first.
3. Scan, record the checksum and licence, then sign.
4. Run the company evaluation set for quality, safety, Arabic and tool use.
5. Publish to the private registry. Production pulls only from there.
6. Keep the previous version ready for rollback.

---

## 6. Capacity and system requirements

### 6.1 Demand estimate

What matters is the number of requests being generated at the same moment, not the number of users.

| Group | Users | Active at peak | Share of time generating | Requests in progress |
|-------|------:|---------------:|-------------------------:|---------------------:|
| IT | 100 | 50 | 40% | 20 |
| Background agents | — | — | — | 5 |
| Business | 100 | 25 | 15% | 4 |
| **Total** | | | | **29** |
| **With 35% headroom for bursts** | | | | **39** |

### 6.2 GPU sizing

**Planning figure: 8 requests in progress per GPU**, each with up to 64,000 tokens of context. This is an
assumption to be tested. It was set from two checks:

- **Memory.** Qwen3.8-27B keeps full attention memory in only 16 of its 64 layers, which works out at about
  4 GB per 64,000-token session. After loading the model, a 96 GB card has room for about 12 sessions.
- **Speed.** A published gpt-oss-120b test on one H100 handled 7 simultaneous 32,000-token requests before
  the first response took about 8 seconds. Agents resend mostly identical context, so caching should help,
  but by how much depends on your work.

| Situation | GPUs available | Requests supported | Compared with 39 needed |
|-----------|---------------:|-------------------:|-------------------------|
| Normal | 6 | 48 | Meets peak |
| One GPU lost | 5 | 40 | Meets peak |
| One zone lost | 3 | 24 | Background agents pause, quotas tighten |

The totals treat the GPUs as one pool. In practice they are split between two models, so routing must be able
to move overflow from one model to the other.

**Layout**

| Pool | GPUs | Zone 1 | Zone 2 |
|------|------|-------:|-------:|
| Coding and agents | 4 full | 2 | 2 |
| General and reasoning | 2 full | 1 | 1 |
| Embedding, reranking, safety; inline completion if the test passes | 2 half | 1 | 1 |

### 6.3 GPU choice

| | **RTX PRO 6000 (chosen)** | H100 NVL | 8× H200 server |
|---|---|---|---|
| Azure size | `NC144lds_xl_RTXPRO6000BSE_v6` | `NC40ads_H100_v5` | `ND96isr_H200_v5` |
| Memory per GPU | 96 GB | 94 GB | 141 GB |
| UAE North, on demand | $7.87/h | $9.98/h | $121.26/h |
| UAE North, 1-year reserved | $44,122 | $65,569 | $582,763 |
| Best for | Models that fit one GPU | Highest speed per GPU | Very large models |
| Drawback | About 19% slower than an H100 at 32 parallel requests in one published test | 49% more expensive when reserved | One server is not highly available |

> ⚠ **A listed price does not guarantee stock.** Before approving the design, confirm GPU quota, zones and
> capacity with Microsoft. An administrator can check the zones and restrictions with:
>
> ```bash
> az vm list-skus --location uaenorth --size Standard_NC --all --output table
> ```
>
> A reservation is a discount, not a capacity guarantee. Ask for an on-demand capacity reservation as well.

### 6.4 Production system requirements

| Component | Size | Count | Zones |
|-----------|------|------:|-------|
| Model servers | 1× RTX PRO 6000 96 GB, 144 vCPU, 264 GiB RAM, local NVMe | 6 | 2 |
| Utility model servers | ½ RTX PRO 6000 48 GB, 72 vCPU, 132 GiB RAM | 2 | 2 |
| Kubernetes system nodes | `D4ds_v5`: 4 vCPU, 16 GiB | 3 | 3 |
| Application and data nodes | `D16ds_v5`: 16 vCPU, 64 GiB | 3 | 3 |
| Sandbox nodes | `D16ds_v5`: 16 vCPU, 64 GiB | 3 | 3 |
| PostgreSQL | 8 vCPU, 1 TiB, zone-redundant | 1 pair | 2 |
| Qdrant | 1 TiB premium disk each | 3 | 3 |
| Network | Firewall Premium, WAF v2, Bastion | 1 each | Zone-redundant where offered |
| Non-production | 1 GPU during working hours, small AKS cluster | 1 | 1 |

**User devices:** any managed laptop. All model work happens on the servers.

---

## 7. Hosting: Azure or owned servers

| Criterion | **Azure UAE North (recommended)** | Owned servers in UAE data centres |
|-----------|-----------------------------------|-----------------------------------|
| Why choose it | Fast start, matches existing Microsoft tools | Full physical control, no cloud host |
| Benefits | No purchase; easy to resize; managed database, firewall and logging | Lower infrastructure cost over three years |
| Drawbacks | Higher long-term cost; Microsoft is in the trust chain | Spares, repairs, patching and two sites are your job |
| Procurement | GPU quota approval | Export licence, tender, delivery, installation |
| High availability | Three zones in one region | Two data centres plus a network link |
| Complexity | Medium | High |
| Extra staff | Platform team | Platform team plus hardware and network skills |
| Three-year cost | About $1.09 million | About $0.68 million before extra staff |
| Growth | Add servers if stock allows | New purchase each time |

Both figures exclude contingency and platform staff. The Azure figure uses three-year GPU reservations. The
gap is about $137,000 a year, which one or two extra infrastructure engineers could absorb.

### 7.1 Specification if buying

| Item | Specification | Estimate |
|------|---------------|---------:|
| GPU servers | 2 servers, each 4× RTX PRO 6000 96 GB, one per site | $265,200 |
| Other hardware | CPU servers, storage, switches, firewalls, hardware key storage | $90,000 (allowance) |
| Delivery, duty, VAT | 10% | $35,500 (allowance) |
| **Purchase total** | | **$390,700** |
| Support and spares | 15% of hardware a year | $53,300/year |
| Hosting | 12 kW across two sites at $300 per kW per month | $43,200/year |

The GPU server price is a US list price for a four-card build. Published Dubai hosting rates of $165–228 per kW
apply to much larger deployments, so $300 is used here.

### 7.2 US export licence

US rules changed in July 2026 and now allow many goods into the UAE without a licence. **Advanced GPUs are an
exception:** they still need one unless every recipient and end user is a UAE government body or on the
approved list (Supplement No. 8 to Part 740). Assume the RTX PRO 6000 is covered until the seller confirms its
classification in writing. Used GPUs follow the same rules.

### 7.3 When to revisit

Choose owned servers if policy changes to exclude cloud, if Azure cannot confirm GPU stock, or if a year of
measured use shows steady, high load. The design uses Kubernetes and open tools so that it can move.

---

## 8. Security design

### 8.1 Data classes

| Class | Examples | Allowed on the platform? |
|-------|----------|--------------------------|
| Public | Published material | Yes |
| Internal | Procedures, general email | Yes |
| Confidential | Source code, contracts, client data | Yes, in permission-controlled workspaces |
| Restricted | HR and health records, deals in progress, secrets, keys | No by default; needs written approval by the data owner |
| Classified or export-controlled | Defence or controlled technical data | Never on this platform |

Use the existing Microsoft Purview sensitivity labels, if any, to enforce these classes during import.

### 8.2 Controls by layer

| Layer | Controls |
|-------|----------|
| Identity | Entra single sign-on, MFA, compliant device required, group-based roles, just-in-time admin rights |
| Network | Private endpoints only, default-deny outbound, firewall inspection, Kubernetes network policies |
| Gateway | Token checks, short-lived personal keys for IDEs, per-user quotas, model access by group, size limits, full audit trail |
| Agents | User-delegated permissions, tool allow-lists, step and time limits, human approval |
| Sandboxes | One lightweight VM per task, no internet, no standing secrets, deleted after use |
| Data | Encryption at rest and in transit, company-managed keys, permission filters on every search |
| Secrets | Key Vault and workload identity; no shared API keys; secret scanning on prompts and code |
| Supply chain | Private registry, signed images, pinned versions, vulnerability scans, software inventory |
| Monitoring | Sentinel alerts, Defender for Cloud, quarterly access review, yearly penetration test |

### 8.3 Agent threats

Mapped to the OWASP Top 10 for Agentic Applications 2026.

| Threat | Example here | Main defence |
|--------|--------------|--------------|
| ASI01 Goal hijack | A SharePoint file contains hidden instructions | Treat content as data; block outbound; require approval |
| ASI02 Tool misuse | Agent deletes a repository branch | Narrow tools, read-only by default |
| ASI03 Identity and privilege abuse | Agent reads files the user cannot | Act with the user's own token |
| ASI04 Supply chain | Malicious package or MCP server | Private mirror and approved tool list |
| ASI05 Unexpected code execution | Generated script attacks the host | VM-isolated sandbox |
| ASI06 Memory poisoning | False "fact" saved and reused | Memory per user, source recorded, expiry, user can delete |
| ASI07 Insecure agent communication | Forged message between agents | Signed identities; one orchestrator |
| ASI08 Cascading failures | Agents loop and drain capacity | Step, time and token limits; stop switch |
| ASI09 Human trust exploitation | User approves without reading | Show the exact change; second approver for high risk |
| ASI10 Rogue agents | Unregistered agent keeps running | Agent register, owner, review date, kill switch |

**The most important rule:** no agent may combine all three of confidential data, untrusted content and a way
to send data out. Removing any one of them blocks most data-theft attacks.

### 8.4 Logging and privacy

- **Metadata** (who, when, model, tools, token counts, decisions): kept 12 months in Sentinel.
- **Prompt and answer text:** stored separately, encrypted, kept 30 days, and opened only under a two-person
  process. Mask secrets first.
- Tell employees what is recorded. Do not use the logs to rate performance.

The retention periods are proposals for Legal and HR to approve.

### 8.5 Residual risk: Microsoft as the host

Data is encrypted on disk and in transit, but it is readable in server and GPU memory while being processed.
Azure's confidential GPU size (`NCC40ads_H100_v5`) has no published price in UAE North, so treat that
protection as unavailable there.

**Reduce it with** company-managed keys in Key Vault Premium, encryption at host, Customer Lockbox for
Microsoft support access, and keeping Restricted data off the platform. **Management must formally accept what
remains**, including that Microsoft is a US company subject to US law. If that is unacceptable, use owned servers.

### 8.6 Managed Azure AI is not a substitute

A Microsoft Q&A answer from November 2026 found the UAE North OpenAI models listed only under **Global
Standard**, where prompts may be processed in other countries. Creating a resource in UAE North does not keep
processing there. Block these deployment types with Azure Policy.

---

## 9. Agentic way of working

### 9.1 Autonomy levels

| Level | What the agent may do | Approval | Who |
|-------|-----------------------|----------|-----|
| 0 Chat | Answer questions | None | Everyone |
| 1 Read | Search approved sources with the user's rights | None | Everyone |
| 2 Propose | Draft documents, code changes, tickets | User approves each action | Everyone, by role |
| 3 Work in a sandbox | Edit code and run tests freely; open a pull request | User approves the pull request; normal code review before merge | Trained IT users |
| 4 Act on production | Deploy, change access, delete data, send external email | **Not allowed** | Nobody |

### 9.2 Example: developer agent

```mermaid
sequenceDiagram
    actor Dev as Developer
    participant GW as AI gateway
    participant Ag as Agent service
    participant M as Coding model
    participant SB as Sandbox VM
    participant Git as GitHub / Azure DevOps
    participant Log as Audit log

    Dev->>GW: Task + Entra token
    GW->>GW: Check identity, quota, data class
    GW->>Ag: Start task as this user
    Ag->>Git: Read repository with user's rights
    Ag->>SB: Create isolated workspace
    loop Within step, time and token limits
        Ag->>M: Plan next step
        M-->>Ag: Proposed action
        Ag->>Ag: Check tool policy
        Ag->>SB: Edit code, run tests
        SB-->>Ag: Results
    end
    Ag->>Dev: Show changes and test results
    Dev->>Ag: Approve
    Ag->>Git: Open pull request
    Ag->>SB: Delete workspace
    Ag->>Log: Record every step
    Note over Git: Human review and security scans before merge
```

### 9.3 First agents to deliver

| Agent | For | Level | Value measure |
|-------|-----|:-----:|---------------|
| Company knowledge assistant | Everyone | 1 | Correct answers with sources |
| Coding agent | Developers | 3 | Accepted pull requests, rework rate |
| Code and security reviewer | Developers, security | 2 | Confirmed findings, false alarms |
| Data assistant | Data teams | 2 | Correct queries, time saved |
| Alert triage assistant | Security | 1 | Triage time, missed alerts |
| Document drafter | Business | 2 | Drafts used, editing time |

---

## 10. Chat interface and IDE access

Users reach the same private models in two ways: a web chat for everyone, and their own IDE for technical
staff. Both go through the AI gateway, so identity, quotas, logging and data rules apply to both.

```mermaid
flowchart LR
    All["All 200 users<br/>web browser"] -->|"Entra sign-in"| Chat["Web chat<br/>Open WebUI"]
    IT["100 IT users<br/>VS Code, Visual Studio,<br/>JetBrains, OpenCode"] -->|"Entra token or<br/>personal key"| GW["AI gateway"]
    Chat --> GW
    GW --> Mod["Private models"]
    GW --> Know["Company knowledge<br/>and approved tools"]
    IT -.->|"blocked"| Ext["Public AI services"]
```

### 10.1 Web chat

The chat works like ChatGPT, Claude or Gemini: users open an internal address, sign in with their company
account and start typing.

```text
+----------------------+-----------------------------------------------------+
| + New chat           |  Assistant: [ Company knowledge v ]    INTERNAL USE |
| Search chats         |-----------------------------------------------------|
|                      |  You:  What is our approval limit for purchases?    |
| ASSISTANTS           |                                                     |
|  General chat        |  AI:   Purchases above the limit in section 4 need  |
|  Company knowledge   |        a director's approval...                     |
|  Document drafter    |        Sources: [1] Procurement Policy, section 4   |
|  Data assistant      |        [Copy] [Regenerate] [Good] [Bad]             |
|                      |                                                     |
| PROJECT FOLDERS      |-----------------------------------------------------|
| RECENT CHATS         |  [+ File]  Type a message...               [Send]   |
+----------------------+-----------------------------------------------------+
```

This is an illustrative layout. Users see only the assistants their Entra groups allow.

| Feature people know from public tools | In this platform |
|---------------------------------------|------------------|
| Streaming answers, history, search, folders | At launch |
| Upload and ask about documents | At launch, with file-type and size limits |
| Company knowledge with sources | At launch, approved sites only |
| Ready-made assistants (like custom GPTs or Gems) | At launch, published by the AI team |
| Image understanding | At launch, through the Qwen model |
| Side-by-side preview of charts and pages (like Artifacts) | At launch, with outside content blocked |
| Saved prompts and sharing within a team | At launch |
| Personal memory | Off at first; add after privacy review |
| Running code and longer agent tasks | Stage 3, in the isolated sandboxes |
| Voice | Later; needs a private speech model |
| Image generation | Later; needs another model and GPU capacity |
| Web search | Off; it sends queries outside. Enable only through an approved, filtered service |

**Required setup**

- Sign-in only through Entra ID, with local accounts and self-registration turned off.
- Entra groups decide which assistants, models and knowledge each person sees.
- Three copies across three zones, sharing PostgreSQL and Valkey or Redis. They fit on the planned application nodes.
- **Block images, link previews and scripts from outside addresses in answers.** A hidden instruction could
  otherwise make the browser send company data out through an image address.
- Turn off user-installed functions, direct connections to other models, and the built-in terminal.
- Show the data-class reminder on every page, and require staff to check important answers.

**Branding:** the original Open WebUI name and logo must stay visible above 50 users unless the company buys a
licence. See the comparison with LibreChat in [section 12](#12-tools-and-technology-choices).

### 10.2 Connecting IDEs

**Yes, developers can connect VS Code and similar IDEs.** The gateway offers the same API format as OpenAI,
which most AI coding tools accept.

| Tool | Chat and agent | Inline completion from private models | Main limitation | Plan |
|------|:--------------:|:-------------------------------------:|-----------------|------|
| **VS Code** (built-in chat) | Yes | Needs another extension | The mode that works without GitHub sign-in is due to be removed | Pilot |
| **OpenCode** (terminal, VS Code extension) | Yes | No | Mainly terminal-based | Pilot |
| **Visual Studio** | Yes; no GitHub sign-in needed | Not confirmed ⚠ | Keys must be managed | After pilot |
| **JetBrains** AI Assistant and Junie | Yes | Yes | AI Assistant cannot call company tools (MCP) with local models | After pilot, if used |
| Cursor, Windsurf and similar | — | — | Need the vendor's cloud to be ruled out first ⚠ | Not approved |
| Continue | — | — | No longer maintained | Do not adopt |

**OpenCode is the best fit for strict policy.** It can sign in through a company identity provider, and
administrators can block every AI provider except the company gateway. Its documentation shows a tested Okta
setup, so Entra must be tested in the pilot. **VS Code is the best fit for familiarity.**

### 10.3 What a developer does

1. Install the approved IDE package from the company software portal.
2. Sign in with Entra ID. For tools that need a key, get a personal key from the internal key page.
3. Choose the private coding model.
4. Work as usual. The gateway applies the person's quota and access rights.

Example VS Code entry, delivered by IT. The address and model name are placeholders:

```json
[
  {
    "name": "Company AI",
    "vendor": "customendpoint",
    "apiKey": "${input:companyAiKey}",
    "apiType": "chat-completions",
    "models": [
      {
        "id": "company-coder",
        "name": "Company Coder (private)",
        "url": "https://ai.company.example/v1/chat/completions",
        "toolCalling": true,
        "vision": true,
        "maxInputTokens": 56000,
        "maxOutputTokens": 8000
      }
    ]
  }
]
```

### 10.4 Security rules for IDEs

| Risk | Rule |
|------|------|
| VS Code custom endpoints use a key, not an Entra token | One key per person, issued after Entra sign-in, valid for 7 days, and cancelled when the account is disabled |
| **IDE agents run commands on the developer's laptop, not in the server sandbox** | Keep command approval on; use development containers; send long unattended tasks to the sandboxed agent service |
| IDE sends code or telemetry to its vendor | Turn telemetry off by device policy, block vendor AI addresses, and confirm with a network capture |
| Background features use a public model | Set VS Code's helper tasks, such as titles and commit messages, to the private model as well |
| Unapproved extensions | Allow-list extensions through device management |
| Secrets in code | Scan prompts at the gateway and repositories before commit |

Remote VS Code sessions need extra testing: its documentation says remote agent hosts receive only models with
public HTTPS addresses. Plan for local sessions first.

### 10.5 Inline code completion

Grey suggestions while typing need a small, very fast model and a separate setup from chat.

| Option | Benefits | Drawbacks | Verdict |
|--------|----------|-----------|---------|
| **llama.vscode** with a private server | MIT licence, actively updated | VS Code only; not designed for central user management | **Test in pilot** |
| JetBrains with a custom endpoint | Built in | JetBrains only | Test if JetBrains is used |
| Tabby | One server for several IDEs | Paid licence above five users; slower development | Fallback |
| GitHub Copilot completion | Mature | Sends code to GitHub's service | Not allowed under the data policy |

Start with Qwen2.5-Coder 1.5B (Apache 2.0) on the two half GPUs. They also run search and safety models, so
measure whether they can carry both. If not, add half-GPU servers at about $19,600 a year each, reserved for one year.

---

## 11. Knowledge and company data

```mermaid
flowchart LR
    SP["SharePoint / Teams"] --> Imp["Import service<br/>approved sites only"]
    Imp --> Chk{"Label and<br/>malware check"}
    Chk -->|"Restricted or unsafe"| Rej["Reject + report"]
    Chk -->|"Allowed"| Prep["Extract text, split,<br/>create embeddings"]
    Prep --> Store[("Qdrant<br/>text + allowed groups")]
    Perm["Permission sync"] --> Store
    User["User question + token"] --> Filt["Filter by the user's<br/>groups first"]
    Filt --> Store
    Store --> Rank["Rerank"]
    Rank --> Ans["Answer with sources"]
```

**Rules**

- Use the Microsoft Graph `Sites.Selected` permission so only approved sites can be read.
- Store each document's allowed Entra user and group IDs, and filter **before** searching.
- Re-check the live permission before opening a Confidential source.
- Sync permission changes at least hourly, and treat a sync failure as a security alert.
- Fix over-shared SharePoint sites first. AI search makes existing mistakes much easier to find.
- Query Databricks and Fabric live with the user's rights. Do not copy their tables into the search index.

---

## 12. Tools and technology choices

### 12.1 Required tools

| Area | Tool | Type | Already owned? |
|------|------|------|:--------------:|
| Identity | Entra ID (P1/P2) | Commercial | Yes; confirm tier |
| Platform | AKS | Azure | Yes |
| Model serving | vLLM | Open source | New |
| AI and tool gateway | Envoy AI Gateway | Open source | New |
| Chat | Open WebUI | Source-available | New |
| Chat session sharing | Valkey or Redis, on AKS | Open source | New |
| IDE access | VS Code, Visual Studio, JetBrains, OpenCode | Mixed | Confirm |
| Agents | LangGraph | Open source | New |
| Sandboxes | AKS Pod Sandboxing (Kata) | Azure | New |
| Vector database | Qdrant | Open source | New |
| Database | Azure Database for PostgreSQL | Azure | New |
| Secrets and keys | Key Vault Premium | Azure | Confirm |
| Observability | OpenTelemetry, Prometheus, Grafana, Loki, Tempo | Open source | New |
| Security monitoring | Sentinel, Defender for Cloud | Azure | Yes; confirm plans |
| Delivery | Terraform or Bicep, Argo CD or Flux, GitHub Actions | Mixed | Confirm |
| Code scanning | Existing scanners in GitHub and Azure DevOps | Commercial | Confirm |

### 12.2 Key comparisons

**Model serving**

| Option | Benefits | Drawbacks | Verdict |
|--------|----------|-----------|---------|
| **vLLM** | Handles many users at once; reuses shared context; wide model support | Needs tuning; frequent releases | **Chosen** |
| SGLang | Fast first response under load | Less familiar to most teams | Test in pilot |
| Ollama | Very simple | Built for one or a few users | Rejected |

**AI gateway**

| Option | Benefits | Drawbacks | Verdict |
|--------|----------|-----------|---------|
| **Envoy AI Gateway** | Stable 1.0; standard token checks that work with Entra; token quotas; per-tool permissions; smart routing to vLLM copies | Needs Kubernetes skills | **Chosen** |
| Azure API Management | Managed by Microsoft; Entra integration | Azure only; not designed to route by model cache | Fallback |
| LiteLLM | Quick to start; many features | Malicious packages published in March 2026, then a critical remote-code flaw | Rejected for now |

**Chat interface**

| Option | Benefits | Drawbacks | Verdict |
|--------|----------|-----------|---------|
| **Open WebUI** | Already used in PAIEP; free at any size with its branding intact | Above 50 users, changing the logo or name needs a paid licence | **Chosen** |
| LibreChat | MIT licence, free rebranding | Another stack to learn; latest tagged release is marked pre-release | Use if branding matters |
| Custom build | Full control | Highest cost and delay | Rejected |

**Vector database**

| Option | Benefits | Drawbacks | Verdict |
|--------|----------|-----------|---------|
| **Qdrant** | Fast filtered search; portable; already used in PAIEP | You run it | **Chosen** |
| Azure AI Search | Managed | Azure only | Good fallback |
| pgvector | One database fewer | Less suited to large filtered searches | Fine for the pilot |

**Agent sandbox**

| Option | Benefits | Drawbacks | Verdict |
|--------|----------|-----------|---------|
| **AKS Pod Sandboxing** | Own kernel per task; stays in your cluster | Network rules must be built carefully | **Chosen** |
| AKS Agent Sandbox extension | Purpose-built for agents | Still in preview | Adopt when generally available |
| Azure Container Apps sandboxes | Per-sandbox outbound rules | UAE North availability unconfirmed ⚠ | Evaluate |
| Normal containers | Simple | Shared kernel is too weak for untrusted code | Rejected |

### 12.3 Design trade-offs

| Decision | Complexity | Cost | Hardware impact | Future scalability |
|----------|------------|------|-----------------|--------------------|
| vLLM on AKS | Medium | Free software | One model per GPU | Add servers per model |
| Envoy AI Gateway | Medium | Free software | CPU only | Route to new sites or models |
| Open WebUI | Low | Free with branding | CPU only | More copies behind the gateway |
| Qdrant, three nodes | Medium | Disks only | CPU and memory | Add nodes and shards |
| Pod Sandboxing | Medium to high | CPU nodes | About one VM per task | Scale the sandbox pool |

---

## 13. Availability, backup and recovery

| Failure | Response | Effect on users |
|---------|----------|-----------------|
| Model server fails | Gateway sends requests to another copy | Running answer may need a retry |
| Zone fails | Other zone continues; background agents pause | Slower; lower quotas |
| Database fails | Standby in another zone takes over | Short interruption |
| Bad model or software release | Roll back to the previous signed version | Limited by staged release |
| Whole UAE North region fails | Rebuild from code and backups where capacity exists | **Platform unavailable** |

**Region failure is a real gap.** On 13–14 December 2026, a software fault disrupted Azure storage in several
regions for about 11 hours. Zones do not protect against that. UAE Central, the paired region, has no zones,
restricts access, and publishes prices only for older A100 GPU servers. New Abu Dhabi zones are announced for
the second half of 2027.

| Item | Proposed target |
|------|-----------------|
| Database data loss after a zone failure | None expected |
| Data loss after a region failure | Up to 24 hours |
| Recovery after a region failure | Best effort; depends on GPU capacity |
| Backup retention | 35 days, encrypted, cannot be altered |
| Restore test | Quarterly |

Business processes must be able to continue manually during an outage. If they cannot, budget for a second site.

---

## 14. Compliance

This section lists design inputs, not legal advice.

| Topic | What it means here | Action |
|-------|--------------------|--------|
| **UAE PDPL** | Applies to mainland companies. As of November 2026 its executive regulations had not been identified as published | Legal to monitor; design to GDPR standard |
| **DIFC / ADGM** | Separate laws; sending data to the mainland counts as a cross-border transfer | Confirm which entity owns the platform |
| **GDPR** | Applies if EU residents' data or EU offices are involved. **Hosting that data in the UAE is itself a transfer out of the EU**, and no EU adequacy decision for the UAE was found | Contract clauses and transfer assessment, or keep EU data out |
| **EU AI Act** | May apply if results are used in the EU | Legal to assess |
| **Client contracts** | Some forbid AI processing or third-party hosting | Review before importing client files |
| **ISO 27001** | Useful framework even if not mandatory | Map controls in [section 8](#8-security-design) |

**Before the pilot:** complete a data protection impact assessment, a record of processing, an acceptable-use
policy and an employee notice.

**Check existing services too.** GitHub Enterprise, Azure DevOps and Microsoft 365 may already store data outside
the UAE. This platform does not change that.

---

## 15. Cost

### 15.1 Options (year one, 1-year GPU reservations; pilot on demand)

| | A. Pilot | B. Starter | **C. Recommended** | D. Highest quality |
|---|---:|---:|---:|---:|
| Full GPUs | 2, working hours | 4 | **6** | 6 + one 8× H200 server |
| Half GPUs | 0 | 2 | **2** | 2 |
| Suits | 25 users | About 100–150 users | **200 users** | Very large models |
| GPU cost | $12,500 | $215,600 | **$303,900** | $886,600 |
| Platform services | $29,900 | $119,500 | **$119,500** | $119,500 |
| Non-production | — | $34,900 | **$34,900** | $34,900 |
| Contingency (15%) | $6,400 | $55,500 | **$68,700** | $156,200 |
| **Total** | **$49,000 for 3 months** | **$426,000** | **$527,000** | **$1,197,000** |
| In AED | 0.18 million | 1.56 million | **1.94 million** | 4.40 million |
| Per user per month (200 users) | — | $177 | **$220** | $499 |

Option D's large server is a single point of failure, so option C's models remain the fallback.

### 15.2 Effect of commitment on option C

| Commitment | Yearly total | Notes |
|------------|-------------:|-------|
| None (on demand) | $724,000 | Full flexibility |
| 1 year | **$527,000** | Commit after the pilot |
| 3 years | $418,000 | Risky: models and GPUs change quickly |

### 15.3 Platform services detail

| Service | Yearly |
|---------|-------:|
| Kubernetes nodes (9 CPU servers, 1-year reserved) | $38,700 |
| PostgreSQL, zone-redundant | $18,600 |
| Azure Firewall Premium | $15,300 |
| Sentinel, 5 GB of logs a day | $10,800 |
| Application Gateway with WAF | $5,800 |
| Qdrant disks | $5,300 |
| Bastion | $2,500 |
| AKS management, two clusters | $1,800 |
| Container Registry | $600 |
| Allowance: storage, backup, keys, private endpoints, traffic, Defender | $20,000 |
| **Total (rounded)** | **$119,500** |

### 15.4 Not included

Staff, implementation partner, VAT, IDE licences, new Entra or Defender licences, VPN or ExpressRoute, training, penetration
tests and legal advice. **Staff may cost as much as the infrastructure.**

### 15.5 Controlling cost

- Set token quotas per user and team, with monthly reports to managers.
- Run large batch jobs at night on idle GPUs.
- Turn off non-production outside working hours.
- Ask Microsoft for enterprise pricing before reserving.

---

## 16. Implementation plan

Durations are planning assumptions for a dedicated team of four to five people. GPU quota, legal review and
security approval are the most likely causes of delay.

| Stage | Weeks | Work | Must be true to continue |
|-------|:-----:|------|--------------------------|
| 0. Decide | 1–3 | Data policy, model-origin decision, legal review, GPU quota request, baseline measurements | Sponsor, budget, legal approval, GPU capacity confirmed |
| 1. Foundation | 4–7 | Subscriptions, network, AKS, identity, keys, logging, model import process | Security test shows no public access and no open outbound path |
| 2. Pilot | 8–13 | Two GPUs, web chat, VS Code and OpenCode, personal key service, one SharePoint site, 25 users (15 IT, 10 business) | Quality, speed, safety and usage targets met |
| 3. Production | 14–19 | Six GPUs over two zones, sandboxes, approvals, backups, load and failure tests | Penetration test passed; restore and zone-loss tests passed |
| 4. Rollout | 20–26 | Waves of 50, 100, then 200 users; training; first six agents | Service targets held for four weeks |
| 5. Improve | Ongoing | New models each quarter, more agents, cost and value review | — |

### 16.1 Pilot success criteria

| Measure | Proposed target |
|---------|-----------------|
| Coding tasks completed acceptably, on 50 real company tasks | At least 60% |
| Knowledge answers correct with the right source, on 100 questions | At least 85% |
| Arabic answers rated acceptable by native speakers | At least 80% |
| Chat rated easy to use by pilot users | At least 80% |
| IDE network capture: company data sent outside the platform | **Zero** |
| Permission test: documents shown to someone without access | **Zero** |
| Data-leak attempts through malicious documents that succeed | **Zero** |
| Measured requests per GPU within speed targets | At least 8 |
| Weekly active pilot users by the final week | At least 70% |

If a target is missed, stop and fix or change the design before buying capacity.

### 16.2 Validation and rollback

| Stage | Validation | Rollback |
|-------|------------|----------|
| Foundation | Policy report, outbound block test | Delete the environment; it is all defined in code |
| Pilot | Evaluation set, attack tests, load test | Turn off access; delete pilot data |
| Production | Failure of a GPU, zone and database; restore test | Return to the pilot version |
| Rollout | Usage and incident review after each wave | Pause the wave; remove the group's access |

---

## 17. Operating model

| Role | People (full-time equivalent) | Responsibility |
|------|:-----------------------------:|----------------|
| Product owner | 0.5–1 | Priorities, adoption, value |
| Platform engineers | 2 | AKS, GPUs, releases, on-call |
| AI engineer | 1–2 | Models, evaluation, agents |
| Security engineer | 0.5–1 | Policy, monitoring, attack testing |
| Data protection and legal | Part-time | Assessments, contracts |
| Department champions | About 1 per 20 users | Training and feedback |

**24/7 cover** cannot be provided by two engineers. Use the existing operations centre or a partner for
out-of-hours response.

**Governance**

- A small AI board (IT, security, legal, business) approves new data sources, tools and level 3 agents.
- Every agent has a named owner, purpose, permissions and review date.
- Users complete short training before receiving access.
- Commercial AI services stay blocked for company data, and this platform must be good enough to replace them.

---

## 18. Risks

| # | Risk | Likelihood | Impact | Response |
|---|------|:----------:|:------:|----------|
| R1 | GPU stock or zones not available in UAE North | Medium | High | Confirm first; H100 fallback; then owned servers |
| R2 | Model quality disappoints developers | Medium | High | Pilot on real tasks; larger model as option D |
| R3 | Agent is tricked into leaking data | Medium | High | No outbound path, user permissions, approvals |
| R4 | Over-shared SharePoint files exposed | High | High | Clean up permissions; approved sites only |
| R5 | Real demand differs from the estimate | High | Medium | Measure in pilot; reserve afterwards |
| R6 | Region-wide Azure failure | Low | High | Manual fallback; backups; second site if needed |
| R7 | Security flaw in open-source component | High | High | Private registry, fast patching, few exposed parts |
| R8 | Too few skilled staff | Medium | High | Partner support; managed services where possible |
| R9 | Staff keep using public AI tools | Medium | High | Good service, clear policy, network blocks |
| R10 | Legal rules change or were misread | Medium | High | Legal review at stages 0 and 3 |

---

## 19. Decisions and open questions

### 19.1 Proposed decisions

| # | Decision | Main alternative | Reason |
|---|----------|------------------|--------|
| D1 | Azure UAE North | Owned servers | Faster, no export licence, fits existing tools |
| D2 | RTX PRO 6000 GPUs | H100 | One-third cheaper when reserved, similar memory |
| D3 | Two mid-size models | One very large model | Runs on single GPUs; affordable high availability |
| D4 | Kubernetes (AKS) | Virtual machines with Docker Compose | High availability; already in use |
| D5 | Agents use the user's identity | Shared service account | Prevents access beyond the user's rights |
| D6 | Human approval for every external change | Full autonomy | Limits damage from errors and attacks |
| D7 | Reserve GPUs only after the pilot | Reserve now | Demand is still an estimate |

### 19.2 Questions to answer in stage 0

1. Which legal entity owns the platform: mainland, DIFC or ADGM?
2. Will it process personal data from EU offices, clients or residents?
3. Are models from Chinese vendors acceptable to the company and its clients?
4. Do any contracts forbid AI processing or cloud hosting?
5. Will management accept the residual risk in [section 8.5](#85-residual-risk-microsoft-as-the-host)?
6. Is an outage of a day or more acceptable in a rare region failure?
7. Can Microsoft confirm GPU quota, zones and capacity in writing?
8. Who provides out-of-hours support?
9. What will staff use if the platform is not approved?
10. Which IDEs do developers use, and how many people use each?
11. Should the chat carry the company's own name and logo? That needs a paid licence or a different tool.
12. May staff use the chat from phones?

---

## 20. What can be reused from PAIEP

This repository is a **single-user laptop design**. It is a good reference and test bed, but it must not be
deployed as it is for 200 people.

| PAIEP today | Organisation version | Reuse |
|-------------|----------------------|-------|
| [LangGraph agents and approvals](../adr/0008-agent-orchestration.md) | Same pattern, multi-user, web approvals | High |
| [Agent personas](../../agents/personas/) and [tool policy](../../config/tool-policy.yaml) | Same format, linked to Entra groups | High |
| [Search pipeline](../setup/04-rag-pipeline.md) and Qdrant | Add permission filters and SharePoint import | Medium |
| [MCP tools](../../integration/mcp/) | Replace trust in the client with user tokens | Medium |
| [Observability](../adr/0013-observability-stack.md) | Same tools plus Sentinel | High |
| [Open WebUI](../adr/0012-local-chat-ui.md) | Entra sign-in, several copies | Medium |
| Ollama | vLLM | Replace |
| Shared gateway token | Entra tokens, or short-lived personal keys for IDEs | Replace |
| Docker Compose | AKS | Replace |
| `nomic-embed-text` | Multilingual model; all documents re-indexed | Replace |

One known gap: [ADR 0012](../adr/0012-local-chat-ui.md) states that the workspace scope is chosen by the client
and not authenticated. That is safe for one person and unsafe for a shared service.

---

## 21. Future improvements

- Fine-tune small models on approved company examples.
- Add a larger coding model if the pilot shows a clear quality gap.
- Move to confidential GPUs when they reach the UAE.
- Use the new Abu Dhabi zones for a second site after they open.
- Move steady load to owned servers and keep Azure for peaks.
- Add voice and image generation using private models.

---

## 22. References

**Azure and prices**

- [Azure Retail Prices API](https://learn.microsoft.com/en-us/rest/api/cost-management/retail-prices/azure-retail-prices) — source of all UAE North prices, queried 2026-12-25
- [RTX PRO 6000 VM sizes](https://learn.microsoft.com/en-us/azure/virtual-machines/sizes/gpu-accelerated/nc-rtxpro6000-bse-v6-series)
- [Azure regions and zones](https://learn.microsoft.com/en-us/azure/reliability/regions-list)
- [Azure OpenAI processing in UAE North](https://learn.microsoft.com/en-us/answers/questions/6085781/azure-openai-data-processing-in-uae-north)
- [December 2026 Azure outage and UAE continuity](https://obgulf.com/insights/azure-outage-business-continuity-uae-guide)
- [New Abu Dhabi zones](https://www.tomsher.com/microsoft-azure-outage-december-2026-uae)
- [AKS Agent Sandbox (preview)](https://learn.microsoft.com/en-us/azure/aks/agent-sandbox-cluster-extension)
- [Isolating agent code on Azure](https://techcommunity.microsoft.com/blog/coreinfrastructureandsecurityblog/isolating-ai-agent-code-execution-with-azure-container-apps-sandboxes-and-azure-/4580819)

**Hardware and export rules**

- [RTX PRO 6000 server prices](https://mulligancompute.com/prices/rtx-pro-6000-server-price/)
- [Colocation prices, including Dubai](https://haink.org/knowledge/technology/gpu-colocation-pricing)
- [US export rule change for the UAE](https://www.skadden.com/insights/publications/2026/07/bis-liberalizes-export)
- [GPU export checks for buyers](https://www.clement-associates.com/insights/export-controls-on-data-centre-gpus-what-buyers-need-to-check-in-2026/)

**Models and performance**

- [Qwen3.8-27B model card](https://huggingface.co/Qwen/Qwen3.8-27B)
- [Open-weight model and licence comparison](https://agentscamp.com/guides/comparisons/best-open-source-llms-2026)
- [gpt-oss-120b on one H100](https://www.millstoneai.com/inference-benchmark/gpt-oss-120b-mxfp4-1x-h100-sxm)
- [gpt-oss-120b: H100 and RTX PRO 6000](https://github.com/kishan5111/gptoss-benchmark/tree/main)
- [Embedding and reranking models](https://builderai.tools/blog/best-open-source-embedding-models-2026)

**Software and security**

- [OWASP Top 10 for Agentic Applications 2026](https://genai.owasp.org/top-10-for-agentic-applications-2026/)
- [Envoy AI Gateway 1.0](https://tetrate.io/blog/envoy-ai-gateway-v1-0-release)
- [LiteLLM March 2026 incident](https://docs.litellm.ai/blog/security-update-march-2026) and [later vulnerability chain](https://labs.cloudsecurityalliance.org/research/csa-research-note-litellm-ai-gateway-critical-vuln-chain-202/)
- [Open WebUI licence](https://docs.openwebui.com/license/)
- [LibreChat licence comparison](https://deployopen.com/comparisons/private-ai/open-webui/open-webui-vs-librechat-license)
- [VS Code custom model endpoints](https://code.visualstudio.com/docs/agent-customization/model-providers)
- [Open WebUI features](https://docs.openwebui.com/features/) and [scaling to several copies](https://eurokommerz.at/blog/open-webui-for-1000-users-scaling/)
- [Visual Studio: bring your own model](https://devblogs.microsoft.com/visualstudio/bring-your-own-model-is-now-generally-available-in-visual-studio/)
- [JetBrains AI Assistant: custom models](https://www.jetbrains.com/help/ai-assistant/use-custom-models.html) and [Junie custom models](https://junie.jetbrains.com/docs/custom-llm-models.html)
- [OpenCode enterprise settings](https://opencode.ai/docs/enterprise/)
- [Private code completion tools](https://forgepc.co.uk/picks/best-local-code-autocomplete-tools-2026) and [Tabby licence terms](https://mylinux.work/guides/tabby-setup/)
- [Continue maintenance status](https://router.one/blog/github-copilot-byok-vs-continue-vs-cline)
- [SharePoint permissions in AI search](https://devblogs.microsoft.com/microsoft-frontier-company-engineering/sharepoint-doc-level-access/)

**Law**

- [UAE federal, DIFC and ADGM data laws](https://www.recordinglaw.com/world-laws/world-data-privacy-laws/uae-data-privacy-laws/)
- [GDPR transfer rules](https://news.meshlaw.ai/news/cross-border-data-transfers-guide-2026-07-05)

**This repository**

- [Security model](../adr/0006-security-model.md) · [Reference stack](../adr/0007-reference-stack.md) · [Enterprise architecture](../phases/05-enterprise-architecture.md) · [Hardening review](../setup/10-hardening-release.md)
