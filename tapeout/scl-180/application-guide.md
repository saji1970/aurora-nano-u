# Getting Aurora-Nano-U fabricated at SCL Mohali: ChipIN and DLI guide

Checked on 8 December 2026 against the C2S and ChipIN pages and MeitY releases listed at the end.
These programmes change often, so confirm dates and forms with ChipIN before relying on them.

## Two doors into SCL

| | A. ChipIN MPW through a C2S partner institute | B. DLI scheme as a company |
| --- | --- | --- |
| Who applies | a C2S Participating Institution (about 100 academic and R&D institutes, including IITs, NITs, IIITs, C-DAC centres) | a domestic company: DPIIT-recognised startup, Udyam-registered MSME, and since the 2026 revision other Indian companies |
| Fabrication | free shared MPW run at SCL 180 nm, batched about every 3 months | design infrastructure support (ChipIN EDA tools, IP, MPW fabrication) plus money |
| Money | none needed for the run | Product DLI: up to 50 % of eligible design cost, capped at ₹15 crore per application. Deployment DLI: 6 % to 4 % of net sales over 5 years, capped at ₹30 crore (DLI 1.0 figures; ISM 2.0 is revising these) |
| Time to chips | about 10 months from submission to packaged chips (MPW-VI: submitted Feb 2026, chips Dec 2026) | approval 3 to 6 months, then the same MPW timeline |
| Best for | this test chip, quickly and at no cost | the product that follows (the Aurora glasses NPU), once there is a company |

**Recommendation:** use door A for Aurora-Nano-U. Find a faculty member at a C2S institute who will run
the submission as a joint project (Saji as industry collaborator). Start door B in parallel only if an
Indian company exists or is planned for the glasses business, because DLI money is meant for the
product, not a teaching-scale test chip.

## Door A: ChipIN MPW through a partner institute

### 1. Find a partner

* The list of Participating Institutions is on the C2S portal (c2s.gov.in). Designs in MPW-VI came from
  IIT Ropar, IIT Roorkee, IIT Jammu, NIT Meghalaya and C-DAC, among others.
* Look for a VLSI or electronics faculty member who has already taped out through ChipIN: they know the
  forms and the SCL kit. IIT Ropar is closest to SCL Mohali, which helps for testing visits.
* What to offer them: a verified, open design ready for SCL layout; a co-authored paper or student project;
  test boards and the bring-up script; and credit on the chip.
* Use the partner email in `cover-letters.md`.

### 2. Get a Silicon Number

The partner sends the **Silicon_Number_Generation_Form** to chipin@cdac.in when a shuttle is announced.
The Silicon Number becomes the GDS top-cell name and file name.

### 3. Get the SCL PDK and tools

The partner institute's C2S account gives access to the SCL 180 nm design kit (under NDA) and to the
ChipIN EDA grid (Cadence, Synopsys, Siemens tools). Saji needs to be added as a project member or work
with the institute's students on the layout. Choose the 4-metal or 6-metal option: 6-metal makes routing
38,000 cells much easier and is the recommended choice.

### 4. Finish the layout

Follow steps 3 to 11 in `README.md`. Budget 4 to 8 weeks of an experienced layout engineer or a strong
master's student.

### 5. Submit

Rules from the MPW-VI announcement:

* Die size including seal ring: 2 × 2, 3 × 3, 4 × 4 or 5 × 5 mm only. Aurora-Nano-U uses **3 × 3 mm**.
* Packaging: chip-on-board QFN, 1.0 mm lead pitch, at most 100 pins. For a 3 × 3 mm die the options are
  7 × 7 mm/16, 8.4 × 8.4 mm/24, 9 × 9 mm/28, 10 × 10 mm/32, 14 × 14 mm/48 and 18 × 18 mm/64 pins.
  Aurora-Nano-U uses **7 × 7 mm QFN-16**.
* Bond pad pitch at least 90 µm; pads connected up to top metal; SCL standard and I/O cells unmodified and
  their names not reused.
* Seal ring tied to VSS, at least 10 µm from the chip edge, DRC clean. Origin at (0,0), top-right corner on
  an even integer, everything on a 0.005 µm grid.
* GDS file name `siliconnumber_ddmmyyyy_version.gds`, top cell = Silicon Number.
* Send by email only (no cloud links): the GDS; cksum and MD5 of the GDS; the Design Tapeout Submission
  Form (DTSF); the Process Information Sheet (PIS); DRC and antenna reports named after the GDS; stream-out
  log; device and layer lists; Silicon Number coordinates; any third-party or SCL IP used (none here);
  package GDS and bonding table (Excel).
* To chipin@cdac.in, copying the ChipIN contacts named in the current announcement and support.c2s@meity.gov.in.

### MPW-VI timeline, as a guide to the next run

| Step | MPW-VI date | Gap |
| --- | --- | --- |
| Announcement | 15 Dec 2025 | |
| Request Silicon Number | 24 Dec 2025 | +9 days |
| Initial design submission | 31 Jan 2026 | +5 weeks |
| ChipIN verification report | 5 Feb 2026 | |
| Final fab-ready GDS | 13 Feb 2026 | |
| Package GDS and bonding table | 20 Feb 2026 | |
| Submission to SCL | 28 Feb 2026 | |
| Fabrication | April 2026 | |
| Packaged chips back | 31 Dec 2026 | about 10 months after submission |

The window from announcement to final GDS is only about 8 weeks, so the partner and the SCL-ready layout
should be lined up before the next call opens. Watch c2s.gov.in (MPW services) and the ChipIN forum
(chipinconnect.cdacb.in).

## Door B: Design Linked Incentive (DLI)

* Portal: chips-dli.gov.in, run by C-DAC as nodal agency for MeitY. No application fee.
* Eligible: domestic companies with at least 51 % Indian ownership. DLI 1.0 was for DPIIT startups and
  MSMEs; the April 2026 revision under India Semiconductor Mission 2.0 opens it to larger Indian companies
  and to consortiums with foreign partners (up to 49 %). The revised caps were not yet published in the
  sources found, so check the portal for the current call.
* Documents (DLI 1.0): DPIIT recognition or Udyam registration, detailed project report in the C-DAC
  template, shareholding certified by a company secretary, board resolution for the signatory, audited
  accounts, a clean-status declaration, and the design architecture with block diagrams, IP list and
  technology readiness level.
* Process: register the company, submit the DPR, answer C-DAC's technical questions (30 to 45 days), then
  present to the project committee. Approval typically takes 3 to 6 months.
* What Aurora brings to a DLI application: this test chip as a working prototype (once fabricated), the
  Aurora-Nano architecture, the glasses product plan and the market numbers already in `docs/`.

## Sources

* ChipIN MPW-VI announcement: https://c2s.gov.in/MPW-VI_through_ChipIN.jsp
* PIB, Chips to Start-up programme (January 2026): https://static.pib.gov.in/WriteReadData/specificdocs/documents/2026/jan/doc2026118760301.pdf
* Startup India schemes playbook (June 2026): https://www.startupindia.gov.in/content/dam/startupindia/homebanners/Startup-Schemes-Playbook-June-2026.pdf
* DLI revision under ISM 2.0 (Communications Today, April 2026): https://www.communicationstoday.co.in/major-policy-reset-govt-opens-chip-design-scheme-to-global-partnerships/
* DLI application steps (third-party guide, NirmanKit): https://www.nirmankit.in/learn/semiconductor-dli-how-to
