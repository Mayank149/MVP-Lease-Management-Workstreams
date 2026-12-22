"""Generate 50 structurally diverse, content-dense 20-25 page lease PDFs (Batch 2: LEASE-6051..6100)."""

from __future__ import annotations

import argparse
import csv
from datetime import date, timedelta
from pathlib import Path
import random
import textwrap


def _pdf_escape(text: str) -> str:
    return (
        text.encode("latin-1", errors="replace")
        .decode("latin-1")
        .replace("\\", "\\\\")
        .replace("(", "\\(")
        .replace(")", "\\)")
    )


def _paginate_dense_pdf(
    blocks: list[tuple[str, str]],
    out_path: Path,
    lease_ref: str,
    header_tag: str,
    footer_label: str,
) -> tuple[int, float]:
    """Flow content continuously across full pages (zero half-empty pages). Returns (pages, last_page_fill_ratio)."""
    page_width = 595
    page_height = 842
    left_margin = 48
    top_y = 782
    bottom_y = 62

    pages_cmds: list[list[str]] = []
    cur_cmds: list[str] = []
    y = top_y

    def next_page() -> None:
        nonlocal cur_cmds, y
        if cur_cmds:
            pages_cmds.append(cur_cmds)
        cur_cmds = []
        y = top_y

    for style, text in blocks:
        if style == "TITLE":
            lines = textwrap.wrap(text, width=54)
            need = len(lines) * 19 + 8
            if y - need < bottom_y:
                next_page()
            cur_cmds.append("0.07 0.14 0.30 rg")
            for ln in lines:
                cur_cmds.append(f"BT /F2 14 Tf {left_margin} {y} Td ({_pdf_escape(ln)}) Tj ET")
                y -= 19
            y -= 6
        elif style == "H1":
            lines = textwrap.wrap(text, width=72)
            need = len(lines) * 15 + 14
            if y - need < bottom_y:
                next_page()
            y -= 6
            cur_cmds.append("0.09 0.22 0.44 rg")
            for ln in lines:
                cur_cmds.append(f"BT /F2 11 Tf {left_margin} {y} Td ({_pdf_escape(ln)}) Tj ET")
                y -= 15
            y -= 2
        elif style == "KV":
            lines = textwrap.wrap(text, width=92)
            need = len(lines) * 13 + 2
            if y - need < bottom_y:
                next_page()
            cur_cmds.append("0.11 0.13 0.18 rg")
            for ln in lines:
                cur_cmds.append(f"BT /F2 9.4 Tf {left_margin} {y} Td ({_pdf_escape(ln)}) Tj ET")
                y -= 13
            y -= 1
        elif style == "ROW":
            lines = textwrap.wrap(text, width=98)
            need = len(lines) * 12.2 + 2
            if y - need < bottom_y:
                next_page()
            cur_cmds.append("0.14 0.17 0.22 rg")
            for ln in lines:
                cur_cmds.append(f"BT /F1 8.9 Tf {left_margin} {y} Td ({_pdf_escape(ln)}) Tj ET")
                y -= 12.2
            y -= 1.5
        else:  # BODY
            lines = textwrap.wrap(text, width=94)
            need = len(lines) * 12.8 + 6
            if y - need < bottom_y:
                next_page()
            cur_cmds.append("0.16 0.19 0.24 rg")
            for ln in lines:
                cur_cmds.append(f"BT /F1 9.4 Tf {left_margin} {y} Td ({_pdf_escape(ln)}) Tj ET")
                y -= 12.8
            y -= 4.5

    if cur_cmds:
        pages_cmds.append(cur_cmds)

    last_fill = round((top_y - y) / (top_y - bottom_y), 3)
    total_pages = len(pages_cmds)
    content_streams: list[bytes] = []

    for p_idx, body_cmds in enumerate(pages_cmds, start=1):
        full_cmds = [
            "0.35 0.42 0.52 rg",
            f"BT /F1 8.0 Tf {left_margin} 812 Td ({_pdf_escape(header_tag)}) Tj ET",
            "0.78 0.83 0.90 RG 0.6 w",
            f"{left_margin} 804 m {page_width - left_margin} 804 l S",
            *body_cmds,
            "0.78 0.83 0.90 RG 0.6 w",
            f"{left_margin} 46 m {page_width - left_margin} 46 l S",
            "0.42 0.47 0.55 rg",
            f"BT /F1 8.0 Tf {left_margin} 33 Td ({_pdf_escape(footer_label)}) Tj ET",
            f"BT /F1 8.0 Tf {page_width - left_margin - 62} 33 Td ({_pdf_escape(f'Page {p_idx} of {total_pages}')}) Tj ET",
        ]
        content_streams.append("\n".join(full_cmds).encode("latin-1", errors="replace"))

    objects: list[bytes] = []
    page_ids = [5 + 2 * i for i in range(total_pages)]
    objects.append(b"<< /Type /Catalog /Pages 2 0 R >>")
    kids = " ".join(f"{pid} 0 R" for pid in page_ids)
    objects.append(f"<< /Type /Pages /Kids [{kids}] /Count {total_pages} >>".encode("ascii"))
    objects.append(b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>")
    objects.append(b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold >>")

    for i, cbytes in enumerate(content_streams):
        cid = 6 + 2 * i
        objects.append(
            f"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 {page_width} {page_height}] "
            f"/Resources << /Font << /F1 3 0 R /F2 4 0 R >> >> /Contents {cid} 0 R >>".encode("ascii")
        )
        objects.append(f"<< /Length {len(cbytes)} >>\nstream\n".encode("ascii") + cbytes + b"\nendstream")

    buf = bytearray(b"%PDF-1.4\n%\xe2\xe3\xcf\xd3\n")
    offsets = [0]
    for idx, body in enumerate(objects, start=1):
        offsets.append(len(buf))
        buf.extend(f"{idx} 0 obj\n".encode("ascii") + body + b"\nendobj\n")

    xref_pos = len(buf)
    out_buf_hdr = f"xref\n0 {len(objects) + 1}\n0000000000 65535 f \n".encode("ascii")
    buf.extend(out_buf_hdr)
    for off in offsets[1:]:
        buf.extend(f"{off:010d} 00000 n \n".encode("ascii"))
    buf.extend(f"trailer\n<< /Size {len(objects) + 1} /Root 1 0 R >>\nstartxref\n{xref_pos}\n%%EOF\n".encode("ascii"))

    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_bytes(bytes(buf))
    return total_pages, last_fill


ARCHETYPES = [
    {
        "code": "CBD_HQ",
        "title": "PRIME CBD CORPORATE HEADQUARTERS LEASE",
        "use_focus": "executive leadership offices, institutional treasury trading floors, board suites, and client advisory halls",
        "infra_focus": "dual diverse fibre risers, 24/7 concierge reception, dedicated executive lifts, and acoustic STC-52 partitioning",
        "sla_item": "Passenger lift peak-hour waiting time under 28 seconds with 99.2% monthly mechanical availability",
        "rating_scheme": "NABERS Energy / Green Star Performance",
    },
    {
        "code": "RETAIL_BANK",
        "title": "STREET-FRONT RETAIL FLAGSHIP & WEALTH LOUNGE LEASE",
        "use_focus": "ground-floor customer advisory banking, private wealth concierge, digital kiosks, and high-visibility storefront",
        "infra_focus": "laminated anti-bandit shopfront glazing, biometric night-safe vault room, illuminated fascia signage, and pedestrian forecourt access",
        "sla_item": "Core street-facing trading hours 08:00-20:00 Mon-Sat with 100% emergency roller-shutter and HVAC standby",
        "rating_scheme": "Retail Sustainability & Footfall Accessibility Charter",
    },
    {
        "code": "DATA_FACILITY",
        "title": "MISSION-CRITICAL DATA CENTER & DISASTER RECOVERY LEASE",
        "use_focus": "high-density server cages, trading latency infrastructure, NOC monitoring consoles, and BCP recovery seating",
        "infra_focus": "2N UPS power topology, N+1 chilled water CRAC units, 72-hour diesel bulk fuel reserve, VESDA aspirating smoke detection, and man-trap biometrics",
        "sla_item": "100.0% continuous critical power bus uptime with PUE strictly capped at <= 1.32 quarterly",
        "rating_scheme": "Uptime Institute Tier-III & ISO-27001 Physical Security",
    },
    {
        "code": "FLEX_HUB",
        "title": "ENTERPRISE FLEXIBLE WORKSPACE & TURNKEY HUB LICENCE",
        "use_focus": "turnkey agile project neighborhoods, overflow client squads, modular training auditorium, and hybrid touch-down zones",
        "infra_focus": "pre-cabled VLAN-isolated enterprise Wi-Fi 6E, serviced micro-kitchens, phone-booth pods, and automated visitor badge kiosk",
        "sla_item": "All-inclusive turnkey housekeeping, espresso/pantry replenishment, and AV helpdesk response within 15 minutes",
        "rating_scheme": "WELL Gold Workplace Wellness & Indoor Air Quality",
    },
    {
        "code": "OPS_CAMPUS",
        "title": "24/7 REGIONAL OPERATIONS & CONTACT-CENTER CAMPUS LEASE",
        "use_focus": "continuous multi-shift customer operations, fraud monitoring command center, staff training rooms, and wellness infirmary",
        "infra_focus": "around-the-clock chilled air supply, subsidized campus cafe seating, dedicated shuttle bus drop-off bay, and acoustic RT60 <= 0.45s baffles",
        "sla_item": "Uninterrupted 24/7 building security, fresh-air filtration >= 12 L/s/person, and shift-change shuttle coordination",
        "rating_scheme": "LEED Platinum Operations & Maintenance",
    },
    {
        "code": "SUBLEASE_DEED",
        "title": "TRI-PARTY COMMERCIAL SUBLEASE & STEP-IN DEED",
        "use_focus": "ring-fenced technology engineering wing, product design labs, and shared reception governance under Head Lease pass-through",
        "infra_focus": "inter-tenancy acoustic separation wall, dedicated sub-metered distribution board, shared comms room rack cage, and split lobby security",
        "sla_item": "Sublandlord pass-through of Head Landlord maintenance remedies within 24 hours of ticket escalation",
        "rating_scheme": "BREEAM In-Use Excellent & Shared Metering Protocol",
    },
]

GLOBAL_SITES = [
    ("Marunouchi Financial Plaza", "2-7-1 Marunouchi, Chiyoda-ku", "Tokyo 100-0005", "Japan", "JPY", "Tokyo", 140),
    ("Bishopsgate Exchange Tower", "110 Bishopsgate", "London EC2N 4AY", "United Kingdom", "GBP", "London", 0.78),
    ("Bahnhofstrasse Heritage Haus", "42 Bahnhofstrasse", "Zurich 8001", "Switzerland", "CHF", "Zurich", 0.88),
    ("Hudson Yards North Spire", "55 Hudson Yards", "New York NY 10001", "United States", "USD", "New_York", 1.0),
    ("Bay Street Commerce Place", "199 Bay Street", "Toronto ON M5L 1E2", "Canada", "CAD", "Toronto", 1.35),
    ("Mainzer Landstrasse Atrium", "49 Mainzer Landstrasse", "Frankfurt 60329", "Germany", "EUR", "Frankfurt", 0.92),
    ("One Raffles Link Annex", "1 Raffles Link", "Singapore 039393", "Singapore", "SGD", "Singapore", 1.34),
    ("Two International Quay", "8 Finance Street, Central", "Hong Kong", "Hong Kong", "HKD", "HongKong", 7.80),
    ("Quay Quarter Commercial", "50 Bridge Street", "Sydney NSW 2000", "Australia", "AUD", "Sydney", 1.52),
    ("Southbank Riverwalk Tower", "2 Southbank Boulevard", "Melbourne VIC 3006", "Australia", "AUD", "Melbourne", 1.52),
    ("Viaduct Harbour Precinct", "21 Customs Street West", "Auckland 1010", "New Zealand", "NZD", "Auckland", 1.65),
    ("DIFC Gate Village Block 4", "Al Mustaqbal Street", "Dubai", "UAE", "USD", "Dubai", 1.0),
]

LANDLORDS_POOL = [
    "Mitsui Global Urban Properties Kabushiki Kaisha",
    "Thames Estuary Institutional Freehold Holdings Ltd",
    "Helvetia Core Commercial Real Estate AG",
    "Hudson Institutional Asset Partners LLC",
    "Maple Leaf Pension Real Property Corporation",
    "Rhein-Main Sustainable Offices GmbH",
    "Temasek Marina Commercial Holdings Pte Ltd",
    "Victoria Harbour Skyline Estates Limited",
    "Coral Sea Prime Tower Custodian Pty Ltd",
    "Southern Hemisphere Core Property Fund Pty Ltd",
    "Al-Maktoum Financial Precinct Freehold Authority",
    "Nordic Sovereign Office Investments AB",
]

TENANTS_POOL = [
    "Northstar Global Markets & Execution Division",
    "Northstar Digital Banking & Cloud Infrastructure Group",
    "Northstar Private Wealth & Fiduciary Services",
    "Northstar Institutional Custody & Treasury Operations",
    "Northstar Enterprise AI & Risk Analytics Lab",
    "Northstar Retail Client Solutions & Advisory",
    "Northstar Cross-Border Payments & Settlement Unit",
]

LAW_FIRMS = [
    "Ashurst International Real Estate Practice",
    "Clifford Chance Global Property Counsel",
    "Allens Commercial Leasing Partners",
    "Herbert Smith Freehills Infrastructure Group",
    "Linklaters Cross-Border Real Estate Team",
    "Baker McKenzie Corporate Real Estate Desk",
]

ZONE_NAMES = [
    "Executive Boardroom & Client Concierge Wing",
    "Open-Plan Agile Neighborhood North",
    "Open-Plan Agile Neighborhood South",
    "Focus Acoustic Booths & Quiet Library",
    "MDF / Server Rack & Comms Conditioning Room",
    "Staff Kitchenette, Cafe & Social Breakout Hub",
    "Compliance War Room & Confidential Review Suite",
    "Training Seminar Hall & Townhall Collaboration Step",
    "Wellness, First-Aid & Quiet Mothering Suite",
    "Printer Copy Alcove, Mailroom & Storage Vault",
    "Client Briefing Video Telepresence Pods",
    "Disaster Recovery Hot-Standby Bullpen",
]

OUTGOING_ITEMS = [
    ("Municipal Property & Land Rates", 0.19),
    ("Regional Land / Sovereign Real Estate Tax", 0.13),
    ("Central Chiller Plant & Condenser Maintenance", 0.11),
    ("Vertical Lift & Escalator Preventative Contract", 0.09),
    ("Common-Area High-Voltage Electricity & Lighting", 0.14),
    ("Potable Water, Trade Waste & Grease Trap Service", 0.04),
    ("24/7 Concierge Desk, CCTV & Access Control Security", 0.10),
    ("Base-Building Comprehensive Property Insurance", 0.06),
    ("Daily Common-Lobby & End-of-Trip Cleaning", 0.07),
    ("Fire Detection, Sprinkler Wet-Pipe & EWIS Testing", 0.04),
    ("Smart Building BMS Telemetry & Audit Administration", 0.03),
]

MAKE_GOOD_TRADES = [
    ("Partition & Acoustic Wall Demolition & Cartage", 0.24),
    ("Carpet Tile Uplift, Slab Grinding & Moisture Seal", 0.18),
    ("Base-Building Ceiling Grid & LED Troffer Reinstatement", 0.16),
    ("Structured Cat6A Cabling Strip-Out & Riser Seal", 0.11),
    ("Kitchenette Plumbing Cap-Off & Waterproofing", 0.09),
    ("HVAC Diffuser Re-Balancing & Commissioning Sign-Off", 0.08),
    ("Exterior/Lobby Signage Removal & Stone Polish", 0.06),
    ("Environmental Rubbish Audit & Independent Certifier Fee", 0.08),
]


def _estimate_lines(blocks: list[tuple[str, str]]) -> float:
    """Estimate rendered vertical points matching _paginate_dense_pdf exact spacing."""
    pts = 0.0
    for style, txt in blocks:
        if style == "TITLE":
            pts += len(textwrap.wrap(txt, 54)) * 19 + 6
        elif style == "H1":
            pts += len(textwrap.wrap(txt, 72)) * 15 + 8
        elif style == "KV":
            pts += len(textwrap.wrap(txt, 92)) * 13 + 1
        elif style == "ROW":
            pts += len(textwrap.wrap(txt, 98)) * 12.2 + 1.5
        else:
            pts += len(textwrap.wrap(txt, 94)) * 12.8 + 4.5
    return pts


def _build_diverse_lease(index: int, target_pages: int) -> tuple[str, str, str, list[tuple[str, str]], dict[str, str]]:
    """Construct a completely unique 20-25 page commercial agreement tailored by archetype, city, and seed."""
    rng = random.Random(905000 + index * 37)
    lease_num = f"LEASE-{6000 + index}"
    arch = ARCHETYPES[(index * 5 + rng.randint(0, 5)) % len(ARCHETYPES)]
    bldg, street, postcode, country, curr, city_slug, fx_to_usd = GLOBAL_SITES[(index * 7 + rng.randint(0, 3)) % len(GLOBAL_SITES)]

    floor_start = 1 if arch["code"] == "RETAIL_BANK" else rng.randint(2, 42)
    multi_floor = (index % 4 == 0) and arch["code"] in ("CBD_HQ", "OPS_CAMPUS")
    floor_label = f"Levels {floor_start}-{floor_start + 1}" if multi_floor else f"Level {floor_start}"
    suite_id = f"{arch['code'][:3]}-{floor_start:02d}{chr(65 + (index % 6))}"
    premises_str = f"{bldg}, {floor_label}"
    prop_code = f"PROP-{700 + index}"

    landlord = LANDLORDS_POOL[(index * 3 + rng.randint(0, 4)) % len(LANDLORDS_POOL)]
    tenant = TENANTS_POOL[(index * 2 + rng.randint(0, 3)) % len(TENANTS_POOL)]
    counsel = LAW_FIRMS[index % len(LAW_FIRMS)]

    nla_sqm = rng.randint(620, 4850)
    total_desks = max(18, int(round(nla_sqm / rng.uniform(13.5, 22.0))))
    bookable_desks = max(12, int(round(total_desks * rng.uniform(0.72, 0.94))))
    parking_bays = 0 if arch["code"] == "RETAIL_BANK" else rng.randint(4, 34)
    kw_power = rng.randint(450, 2800) if arch["code"] == "DATA_FACILITY" else rng.randint(80, 320)

    usd_monthly_base = rng.randint(12000, 95000)
    step_round = 10000 if curr == "JPY" else (1000 if curr == "HKD" else 100)
    monthly_rent = max(step_round, int(round((usd_monthly_base * fx_to_usd) / step_round) * step_round))
    annual_rent = monthly_rent * 12

    start_date = date(2024, 6, 1) + timedelta(days=rng.randint(0, 720))
    term_years = rng.randint(3, 10)
    expiry_date = date(start_date.year + term_years, start_date.month, min(28, start_date.day)) - timedelta(days=1)
    fmt_start = start_date.strftime("%d %B %Y").lstrip("0")
    fmt_exp = expiry_date.strftime("%d %B %Y").lstrip("0")

    esc_pct = round(rng.choice([2.25, 2.5, 2.75, 3.0, 3.25, 3.5, 3.85, 4.0, 4.25, 4.5]), 2)
    cpi_spread = round(rng.uniform(0.4, 1.5), 2)
    market_cap = round(esc_pct + rng.uniform(2.0, 4.5), 2)
    review_styles = [
        f"Compounding fixed annual increase of {esc_pct:.2f}% effective on each anniversary of {fmt_start}.",
        f"Indexed annually to {country} Consumer Price Index (CPI) plus {cpi_spread:.2f}% margin, floored at 2.00% and capped at {market_cap:.2f}%.",
        f"Step-up schedule of {esc_pct:.2f}% in Years 1-{max(2, term_years // 2)}, followed by independent open-market valuation reset capped at +/- 6.50%.",
        f"Dual-index ratchet equal to the greater of {esc_pct:.2f}% fixed or published regional Commercial Office Wage/CPI benchmark up to {market_cap:.2f}%.",
    ]
    rev_kind = ["Fixed", "CPI + Spread", "Mid-Term Market", "Dual-Index Ratchet"][index % 4]
    rev_clause = review_styles[index % len(review_styles)]

    gross_or_net = rng.choice(["Triple-Net (NNN)", "Semi-Gross (Base-Year Stop)", "Modified Net (Cap-Protected)"])
    outgoings_share = round(rng.uniform(2.15, 18.60), 2)
    outgoings_pa = int(round((annual_rent * rng.uniform(0.18, 0.34)) / step_round) * step_round)
    bg_months = rng.choice([3, 4, 5, 6])
    bg_amt = monthly_rent * bg_months
    fitout_grant = int(round((annual_rent * rng.uniform(0.25, 0.65)) / step_round) * step_round)
    rent_free_m = rng.randint(1, 7)
    make_good_amt = int(round((annual_rent * rng.uniform(0.15, 0.38)) / step_round) * step_round)
    insurance_limit = rng.choice([10, 15, 20, 25, 40, 50])
    insurance_units = 1000000

    break_month = rng.choice([18, 24, 30, 36, 42])
    break_notice_days = rng.choice([60, 90, 120, 150, 180, 240, 270])
    break_fee_m = rng.choice([2, 3, 4])
    break_fee_amt = monthly_rent * break_fee_m

    renew_opts = rng.choice([1, 2])
    renew_yrs = rng.choice([2, 3, 5])
    renew_notice_min = rng.choice([6, 9, 12])
    renew_notice_max = renew_notice_min + 3

    cure_money = rng.choice([5, 7, 10, 14, 21])
    cure_non_money = rng.choice([21, 28, 30, 45])
    turnover_pct = round(rng.uniform(3.5, 8.0), 2)
    pue_cap = round(rng.uniform(1.24, 1.38), 2)

    blocks: list[tuple[str, str]] = [
        ("TITLE", f"{arch['title']} - {lease_num}"),
        ("BODY", f"PORTFOLIO CONTRACT PACK ({lease_num} | {arch['code']}): Synthetic institutional commercial lease executed across {country} ({city_slug}), drafted for full-text multi-page analysis, clause search, and structured extraction."),
        ("H1", "SECTION 1. COMMERCIAL KEY TERMS & IDENTIFICATION MATRIX"),
        ("KV", f"Lease reference: {lease_num}"),
        ("KV", f"Lease Archetype: {arch['code']} ({gross_or_net}) | Initial Term: {term_years} Years"),
        ("KV", f"Premises: {premises_str}"),
        ("KV", f"Wing / Unit ID: {suite_id} | Property Reference: {prop_code} | Country: {country}"),
        ("KV", f"Location: {street}, {postcode}"),
        ("KV", f"Monthly rent: {curr} {monthly_rent:,} per month"),
        ("KV", f"Annual Base Rent: {curr} {annual_rent:,} per annum"),
        ("KV", f"Commencement date: {fmt_start}"),
        ("KV", f"Expiry date: {fmt_exp}"),
        ("KV", f"Floor Area: {nla_sqm:,} sqm NLA | Capacity: {total_desks} total desks ({bookable_desks} bookable) | Power: {kw_power} kW"),
        ("KV", f"Landlord: {landlord}"),
        ("KV", f"Tenant: {tenant}"),
        ("KV", f"Drafting Counsel: {counsel} | Security Guarantee: {curr} {bg_amt:,} ({bg_months} months)"),
    ]

    # Build rich narrative articles tailored to archetype & randomized phrasing order
    article_sections: list[tuple[str, list[str]]] = [
        (
            "PARTIES, GRANT AND PREMISES DEMISED",
            [
                f"1.1 Contracting Parties: This instrument binds {landlord} (Landlord) and {tenant} (Tenant) in respect of {suite_id} at {premises_str}, {street}, {postcode}.",
                f"Premises description: The demised area comprises {nla_sqm:,} square metres of net lettable floorplate on {floor_label} of {bldg}, configured specifically for {arch['use_focus']}, together with {parking_bays} basement bays and dedicated riser capacity of {kw_power} kW.",
                f"1.2 Infrastructure Inclusion: The grant includes continuous non-exclusive use of Common Areas and exclusive technical access to {arch['infra_focus']}.",
                f"1.3 Measurement Protocol: Within 30 Business Days of {fmt_start}, either party may verify surveyed NLA under {country} measurement standards; deviations over 1.25% adjust rent and Building Share ({outgoings_share:.2f}%) proportionately.",
                f"1.4 Quiet Possession & Entry Protocol: Upon punctual payment of {curr} {monthly_rent:,} monthly, the Tenant holds uninterrupted possession. Landlord engineering inspections require 48 hours' written notice except during fire or flood emergencies.",
            ],
        ),
        (
            "TERM, COMMENCEMENT, HANDOVER & WORKPLACE READINESS",
            [
                f"2.1 Fixed Term Duration: The initial lease spans {term_years} consecutive years starting {fmt_start} and concluding at midnight on {fmt_exp}, subject to Early Termination rights in Clause 10 and Renewal Options in Clause 9.",
                f"2.2 Early Access & Fit-Out Mobilisation: The Landlord grants {rng.randint(3, 8)} weeks of rent-free early contractor access prior to {fmt_start} to install cabling, {arch['infra_focus']}, and environmental telemetry.",
                f"2.3 Handover Conditions Precedent: Delivery requires signed occupancy permit, base HVAC commissioning certificate, balanced electrical switchboards rated to {kw_power} kW, and verified fire-egress compliance for {total_desks} occupants.",
                f"2.4 Liquidated Delay Credits: If base-building handover slips beyond 14 days from target readiness, Base Rent abates at 1.5 days credit for every 1 day of Landlord-caused delay.",
            ],
        ),
        (
            "BASE RENT, INCENTIVES, REVIEW ESCALATION & TAXATION",
            [
                f"3.1 Payment Schedule: Base Rent of {curr} {monthly_rent:,}.00 ({curr} {annual_rent:,}.00 annually) is payable monthly in advance via SWIFT/EFT by the first Business Day of each calendar month.",
                f"Rent review: {rev_clause}",
                f"3.2 Archetype Financial Adjustment ({arch['code']}): " + (
                    f"In addition to Base Rent, Retail Turnover Rent equals {turnover_pct:.2f}% of gross annual branch fee revenue exceeding {curr} {annual_rent * 6:,}."
                    if arch["code"] == "RETAIL_BANK"
                    else f"Critical power consumption above {int(kw_power * 0.7)} kW continuous draw is metered at wholesale utility tariff plus 3.5% distribution recovery with PUE strictly capped at <= {pue_cap}."
                    if arch["code"] == "DATA_FACILITY"
                    else f"Turnkey workspace pricing bundles furniture depreciation, pantry supplies, and meeting room credits ({rng.randint(80, 240)} hours/month) within Base Rent."
                    if arch["code"] == "FLEX_HUB"
                    else f"Rent structure follows {gross_or_net} accounting, keeping Landlord recovery transparent and predictable across all {term_years} lease years."
                ),
                f"3.3 Tenant Incentive & Amortization: {landlord} provides {rent_free_m} months of rent abatement plus a cash capital fit-out allowance of {curr} {fitout_grant:,}, amortizing straight-line across {term_years * 12} months.",
                f"3.4 Overdue Interest & Taxes: Unpaid rent beyond {cure_money} days accrues interest at benchmark policy rate + {round(rng.uniform(1.5, 3.5), 2):.2f}% p.a. Tenant pays applicable VAT/GST/consumption tax on taxable supplies.",
            ],
        ),
        (
            "OUTGOINGS, OPERATING EXPENSES & AUDIT TRANSPARENCY",
            [
                f"4.1 Building Share Calculation: The Tenant bears {outgoings_share:.2f}% of recoverable operating outgoings for {bldg}, budgeted in Year 1 at {curr} {outgoings_pa:,} per annum ({curr} {int(outgoings_pa / 12):,} per month).",
                f"4.2 Permissible Operating Costs: Recoverable items strictly cover municipal rates, land tax, base-building electricity/water, chiller plant servicing, lift contracts, security guards, common cleaning, and fire testing.",
                f"4.3 Excluded Capital Items: Landlord debt interest, ground lease rents, facade structural re-cladding, roof replacement, vacant-suite marketing, and broker commissions are permanently excluded.",
                f"4.4 Year-End Reconciliation & Audit: Within 90 days of financial year close, {landlord} issues a CPA-audited Outgoings Certificate. Over-collections refund within 21 Business Days; {tenant} may inspect general ledger vouchers for 120 days.",
            ],
        ),
        (
            "SECURITY INSTRUMENT, BANK GUARANTEE & PARENT COVENANTS",
            [
                f"5.1 Irrevocable Bank Guarantee: Prior to handover, {tenant} delivers an unconditional on-demand Bank Guarantee for {curr} {bg_amt:,} ({bg_months} months' initial Base Rent) issued by a Tier-1 bank rated A- or better.",
                f"5.2 Encashment Protocol: Any draw against the Bank Guarantee requires at least {cure_money} Business Days' prior itemized written notice specifying the exact unremedied default or certified Make-Good shortfall.",
                f"5.3 Step-Down & Release: After Year {max(2, term_years - 2)} with zero payment defaults, the guarantee steps down by 25%. Full original return occurs within 15 Business Days of {fmt_exp} handover completion.",
                f"5.4 Corporate Reorganization Safeguard: Internal group restructures where Northstar Financial Group Parent Holdings retains >50% voting control do not require replacement security provided net tangible assets remain >= {curr} {bg_amt * 20:,}.",
            ],
        ),
        (
            "MAINTENANCE, BASE-BUILDING SLAS & PENALTY CREDITS",
            [
                f"6.1 Landlord Base-Building Duties: {landlord} keeps structural concrete slabs, curtain-wall weatherproofing, main risers, life-safety sprinklers, and central plant compliant with {country} statutory codes.",
                f"6.2 Critical Performance Guarantee: {arch['sla_item']}.",
                f"6.3 SLA Remediation & Rent Credits: Unplanned outages of HVAC, lifts, or critical power on {floor_label} lasting > 4 consecutive hours trigger mandatory root-cause reporting within 24 hours; outages > 24 hours trigger 200% daily Base Rent credit.",
                f"6.4 Tenant Internal Upkeep: {tenant} maintains floor finishes, internal partition hardware, supplemental server-room split AC units, audio-visual conferencing equipment, and ergonomic workstation furniture.",
            ],
        ),
        (
            "WORKPLACE SENSORS, IOT TELEMETRY & PRIVACY GOVERNANCE",
            [
                f"7.1 Occupancy & Air-Quality Telemetry: {tenant} operates {total_desks} low-voltage desk sensors, badge turnstile counters, and CO2/PM2.5 environmental probes across {suite_id} to optimize space and HVAC energy.",
                f"7.2 Zero-PII Privacy Mandate: Raw badge-logon identifiers (PERSON_REF) are quarantined strictly inside protected ingestion storage and scrubbed prior to analytical reporting; dashboards measure only anonymised desk utilisation ratios.",
                f"7.3 ESG & Green Lease Commitment: Parties jointly maintain {arch['rating_scheme']} compliance, sharing 15-minute electricity and water sub-meter feeds quarterly to eliminate after-hours phantom loads.",
                f"7.4 Cybersecurity & Network Isolation: Building IoT sensor gateways connect solely over isolated Tenant VLANs without bridging into base-building BMS controls.",
            ],
        ),
        (
            "FIT-OUT, ALTERATIONS, SIGNAGE & ACCESS LOGISTICS",
            [
                f"8.1 Non-Structural Flexibility: Reconfiguring workstation clusters between {bookable_desks} and {total_desks + 12} seats, relocating demountable acoustic pods, or adding AV screens requires zero formal Landlord consent.",
                f"8.2 Structural / Wet-Area Approvals: Slab penetrations, additional internal staircases, or drainage extensions require Landlord consent (not unreasonably withheld; deemed approved if no reasoned objection within 12 Business Days).",
                f"8.3 Signage & Wayfinding: {tenant} holds prominent lobby directory strips and {floor_label} reception branding; retail/flagship sites additionally hold illuminated exterior street fascia rights.",
                f"8.4 Loading Dock & Freight Lift Rules: Deliveries >150 kg reserve the freight lift 24 hours ahead via the concierge portal; contractors hold {curr} {insurance_limit:,},000,000 public liability coverage.",
            ],
        ),
        (
            "RENEWAL OPTIONS, EXPANSION RIGHTS & HOLDING OVER",
            [
                f"9.1 Options to Renew ({renew_opts} x {renew_yrs} Years): Provided no unremedied Event of Default exists, {tenant} holds {renew_opts} sequential option(s) to extend {lease_num} for {renew_yrs} years each beyond {fmt_exp}.",
                f"9.2 Option Exercise Window: Written notice must be served between {renew_notice_max} months and {renew_notice_min} months prior to {fmt_exp}. Commencing renewal rent resets to fair effective market rent (accounting for comparable incentives).",
                f"9.3 Right of First Offer (ROFO): Before leasing any contiguous vacant suite on Level {max(1, floor_start - 1)} or Level {floor_start + 1} to a third party, {landlord} must first offer identical terms to {tenant} for 15 Business Days.",
                f"9.4 Holding Over Provision: Remaining after {fmt_exp} with Landlord consent creates a monthly tenancy at 105% of trailing rent ({curr} {int(monthly_rent * 1.05):,}/month), terminable by either party on 30 days' notice.",
            ],
        ),
        (
            "EARLY TERMINATION (BREAK CLAUSE), ASSIGNMENT & SUBLETTING",
            [
                f"10.1 Tenant Break / Early Exit Clause: At any date following Month {break_month} from {fmt_start}, {tenant} may terminate {lease_num} early by serving at least {break_notice_days} days' prior written Break Notice on {landlord}.",
                f"10.2 Break Fee Calculation: On the Break Date, {tenant} pays an early-exit fee equal to {break_fee_m} months' prevailing Base Rent ({curr} {break_fee_amt:,} at initial rate) plus the unamortized straight-line balance of {curr} {fitout_grant:,}.",
                f"10.3 Assignment & Subletting: {tenant} may assign or sublet up to 100% of {suite_id} with Landlord consent (not unreasonably withheld for solvent counterparties).",
                f"10.4 Affiliate & Vendor Sharing Carve-Out: Co-location of auditors, technology integrators, or Northstar group subsidiaries inside {premises_str} requires only 10 Business Days' notification with zero consent fee.",
            ],
        ),
        (
            "INSURANCE, INDEMNITIES, FORCE MAJEURE & ABATEMENT",
            [
                f"11.1 Public Liability Coverage: {tenant} maintains at least {curr} {insurance_limit * insurance_units:,} per occurrence public liability insurance covering {premises_str} and furnishes annual renewal certificates.",
                f"11.2 Property & Machinery Insurance: {landlord} insures full replacement value of {bldg} including 24 months' loss-of-rent cover; {tenant} insures internal fit-out, workstations, and plate glass.",
                f"11.3 Force Majeure & Access Denial Abatement: If fire, flood, structural hazard, or government public-health closure prevents safe access to {floor_label} for > 3 consecutive Business Days, Base Rent and Outgoings abate 100% pro-rata until restored.",
                f"11.4 Extended Damage Break: If {bldg} cannot be safely re-opened within 75 days of major casualty, {tenant} may terminate {lease_num} immediately with full Bank Guarantee refund.",
            ],
        ),
        (
            "MAKE-GOOD REINSTATEMENT, DEFAULTS & DISPUTE RESOLUTION",
            [
                f"12.1 Make-Good Baseline: Upon final vacation, unless the Landlord elects to retain installed partitions, {tenant} removes loose workstations and IT racks and restores finishes to the benchmark Condition Report dated {fmt_start} (fair wear and tear excluded).",
                f"12.2 Cash Make-Good Settlement Option: {tenant} may elect by notice at least 60 days prior to {fmt_exp} to pay a fixed all-in Make-Good cash settlement of {curr} {make_good_amt:,}.00 in complete release of reinstatement obligations.",
                f"12.3 Default & Cure Windows: Monetary defaults allow {cure_money} calendar days to cure after formal default notice; non-monetary defaults allow {cure_non_money} days (or longer if diligently pursued).",
                f"12.4 Escalation, Mediation & Governing Law: Senior executives negotiate for 15 Business Days prior to commercial mediation in {city_slug}. {lease_num} is governed exclusively by the laws of {country}.",
            ],
        ),
    ]

    # Shuffle middle articles deterministically per index so section ordering varies across PDFs
    head_art = article_sections[:2]
    mid_art = article_sections[2:-1]
    rng.shuffle(mid_art)
    tail_art = article_sections[-1:]
    for sec_idx, (sec_title, paras) in enumerate(head_art + mid_art + tail_art, start=2):
        blocks.append(("H1", f"SECTION {sec_idx}. {sec_title}"))
        for p in paras:
            blocks.append(("BODY", p))

    # Add 6 additional substantive legal articles so narrative clauses are comprehensive & distinct
    privacy_law_map = {
        "Japan": "Act on the Protection of Personal Information (APPI)",
        "United Kingdom": "UK GDPR and Data Protection Act 2018",
        "Switzerland": "Swiss Federal Act on Data Protection (FADP)",
        "United States": "applicable New York / federal commercial privacy regulations",
        "Canada": "PIPEDA commercial workplace privacy standards",
        "Germany": "EU GDPR and BDSG workplace telemetry standards",
        "Singapore": "Singapore Personal Data Protection Act (PDPA)",
        "Hong Kong": "Hong Kong Personal Data (Privacy) Ordinance (PDPO)",
        "Australia": "Australian Privacy Principles (Privacy Act 1988)",
        "New Zealand": "New Zealand Privacy Act 2020",
        "UAE": "DIFC Data Protection Law No. 5 of 2020",
    }
    priv_statute = privacy_law_map.get(country, f"{country} commercial data protection law")

    extra_articles: list[tuple[str, list[str]]] = [
        (
            "BUILDING SECURITY, ACCESS CREDENTIALS & BIOMETRICS",
            [
                f"13.1 Turnstile & Lift Integration: {landlord} operates destination-control passenger lifts in {bldg} integrated with encrypted HID/NFC access credentials issued for up to {total_desks + 25} active Tenant personnel.",
                f"13.2 Biometric & Visitor Logs: Any visitor reception kiosk on {floor_label} purges personal government ID scans automatically within 30 days under {priv_statute}; {tenant} controls suite-level door schedules independently.",
                f"13.3 24/7 Emergency Watch: {bldg} security control room staffs licensed guards continuously, maintaining CCTV retention of minimum 45 days across lobbies, loading docks, and {parking_bays} basement bays.",
                f"13.4 Security Breach Notification: Each party notifies the other within 12 hours of any physical tailgating incident, lost master credential, or unauthorized access alarm impacting {suite_id}.",
            ],
        ),
        (
            "CONFIDENTIALITY, REGULATORY ACCESS & DATA SOVEREIGNTY",
            [
                f"14.1 Commercial Confidentiality: Both parties treat Base Rent ({curr} {monthly_rent:,}/mo), fit-out grants ({curr} {fitout_grant:,}), break thresholds, and security covenants as strictly confidential.",
                f"14.2 Permitted Regulatory Disclosures: Neither party breaches confidentiality by disclosing terms to prudential banking supervisors, tax auditors, external valuers, or secured cloud governance platforms.",
                f"14.3 Analytical Telemetry Segregation: All desk presence events and space counts exported for executive workplace reporting comply with {priv_statute} by isolating raw PERSON_REF tokens inside RAW ingestion storage.",
                f"14.4 Survival Period: Confidentiality obligations under {lease_num} survive expiration or early break termination for five (5) years.",
            ],
        ),
        (
            "ENVIRONMENTAL COMPLIANCE, HAZARDOUS SUBSTANCES & DECARBONIZATION",
            [
                f"15.1 Zero Hazardous Materials Warranty: {landlord} warrants {bldg} is free of friable asbestos, PCB transformers, and toxic soil contamination prior to {fmt_start}.",
                f"15.2 Net-Zero Electricity & Renewable PPAs: Both parties collaborate to transition {floor_label} sub-metered power toward 100% certified renewable procurement aligned with {arch['rating_scheme']}.",
                f"15.3 Circular Fit-Out & Furniture Reuse: During mid-term churn or Make-Good under Clause 12, at least 75% by weight of redundant modular workstations and carpet tiles must be diverted from landfill.",
                f"15.4 Indoor Air Quality Standards: Landlord guarantees CO2 concentration stays below 850 ppm and TVOC below 300 ug/m3 during core operating hours across {total_desks} occupied seats.",
            ],
        ),
        (
            "REDEVELOPMENT, NEIGHBOURING WORKS & RELOCATION PROTECTIONS",
            [
                f"16.1 No Forced Relocation Protection: During the initial {term_years}-year Term, {landlord} may not compel {tenant} to relocate from {premises_str} to another floor or building.",
                f"16.2 Adjacent Construction Mitigation: Any landlord base-building refurbishment on adjacent floors must enforce acoustic barriers, dust containment, and zero noisy drilling between 08:00 and 18:00 Business Days.",
                f"16.3 Scaffold & Natural Light Protection: If external facade maintenance scaffolding obscures > 25% of {suite_id} perimeter glazing for more than 10 consecutive Business Days, Base Rent abates by 12.5% during obstruction.",
                f"16.4 Crane Airspace & Roof Plant Access: Tenant grants reasonable roof-riser maintenance coordination provided emergency power ({kw_power} kW) remains completely uninterrupted.",
            ],
        ),
        (
            "LETTER OF CREDIT REPLACEMENT, INSOLVENCY & STEP-IN PROTECTIONS",
            [
                f"17.1 Evergreen Letter of Credit Terms: Any bank guarantee or standby letter of credit for {curr} {bg_amt:,} must carry automatic annual evergreen renewal with minimum 60 days' bank non-renewal notice.",
                f"17.2 Lender Non-Disturbance Agreement (SNDA): {landlord} must procure a binding Subordination & Non-Disturbance Deed from its senior mortgagee confirming {lease_num} continues undisturbed upon any landlord foreclosure.",
                f"17.3 Tenant Insolvency Safeguards: Appointment of an external administrator does not trigger automatic forfeiture provided Base Rent ({curr} {monthly_rent:,}) and Outgoings continue being paid punctually.",
                f"17.4 Cross-Default Prohibition: Any dispute under separate Northstar group leases in other buildings cannot trigger cross-default or guarantee encashment under {lease_num}.",
            ],
        ),
        (
            "NOTICES, ELECTRONIC EXECUTION, COUNTERPARTS & GOVERNING VENUE",
            [
                f"18.1 Formal Service Channels: All notices under {lease_num} must reference '{lease_num} | {suite_id}' and be delivered via registered courier to {street}, {postcode} with simultaneous digital copy to corporate legal counsel ({counsel}).",
                f"18.2 Deemed Receipt Timelines: Courier delivery is deemed received upon signed docket; confirmed corporate email sent before 17:00 {city_slug} local time is deemed received that same Business Day.",
                f"18.3 Electronic Signatures & Precedence: DocuSign/AdobeSign cryptographic execution carries full statutory validity in {country}. In conflict between Schedules and main Articles, Schedule 6 Special Covenants prevail.",
                f"18.4 Anti-Bribery & Sanctions Compliance: Both parties warrant compliance with anti-money laundering, anti-bribery, and international sanctions statutes throughout the {term_years}-year Term.",
            ],
        ),
    ]

    extra_articles.extend([
        (
            "PANDEMIC RESILIENCE, AIR QUALITY & BUSINESS CONTINUITY",
            [
                f"19.1 Public Health Emergency Protocol: During any statutory public-health directive restricting office density in {city_slug}, {landlord} operates 100% outside-air purge cycles prior to 07:00 and maintains touchless entry across all Common Areas of {bldg}.",
                f"19.2 Access Control Continuity: Essential BCP staff of {tenant} retain 24/7 lift access to {suite_id} and {kw_power} kW comms risers unless civil authorities legally close {street}.",
                f"19.3 Cleaning & Disinfection Escalation: High-touch turnstiles, lift buttons, and shared end-of-trip fixtures receive hospital-grade sanitization twice daily funded within Schedule 3 Outgoings.",
            ],
        ),
        (
            "INTELLECTUAL PROPERTY, SIGNAGE & BUILDING NAMING RIGHTS",
            [
                f"20.1 Tenant Marks & Directory Presence: {tenant} retains sole ownership of Northstar trademarks; {landlord} displays approved corporate identity on {bldg} lobby directory screens and Level {floor_label} entrance glazing.",
                f"20.2 Restriction on Competing Signage: For flagship or anchor occupancies exceeding {nla_sqm:,} sqm, Landlord will not install direct competitor external podium logos directly adjacent to {suite_id} main entry.",
                f"20.3 Photography & Marketing Consent: Neither party may publish interior photographs of {suite_id} fit-out or security hardware in marketing brochures without prior written approval.",
            ],
        ),
        (
            "TELECOMMUNICATIONS DIVERSITY, ROOF RIGHTS & SMART RISERS",
            [
                f"21.1 Carrier Neutrality & Lead-In Diversity: {bldg} maintains at least three independent Tier-1 fibre carriers entering via physically diverse street conduits to {suite_id} MDF room.",
                f"21.2 Rooftop Antenna / Microwave Licence: Subject to structural engineer sign-off, {tenant} may install one low-profile satellite or microwave redundancy dish on {bldg} roof riser at nominal {curr} 1.00 annual licence.",
                f"21.3 Riser Pathway Protection: Inter-floor cabling serving {total_desks} workstations uses LSZH fire-rated armored trays sealed with certified intumescent fire-stopping.",
            ],
        ),
        (
            "NOVATION, CORPORATE SPIN-OFF, STEP-IN & INTERPRETATION PRECEDENCE",
            [
                f"22.1 Permitted Group Reorganizations: Statutory merger, spin-off, or solvent internal novation among regulated Northstar Financial Group entities transfers {lease_num} automatically upon 15 Business Days' notice.",
                f"22.2 Order of Precedence: Should ambiguity arise between Clauses 1-22 and Schedules 1-13, Schedule 12 Special Covenants prevail first, followed by Schedule 1 Financial Terms, then Clauses 1-22.",
                f"22.3 Joint & Several Liability Exclusion: Only the named Tenant entity ({tenant}) carries contractual liability under {lease_num} except where an explicit Parent Guarantee Deed is executed.",
            ],
        ),
    ])

    for extra_idx, (sec_title, paras) in enumerate(extra_articles, start=len(article_sections) + 2):
        blocks.append(("H1", f"SECTION {extra_idx}. {sec_title}"))
        for p in paras:
            blocks.append(("BODY", p))

    # Dense Schedule 1: Year-by-Year Rent & Outgoings Projection Table
    blocks.append(("H1", f"SCHEDULE 1 - MULTI-YEAR FINANCIAL CASHFLOW SCHEDULE ({lease_num})"))
    blocks.append(("BODY", f"Projected annual Base Rent, estimated {outgoings_share:.2f}% Building Outgoings, parking/power charges, and cumulative security benchmarks across the {term_years}-year initial Term and {renew_yrs}-year first Renewal Option:"))
    cur_m = float(monthly_rent)
    cur_out = float(outgoings_pa)
    for yr in range(1, term_years + renew_yrs + 1):
        phase = "INITIAL TERM" if yr <= term_years else "RENEWAL OPT"
        ann = int(round(cur_m * 12))
        out_yr = int(round(cur_out))
        tot_yr = ann + out_yr
        blocks.append(("ROW", f"Year {yr:02d} [{phase}] | Monthly: {curr} {int(round(cur_m)):>10,} | Annual Base: {curr} {ann:>12,} | Outgoings: {curr} {out_yr:>10,} | Total: {curr} {tot_yr:>12,}"))
        cur_m *= (1.0 + esc_pct / 100.0)
        cur_out *= 1.03

    # Dense Schedule 2: Room-by-Room / Zone-by-Zone Floor Space Matrix
    blocks.append(("H1", f"SCHEDULE 2 - ZONE-BY-ZONE SPACE & WORKSTATION ALLOCATION ({suite_id})"))
    blocks.append(("BODY", f"Detailed interior spatial breakdown covering all {nla_sqm:,} sqm Net Lettable Area and {total_desks} physical workstations across {premises_str}:"))
    zone_count = 10 + (index % 3)
    rem_sqm = nla_sqm
    rem_desks = total_desks
    for z_i in range(zone_count):
        z_name = ZONE_NAMES[(z_i + index) % len(ZONE_NAMES)]
        if z_i == zone_count - 1:
            z_sqm = max(25, rem_sqm)
            z_dsk = max(0, rem_desks)
        else:
            z_sqm = max(30, int(nla_sqm / zone_count + rng.randint(-20, 25)))
            rem_sqm -= z_sqm
            z_dsk = max(0, min(rem_desks, int(total_desks / zone_count + rng.randint(-3, 5))))
            rem_desks -= z_dsk
        z_power = max(5, int(round(kw_power * (z_sqm / max(1, nla_sqm)))))
        target_util = rng.randint(52, 88)
        blocks.append(("ROW", f"Zone {z_i + 1:02d}: {z_name} | Area: {z_sqm:,} sqm | Desks: {z_dsk} | Power: {z_power} kW | Target Util: {target_util}%"))

    # Dense Schedule 3: Itemized Annual Outgoings Schedule
    blocks.append(("H1", f"SCHEDULE 3 - ITEMIZED ANNUAL BUILDING OUTGOINGS BUDGET ({bldg})"))
    blocks.append(("BODY", f"Granular annual cost allocation supporting {tenant}'s {outgoings_share:.2f}% Building Share ({curr} {outgoings_pa:,}/yr total Tenant obligation):"))
    for o_i, (o_name, o_wt) in enumerate(OUTGOING_ITEMS, start=1):
        share_amt = int(round(outgoings_pa * o_wt))
        bldg_tot = int(round(share_amt / (outgoings_share / 100.0)))
        blocks.append(("ROW", f"Item {o_i:02d}: {o_name} | Whole Building: {curr} {bldg_tot:,}/yr | Tenant Share ({outgoings_share:.2f}%): {curr} {share_amt:,}/yr"))

    # Dense Schedule 4: Make-Good Cost Cap Breakdown + Technical SLAs
    blocks.append(("H1", f"SCHEDULE 4 - MAKE-GOOD TRADE BREAKDOWN & TECHNICAL SLA MATRIX ({lease_num})"))
    blocks.append(("BODY", f"Itemized trade breakdown substantiating the optional {curr} {make_good_amt:,}.00 Cash Make-Good Settlement under Clause 12.2:"))
    for m_i, (m_name, m_wt) in enumerate(MAKE_GOOD_TRADES, start=1):
        t_amt = int(round(make_good_amt * m_wt))
        blocks.append(("ROW", f"Trade {m_i:02d}: {m_name} | Estimated Allowance: {curr} {t_amt:,}.00 | Certifier Standard: BS/AS Compliant"))

    blocks.append(("H1", "SCHEDULE 5 - SERVICE LEVEL PENALTY TIERS, TELEMETRY & ESG TARGETS"))
    sla_rows = [
        ("P1 Critical Power / Life-Safety Outage", "< 15 mins response | < 2 hrs restore", "200% daily Base Rent credit per 24h breach"),
        ("P1 Base HVAC Thermal Drift (> +/- 3C)", "< 30 mins response | < 4 hrs restore", "100% daily Base Rent credit per affected day"),
        ("P2 Passenger Lift Availability (< 98%)", "< 60 mins response | < 8 hrs restore", "50% daily Outgoings rebate for affected week"),
        ("P2 Occupancy Sensor PoE Gateway Uptime", "< 2 hrs response | < 24 hrs restore", "99.5% monthly telemetry SLA tracking"),
        ("P3 Common-Area Cleaning & End-of-Trip", "< 4 hrs response | Same-day remedy", "Quarterly service review deduction 5%"),
        ("ESG Energy & Water Sub-Meter Feed", "15-min interval automated export", f"Target: {arch['rating_scheme']}"),
    ]
    for tier, target, remedy in sla_rows:
        blocks.append(("ROW", f"{tier} | SLA: {target} | Remedy: {remedy}"))

    # Dense Schedule 6: Quarterly Compliance, Governance & Special Conditions Log (tuned so total pages == target_pages and last page >= 75% full!)
    blocks.append(("H1", f"SCHEDULE 6 - SPECIAL COVENANTS, GOVERNANCE REGISTER & EXECUTION ({lease_num})"))
    specials = [
        f"SC-01 Governance & Row Access Classification: {lease_num} is tagged under {arch['code']} portfolio tier; financial schedules carry confidential commercial pricing.",
        f"SC-02 Keyholder & Emergency Escalation: Primary facility desk in {city_slug} maintains 24/7 response contacts for both {landlord} and {tenant}.",
        f"SC-03 Sustainability Retrofit Cooperation: Both parties share capital payback schedules on LED dimming, smart heat-recovery wheels, and solar PPAs.",
        f"SC-04 Pandemic / Air-Quality Hygiene Protocol: MERV-14 filtration plus bi-annual duct microbial swabs included inside Schedule 3 Outgoings.",
        f"SC-05 Acoustic & Ergonomic Workplace Audit: Independent noise-floor verification (< 42 dBA open plan) completed prior to {fmt_start}.",
        f"SC-06 Contiguous Expansion & Swing Space: Up to {int(nla_sqm * 0.15):,} sqm temporary project swing desks available within {bldg} at capped rate.",
        f"SC-07 Dispute Expert Panel: Pre-agreed chartered valuer firms appointed in {city_slug} for fast-track 21-day market rent or NLA determinations.",
        f"SC-08 Insurance Waiver & Subrogation: Property insurers waive subrogation rights against {tenant} employees and authorized contractors.",
    ]
    for sp in specials:
        blocks.append(("BODY", sp))

    # Add rich Building Rules, Technical MEP Specifications, Real-Term Quarterly Milestones & Compliance Register
    blocks.append(("H1", f"SCHEDULE 7 - BUILDING RULES, OPERATIONS & TENANT CODE OF CONDUCT ({bldg})"))
    building_rules = [
        f"R-01 Core Building Hours: Main foyer and destination lifts in {bldg} operate publicly 07:00-19:00 Monday to Friday; encrypted card access governs 24/7 entry for {tenant} personnel.",
        f"R-02 Loading Dock & Freight Lift Logistics: Bulk furniture, server racks, and fit-out palettes > 150 kg must book a 45-minute loading bay window via the concierge desk 24 hours ahead.",
        f"R-03 After-Hours Conditioned Air: Extended HVAC operation outside core hours for {floor_label} can be triggered via tenant portal zones at sub-metered condenser tariff.",
        f"R-04 Acoustic & Vibration Discipline: Core drilling, floor grinding, and percussive hammer work inside {suite_id} may only run 19:30-06:30 on weekdays or weekends with 72h building notice.",
        f"R-05 Fire Egress & Warden Compliance: Tenant appoints certified floor fire wardens per 25 occupants across {total_desks} stations and participates in bi-annual evacuation drills.",
        f"R-06 Waste Segregation & Circular Recycling: Organic compostables, paper/cardboard, co-mingled glass/plastics, and e-waste must be sorted into color-coded risers prior to concierge collection.",
        f"R-07 End-of-Trip & Bicycle Etiquette: Bicycles and e-scooters enter strictly via Basement Ramp B1 to secure lockers; lithium battery charging is restricted to UL-certified fire-rated cabinets.",
        f"R-08 Pantry Grease Traps & Odours: Internal kitchenettes serving {floor_label} must pass quarterly grease-trap enzymatic dosing and maintain negative exhaust pressure relative to open-plan workzones.",
        f"R-09 Signage & Window Presentation: Blinds, films, and reception logos visible from the street or atrium must conform to {bldg}'s base-building architectural palette approved by {landlord}.",
        f"R-10 Contractor Insurance & Induction: Every maintenance vendor entering {premises_str} completes online WHS induction and provides current {curr} {insurance_limit:,},000,000 public liability proof.",
        f"R-11 Hazardous Substances & Lab Prohibition: Pressurized cylinders, volatile solvents > 5 L, and unapproved heating coils are banned throughout {suite_id}.",
        f"R-12 Common Area Obstructions: Corridors, lift lobbies, and shared fire stairs must remain 100% clear of storage boxes, coat racks, or courier trollies at all times.",
    ]
    for rule_txt in building_rules:
        blocks.append(("BODY", rule_txt))

    blocks.append(("H1", f"SCHEDULE 8 - BASE-BUILDING MEP, STRUCTURAL & DIGITAL INFRASTRUCTURE SPECS ({suite_id})"))
    mep_specs = [
        f"M-01 Structural Floor Slab Capacity: Typical office zones on {floor_label} carry 3.0 kPa live load plus 1.0 kPa partition allowance; heavy high-density comms bays carry 7.5 kPa.",
        f"M-02 Ceiling Clearances & Acoustic Envelope: Finished floor-to-soffit ceiling height measures 2,850 mm across open zones; slab-to-slab height measures 3,850 mm with NC-35 acoustic rating.",
        f"M-03 Electrical Riser Allocation: Dedicated {kw_power} kW three-phase power feed with dual automatic transfer switch (ATS) capacity, surge arrestors, and 15-minute interval smart sub-metering.",
        f"M-04 Essential Backup Generation: {bldg} diesel standby plant restores life-safety lighting, fire pumps, security turnstiles, and designated Tenant comms rack feeds within 12 seconds.",
        f"M-05 HVAC Thermal & Fresh-Air Spec: Variable Air Volume (VAV) chilled-water boxes maintain 22.0 C (+/- 1.5 C) and 45-55% relative humidity at design density of 1 person per 10 sqm ({nla_sqm:,} sqm NLA).",
        f"M-06 Potable Water & Hydraulic Risers: Dual-fed pressurized domestic cold water plus tempered hot water loops serving Tenant pantries and executive showers on {floor_label}.",
        f"M-07 Vertical Transportation Performance: {rng.randint(6, 14)} high-speed destination-dispatch passenger lifts (6.0 m/s) plus dedicated 2,500 kg goods lift serving loading dock to {floor_label}.",
        f"M-08 Diverse Optical Fibre Entry: Physically separated north and south telecommunications lead-in ducts terminating inside {suite_id} MDF room with locked steel mesh security.",
        f"M-09 Fire Detection & Suppression: Concealed pendent wet-pipe sprinkler grid (AS2118 / NFPA 13 compliant), addressable optical smoke detectors, and early-warning intercommunication speakers.",
        f"M-10 Smart Lighting Control: DALI-2 addressable LED luminaire grid calibrated to 400 lux at desk plane with passive-infrared occupancy dimming and perimeter daylight harvesting.",
        f"M-11 Building Management System (BMS) API: Read-only BACnet/MQTT telemetry stream delivering energy kWh, chilled-water flow, and indoor CO2 ppm to {tenant} sustainability analytics.",
    ]
    for spec_txt in mep_specs:
        blocks.append(("BODY", spec_txt))

    # Schedule 9: Capital Fit-Out Bill of Works & Room Engineering Specs
    blocks.append(("H1", f"SCHEDULE 9 - TENANT CAPITAL FIT-OUT BILL OF WORKS & ROOM SPECS ({suite_id})"))
    blocks.append(("BODY", f"Detailed capital works schedule aligned with the {curr} {fitout_grant:,} Landlord fit-out contribution across {nla_sqm:,} sqm on {floor_label}:"))
    fitout_items = [
        ("FO-01 Partitioning & Glazing", f"Double-glazed acoustic suite fronts (STC 48-52) around executive boardrooms & compliance war room on {floor_label}"),
        ("FO-02 Raised Access Flooring & Grommets", f"Heavy-duty 600x600mm modular steel-encapsulated panels across comms wing with floor boxes per 4 desks ({total_desks} seats)"),
        ("FO-03 Ceiling Baffles & Acoustic Spray", f"Open-plan mineral fibre tiles plus suspended PET felt baffles achieving <= 0.45s RT60 reverberation time"),
        ("FO-04 Electrical Distribution & Sub-Metering", f"Dedicated DB boards with Type-A RCDs, dual A+B UPS busbars to MDF racks ({kw_power} kW rated), and smart kWh meters"),
        ("FO-05 Structured Cabling & Wi-Fi 6E Mesh", f"Dual Cat6A drops per desk ({total_desks * 2} ports), OM4 multimode fibre backbone, and high-density ceiling access points"),
        ("FO-06 HVAC Secondary Zoning & CRAC Units", f"Dedicated 24/7 chilled-water split units inside MDF comms room with N+1 failover and drip-tray leak alarms"),
        ("FO-07 Lighting & DALI-2 Daylight Sensors", f"Linear architectural LED pendants over agile zones paired with circadian dimming in focus library"),
        ("FO-08 Security Turnstiles & Door Hardware", f"OSDP v2 encrypted card readers on all perimeter doors, panic egress bars, and glass break detectors"),
        ("FO-09 Pantry Plumbing, Boiling/Chilled Taps & Joinery", f"Commercial Zip hydro-taps, under-bench dishwashers, stone island benches, and waterproof membrane bunding"),
        ("FO-10 Audio-Visual & Telepresence Integration", f"Dual 85-inch 4K displays, beamforming ceiling microphones, and room-booking touchpanels outside 6 meeting suites"),
        ("FO-11 Workstation Furniture & Ergonomics", f"Electric sit-stand desks ({bookable_desks} bookable + {total_desks - bookable_desks} dedicated), task chairs, and dual monitor arms"),
        ("FO-12 Branding, Environmental Graphics & Wayfinding", f"Illuminated {suite_id} reception logo wall, acoustic corridor wayfinding, and statutory braille exit signage"),
    ]
    for fo_code, fo_desc in fitout_items:
        blocks.append(("ROW", f"{fo_code}: {fo_desc}"))

    # Schedule 10: Compact Annual Lease Compliance & ESG Summary (1 row per lease year only!)
    blocks.append(("H1", f"SCHEDULE 10 - ANNUAL COMPLIANCE, ESG & OUTGOINGS CALENDAR ({fmt_start} TO {fmt_exp})"))
    blocks.append(("BODY", f"Concise {term_years}-year annual governance checkpoints within the Term (replacing granular quarterly logs with yearly executive sign-offs):"))
    for yr_idx in range(1, term_years + 1):
        yr_start = date(start_date.year + yr_idx - 1, start_date.month, min(28, start_date.day))
        yr_end = min(expiry_date, date(yr_start.year + 1, yr_start.month, min(28, yr_start.day)) - timedelta(days=1))
        est_util = round(rng.uniform(54.0, 86.0), 1)
        obs_d = min(bookable_desks, max(10, int(round(bookable_desks * est_util / 100.0))))
        blocks.append((
            "ROW",
            f"Lease Year {yr_idx:02d} ({yr_start.isoformat()}..{yr_end.isoformat()}) | Projected Util: {est_util}% ({obs_d}/{bookable_desks} desks) | "
            f"Annual Actions: Outgoings Audit ({outgoings_share:.2f}%), {arch['rating_scheme']} Filing, Bank Guarantee ({curr} {bg_amt:,}) & Insurance ({curr} {insurance_limit}M) Review"
        ))

    # Schedule 11: Insurance Endorsements, Resilience & Asset Safety Register
    blocks.append(("H1", f"SCHEDULE 11 - INSURANCE ENDORSEMENTS, RESILIENCE & PLANT REGISTER ({bldg})"))
    blocks.append(("BODY", f"Mandatory policy endorsements and base-building life-safety equipment schedule maintained by {landlord} and {tenant} throughout {lease_num}:"))
    asset_rows = [
        ("INS-01 Public Liability Endorsement", f"Minimum {curr} {insurance_limit:,},000,000 per occurrence naming {landlord} as interested party with cross-liability clause"),
        ("INS-02 Industrial Special Risks (ISR)", f"Full replacement reinstatement of {bldg} core structure plus 24 months' loss-of-rent ({curr} {annual_rent * 2:,})"),
        ("INS-03 Tenant Fit-Out & Plate Glass", f"All-risks cover over {curr} {fitout_grant:,} interior improvements, workstation IT assets, and internal glazing"),
        ("INS-04 Workers Compensation & Contractor Cover", f"Statutory employer liability across all {city_slug} staff plus {curr} {insurance_limit:,}M third-party contractor cover"),
        ("RES-01 Seismic & Wind Load Certification", f"Structural frame engineered to {country} Importance Level 3 seismic and cyclonic wind-tunnel tolerances"),
        ("RES-02 Flood & Basement Sump Protection", f"Dual submersible storm pumps on Basement B2 protecting {parking_bays} bays and main HV switchroom"),
        ("RES-03 Essential Chiller & Cooling Redundancy", f"N+1 magnetic-bearing centrifugal chillers serving {floor_label} with automated bypass loop"),
        ("RES-04 Fire Detection & Smoke Exhaust", f"Zone-pressurized fire stairs, automatic damper interlocks, and 24/7 brigade direct-alarm monitoring"),
        ("RES-05 Vertical Lift Maintenance Matrix", f"Bi-weekly preventative inspections, rope tension telemetry, and emergency intercom battery backup"),
        ("RES-06 Potable Water Legionella Protocol", f"Quarterly cooling-tower biocide dosing and potable water microbiological testing certificates"),
        ("RES-07 Acoustic & Air Quality Certification", f"Annual NATA/ISO-accredited verification of <= 850 ppm CO2 and >= 12 L/s/person outdoor air supply"),
        ("RES-08 Asbestos & Hazmat Clearance", f"Zero-asbestos register maintained in {bldg} concierge lobby and updated after every base-building work"),
    ]
    for a_code, a_desc in asset_rows:
        blocks.append(("ROW", f"{a_code}: {a_desc}"))

    # Schedule 12: Comprehensive Legal Definitions & Cross-Reference Glossary (tailored per lease!)
    blocks.append(("H1", f"SCHEDULE 12 - COMPREHENSIVE COMMERCIAL & LEGAL GLOSSARY ({lease_num})"))
    blocks.append(("BODY", f"Extended defined terms governing construction of Clauses 1 to 22 and Schedules 1 to 13 of {lease_num}:"))
    glossary_terms = [
        ("Abatement Event", f"Any casualty, base-building plant outage > 4 Business Days, or access denial rendering {premises_str} untenantable."),
        ("Affiliate Carve-Out", f"Any wholly owned subsidiary, parent entity, or joint venture of Northstar Financial Group occupying part of {suite_id}."),
        ("Amortized Incentive", f"Straight-line unamortized portion of {curr} {fitout_grant:,} fit-out allowance over {term_years * 12} months."),
        ("Annual Base Rent", f"{curr} {annual_rent:,}.00 initially, adjusted annually under {rev_kind} escalation ({esc_pct:.2f}% baseline)."),
        ("Bank Guarantee", f"Unconditional Tier-1 bank instrument for {curr} {bg_amt:,} ({bg_months} months' rent) held under Clause 5."),
        ("Break Date", f"Early termination date selected by {tenant} after Month {break_month} upon {break_notice_days} days' prior written notice."),
        ("Building Share", f"{outgoings_share:.2f}% proportion applied to verified {bldg} annual operating outgoings ({curr} {outgoings_pa:,} est.)."),
        ("Business Day", f"Any weekday other than public or bank holidays observed in {city_slug}, {country}."),
        ("Cash Make-Good Cap", f"Optional {curr} {make_good_amt:,}.00 fixed lump-sum election under Clause 12.2 discharging reinstatement."),
        ("Condition Report", f"Time-stamped photographic baseline signed by both parties on handover ({fmt_start})."),
        ("Default Cure Period", f"{cure_money} days for monetary arrears and {cure_non_money} days for non-monetary breaches after written notice."),
        ("Effective Market Rent", f"Open-market rent in {city_slug} for comparable {arch['code']} premises taking account of prevailing incentives."),
        ("Environmental Rating", f"Joint operational target under {arch['rating_scheme']} tracked via 15-minute utility sub-meters."),
        ("Force Majeure", f"Unforeseeable catastrophic event in {country} preventing physical access or utility delivery beyond party control."),
        ("Holding Over Rate", f"105% of trailing monthly rent ({curr} {int(monthly_rent * 1.05):,}/mo) during authorized post-expiry occupation."),
        ("Landlord Entity", f"{landlord}, registered freehold owner/manager of {bldg} at {street}."),
        ("Net Lettable Area (NLA)", f"{nla_sqm:,} square metres measured inside permanent perimeter walls under {country} property standards."),
        ("Outgoings Statement", f"CPA-audited annual operating expense reconciliation delivered within 90 days of financial year-end."),
        ("Permitted Use", f"{arch['use_focus']} operated by {tenant} consistent with Grade-A zoning in {city_slug}."),
        ("Privacy Protocol", f"Compliance with {priv_statute}, strictly isolating raw badge PERSON_REF identifiers from analytical tables."),
        ("Renewal Window", f"{renew_notice_min} to {renew_notice_max} months before {fmt_exp} to exercise {renew_opts} x {renew_yrs}-year option(s)."),
        ("Right of First Offer", f"15-Business-Day priority right to lease contiguous vacant suites on adjacent levels of {bldg}."),
        ("Structural Works", f"Alterations penetrating concrete slabs, modifying facade curtain walls, or re-routing wet-stack risers."),
        ("Tenant Entity", f"{tenant}, authorized corporate lessee under property reference {prop_code}."),
    ]
    for g_term, g_def in glossary_terms:
        blocks.append(("ROW", f'"{g_term}": {g_def}'))

    # Schedule 13: Governance Contacts, Special Covenants & Regional Statutory Addendum (dynamically sized cleanly to hit target_pages 20..25 with full final page)
    blocks.append(("H1", f"SCHEDULE 13 - SPECIAL COVENANTS, CONTACTS & STATUTORY ADDENDUM ({lease_num})"))
    specials = [
        f"SC-01 Governance & Classification: {lease_num} is classified under {arch['code']} ({gross_or_net}); financial clauses govern rent-per-desk reporting.",
        f"SC-02 Primary Asset Contacts: Landlord Desk ({landlord} | Ref {lease_num}-LL) and Tenant Workplace Lead ({tenant} | Ref {lease_num}-TN).",
        f"SC-03 Legal & Audit Escalation: {counsel} ({city_slug}, {country}) | Outgoings audit contact: {bldg} Trust Accountant.",
        f"SC-04 Emergency Watch & P1 SLA: {bldg} 24/7 Control Room responds within < 15 minutes to power, HVAC, or security alerts.",
        f"SC-05 Acoustic & Ergonomic Verification: Open-plan noise floor <= 42 dBA and 400 lux desk lighting verified before {fmt_start}.",
        f"SC-06 Swing & Expansion Allocation: Up to {int(nla_sqm * 0.15):,} sqm contiguous temporary swing desks available inside {bldg}.",
        f"SC-07 Sustainability & Solar Allocation: Parties share payback schedules on LED dimming, heat-recovery wheels, and green PPAs.",
        f"SC-08 Subrogation & Cross-Waiver: Property insurers waive subrogation rights against {tenant} personnel and approved vendors.",
    ]
    for sp in specials:
        blocks.append(("BODY", sp))

    # Schedule 14: Landlord Capital Works & Handover Commissioning Sign-Offs
    blocks.append(("H1", f"SCHEDULE 14 - LANDLORD HANDOVER COMMISSIONING & BASE-BUILDING CERTIFICATES ({bldg})"))
    blocks.append(("BODY", f"Mandatory pre-occupation engineering sign-offs delivered by {landlord} prior to {fmt_start} across {suite_id} ({nla_sqm:,} sqm):"))
    handover_certs = [
        ("HC-01 Architectural Completion", f"Certified floorplate accuracy (+/- 1.25% tolerance) across {nla_sqm:,} sqm NLA and fire egress travel distances verified."),
        ("HC-02 Structural Slab Load Sign-Off", f"3.0 kPa general office slab capacity plus 7.5 kPa comms room reinforcement certified by licensed structural engineer."),
        ("HC-03 Mechanical VAV Balancing", f"Air-flow balancing certificates confirming 22.0 C (+/- 1.5 C) across all perimeter and interior zones on {floor_label}."),
        ("HC-04 Chiller & Condenser Standby", f"Dual chilled-water riser isolation valves commissioned to support 24/7 supplementary MDF cooling without downtime."),
        ("HC-05 High-Voltage & ATS Transfer", f"Main switchboard thermographic report and {kw_power} kW ATS changeover verified under full simulated outage."),
        ("HC-06 Smart Interval Metering", f"MID/NMI-compliant 15-minute electrical kWh and chilled-water thermal BTU sub-meters mapped cleanly to {suite_id}."),
        ("HC-07 Vertical Lift Commissioning", f"Passenger lift destination-dispatch calibration verifying <= 28-second peak-hour wait time to {floor_label}."),
        ("HC-08 Fire Sprinkler & EWIS Audit", f"Wet-pipe sprinkler hydrostatic test, optical smoke detector loop test, and PA evacuation decibel survey passed."),
        ("HC-09 Hydraulic & Grease-Trap Sign-Off", f"Dual potable water risers, RPZ backflow valves, and pantry drainage pressure tests certified leak-free."),
        ("HC-10 Facade Weatherproofing & Glazing", f"Curtain-wall acoustic seal inspection and UV solar-control tint transmittance verification across perimeter windows."),
        ("HC-11 Telecommunications Lead-In Ducts", f"Two physically separated underground street fibre pathways tested clear with draw-ropes to {suite_id} MDF."),
        ("HC-12 Accessibility & Universal Design", f"Step-free entry thresholds, tactile braille signage, and accessible sanitary facilities certified to {country} statutory standards."),
        ("HC-13 Acoustic Privacy Verification", f"Field sound-insulation test across inter-tenancy slab-to-slab walls achieving minimum STC 50 rating."),
        ("HC-14 Environmental & Hazmat Clearance", f"Zero-asbestos, zero-lead-paint, and low-VOC indoor air baseline laboratory certificate dated prior to {fmt_start}."),
    ]
    for hc_code, hc_txt in handover_certs:
        blocks.append(("ROW", f"{hc_code}: {hc_txt}"))

    # Schedule 15: Detailed Make-Good Reinstatement Specification (Element by Element)
    blocks.append(("H1", f"SCHEDULE 15 - ELEMENT-BY-ELEMENT MAKE-GOOD REINSTATEMENT PROTOCOL ({lease_num})"))
    blocks.append(("BODY", f"Detailed technical handover scope governing physical reinstatement unless {tenant} elects the {curr} {make_good_amt:,}.00 Cash Make-Good Cap under Clause 12.2:"))
    mg_elements = [
        ("MG-01 Concrete Floor Slab", f"Remove all carpet tiles, vinyl planking, and tack strips; diamond-grind adhesive residue across {nla_sqm:,} sqm to smooth broom finish."),
        ("MG-02 Perimeter Sill & Columns", f"Strip non-standard cladding, repair screw penetrations, and repaint perimeter columns in {bldg} base-building neutral eggshell."),
        ("MG-03 Suspended Ceiling Grid", f"Replace damaged or cut mineral fibre acoustic tiles on {floor_label} with OEM matching batches and re-level suspension hangers."),
        ("MG-04 LED Lighting Luminaires", f"Reinstate base-building open-plan DALI-2 lighting layout at 400 lux uniform spacing; test emergency exit battery packs."),
        ("MG-05 HVAC Supply & Return Diffusers", f"Re-connect flexible ductwork to open-plan ceiling grid positions and deliver updated NATA-calibrated air-balance sheet."),
        ("MG-06 Partition Walls & Glazing", f"Demolish non-structural drywalls, acoustic booths, and glass meeting fronts except items Landlord elects in writing to retain."),
        ("MG-07 Structured IT & Power Cabling", f"De-terminate and pull out redundant Tenant Cat6A floor cables, patch panels, and workstation power umbilicals back to DB."),
        ("MG-08 Kitchenettes & Wet Plumbing", f"Cap hot/cold potable pipes and waste vents below slab/riser collar; strip joinery and restore commercial floor waterproofing."),
        ("MG-09 Fire Sprinklers & Detectors", f"Re-adjust pendent heads and smoke detectors from cellular office spacing back to uniform open-plan hazard spacing."),
        ("MG-10 Security Readers & Turnstiles", f"Remove proprietary Tenant door readers cleanly, patch frame apertures, and return base-building master cylinders."),
        ("MG-11 Reception & Exterior Signage", f"Dismantle illuminated {tenant} branding panels in lift lobby/street fascia and polish underlying stone or anodized aluminium."),
        ("MG-12 Waste Audit & Certifier Sign-Off", f"Provide landfill diversion dockets (>= 75% recycled material) and obtain independent quantity surveyor Completion Certificate."),
    ]
    for mg_c, mg_t in mg_elements:
        blocks.append(("ROW", f"{mg_c}: {mg_t}"))

    # Schedule 16: Workplace Privacy, Telemetry & Governance Charter
    blocks.append(("H1", f"SCHEDULE 16 - WORKPLACE TELEMETRY, IOT SECURITY & PRIVACY CHARTER ({lease_num})"))
    blocks.append(("BODY", f"Operational safeguards governing {total_desks} desk sensors, badge readers, and analytical reporting inside {suite_id} under {priv_statute}:"))
    priv_rules = [
        f"P-01 Data Minimisation Mandate: Under-desk passive-infrared sensors record strictly binary occupied/vacant state plus UTC timestamp without cameras or audio.",
        f"P-02 Employee Identifier Isolation (PERSON_REF): Raw badge swipe identifiers remain locked inside RAW ingestion tables and are stripped prior to CURATED occupancy aggregation.",
        f"P-03 Aggregation Grain Threshold: Executive utilisation views aggregate strictly at hourly and daily floor level ({bookable_desks} bookable capacity) preventing individual tracking.",
        f"P-04 Role-Based Access Governance: Financial terms and clause chunks under {lease_num} are enforced through caller Row Access Policies and Dynamic Data Masking.",
        f"P-05 VLAN & Firewall Segmentation: Tenant sensor gateways communicate solely over encrypted TLS 1.3 tunnels isolated from {bldg} elevator and chiller PLCs.",
        f"P-06 Retention & Purge Schedule: Raw sensor telemetry purges or archives automatically after statutory corporate retention cycles; historical lease rent snapshots keep audit SCD2 windows.",
        f"P-07 Regulatory Audit Cooperation: Upon written inquiry under {priv_statute}, both Landlord and Tenant supply sensor hardware specifications within 5 Business Days.",
        f"P-08 Employee Transparency Notice: Visible workplace signage near {floor_label} lifts informs occupants that sensors optimize air-conditioning and desk availability only.",
    ]
    for pr_txt in priv_rules:
        blocks.append(("BODY", pr_txt))

    # Schedule 17: Portfolio Utilisation & Financial Sensitivity Matrix (directly relevant to SV_WORKPLACE analytics!)
    blocks.append(("H1", f"SCHEDULE 17 - RENT-PER-DESK & UTILISATION SENSITIVITY MATRIX ({lease_num})"))
    blocks.append(("BODY", f"Analytical reference table modeling effective monthly cost per occupied desk against {curr} {monthly_rent:,}/mo Base Rent across {bookable_desks} bookable seats:"))
    for util_band in [25, 35, 45, 55, 65, 75, 85, 95]:
        occ_cnt = max(1, int(round(bookable_desks * util_band / 100.0)))
        cost_bookable = round(monthly_rent / max(1, bookable_desks), 2)
        cost_occ = round(monthly_rent / occ_cnt, 2)
        tot_incl_out = monthly_rent + int(round(outgoings_pa / 12.0))
        cost_incl_occ = round(tot_incl_out / occ_cnt, 2)
        blocks.append((
            "ROW",
            f"Scenario {util_band:02d}% Util ({occ_cnt:03d}/{bookable_desks} desks) | Base/Bookable: {curr} {cost_bookable:>9,.2f} | "
            f"Base/Occupied: {curr} {cost_occ:>10,.2f} | All-In Rent+Outgoings/Occupied: {curr} {cost_incl_occ:>10,.2f}"
        ))

    # Schedule 18: Equipment Warranty & Defect Liability Periods
    blocks.append(("H1", f"SCHEDULE 18 - LANDLORD DEFECT LIABILITY & EQUIPMENT WARRANTIES ({bldg})"))
    blocks.append(("BODY", f"Minimum OEM warranty coverage and defect rectification windows maintained across {bldg} systems serving {suite_id} from {fmt_start}:"))
    warranties = [
        ("WR-01 Base Structural Frame & Slab", "10 Years statutory structural warranty", "7 days emergency make-safe / 30 days permanent repair"),
        ("WR-02 Curtain Wall & Roof Waterproofing", "10 Years weather-tightness warranty", "24 hours leak containment / 14 days seal replacement"),
        ("WR-03 Central HVAC Chillers & AHUs", "5 Years compressor & heat-exchanger warranty", "4 hours P1 fault response / N+1 bypass active"),
        ("WR-04 VAV Terminal Boxes & BMS Sensors", "3 Years actuator & calibration warranty", "24 hours zone damper recalibration"),
        ("WR-05 Passenger Lift Drive & Controllers", "5 Years traction motor & safety gear warranty", "60 minutes entrapment release / 8 hours part swap"),
        ("WR-06 Standby Diesel Generator & ATS", "5 Years prime-mover & alternator warranty", "15 minutes emergency startup override"),
        ("WR-07 Fire Sprinkler & Detection Panels", "5 Years addressable loop & valve warranty", "Immediate fire-watch standby + 12 hours repair"),
        ("WR-08 Sub-Meters & Smart Lighting DALI-2", "3 Years revenue-grade meter & driver warranty", "48 hours telemetry swap + manual estimation credit"),
    ]
    for w_sys, w_term, w_sla in warranties:
        blocks.append(("ROW", f"{w_sys} | Warranty: {w_term} | Defect Rectification SLA: {w_sla}"))

    # Schedule 19: Escalation, Outgoings Audit & Valuation Dispute Arbitration Protocol
    blocks.append(("H1", f"SCHEDULE 19 - DISPUTE RESOLUTION, EXPERT VALUATION & AUDIT PROTOCOL ({lease_num})"))
    blocks.append(("BODY", f"Detailed procedural rules governing financial audits under Clause 4.4, rent reviews under Clause 3, and Make-Good sign-offs under Clause 12 in {city_slug}:"))
    dispute_steps = [
        f"DR-01 Notice of Objection: Either party triggers review by issuing a structured Variance Notice within 20 Business Days identifying contested line items and supporting calculations.",
        f"DR-02 Executive Good-Faith Meet: Designated CFO/Property Directors of {landlord} and {tenant} confer within 10 Business Days with full access to base general ledger receipts.",
        f"DR-03 Selection of Independent Expert: Failing bilateral settlement, the President of the {country} Chartered Surveyors / Property Institute nominates an independent valuer with >= 15 years' CBD experience.",
        f"DR-04 Valuation Submissions & Cross-Rebuttals: Both parties lodge concise written valuation briefs within 14 Business Days and cross-rebuttals within 7 Business Days thereafter.",
        f"DR-05 Unencumbered Market Rent Assumptions: The Expert values {premises_str} on a clean open-market vacant-possession basis assuming Landlord compliance with all Schedule 5 SLAs.",
        f"DR-06 Costs & Binding Determination: Expert fees divide 50/50 unless one side's position differs by > 12% from final award; the reasoned written determination is final and binding absent manifest error.",
        f"DR-07 Outgoings Refund Timeline: Any verified Outgoings overcharge identified during audit refunds within 14 Business Days via credit note against next {curr} {monthly_rent:,} rent cycle.",
        f"DR-08 Undisputed Payment Continuity: Pending expert award, {tenant} continues paying undisputed monthly Base Rent without incurring late-payment interest.",
    ]
    for d_step in dispute_steps:
        blocks.append(("BODY", d_step))

    # Schedule 20: Business Continuity, Disaster Recovery & Building Emergency Matrix
    blocks.append(("H1", f"SCHEDULE 20 - DISASTER RECOVERY, EMERGENCY ESCALATION & CONTINUITY MATRIX ({bldg})"))
    blocks.append(("BODY", f"Operational continuity guarantees protecting {tenant}'s critical operations ({arch['use_focus']}) at {street}, {city_slug}:"))
    bcp_items = [
        ("BCP-01 Dual Utility Grid Feed", f"Primary HV substation A + secondary independent substation B serving {bldg} with automated sub-second bus tie."),
        ("BCP-02 Fuel Reserve & Refill Contract", f"Minimum 72-hour continuous diesel generator autonomy at 80% building critical load with priority fuel-tanker SLA."),
        ("BCP-03 Secondary Ingress & Egress", f"24/7 alternative rear-lane security lobby & accessible lift bank activated automatically if main {street} frontage closes."),
        ("BCP-04 Flood & Storm Surge Defense", f"Perimeter basement flood barriers rated to 1-in-100-year storm event protecting electrical risers and {parking_bays} bays."),
        ("BCP-05 Fire-Pump & Tank Storage", f"Dual electric/diesel sprinkler booster pumps backed by 180,000-litre dedicated roof/basement fire reserve tanks."),
        ("BCP-06 Comms Diversity & Satellite Line", f"North/South street lead-in conduits plus rooftop Ku/Ka-band emergency satellite dish pathway for {suite_id} trading continuity."),
        ("BCP-07 Indoor Air Quality Filtration", f"Hospital-grade MERV-14 + activated carbon bushfire/smog filtration banks keeping indoor PM2.5 < 12 ug/m3."),
        ("BCP-08 Incident Command Liaison", f"{bldg} Chief Fire Warden provides real-time SMS/portal telemetry updates every 15 minutes during any civic or utility incident."),
    ]
    for b_code, b_desc in bcp_items:
        blocks.append(("ROW", f"{b_code}: {b_desc}"))

    # Rich jurisdiction & archetype addenda clauses to hit exact target_pages (20..25 pages, full final page, zero repeating filler!)
    addenda_clauses = [
        f"ADD-01 Local Statutory Compliance ({country}): This Agreement incorporates mandatory commercial tenancy disclosures, fire safety certificates, and disability access standards enforced in {city_slug}.",
        f"ADD-02 Rent Escrow & Dispute Holdback: While an Outgoings audit under Clause 4.4 or market valuation under Clause 9.2 is pending, undisputed Base Rent ({curr} {monthly_rent:,}/mo) remains payable and disputed variances settle upon award.",
        f"ADD-03 Smart Building Sensor Calibration: Both parties verify quarterly that PoE occupancy counters across {total_desks} stations operate within +/- 2% accuracy without retaining employee PII.",
        f"ADD-04 Backup Power Load Testing: {landlord} conducts scheduled monthly 30-minute off-peak diesel generator tests at 06:00 Sundays and annual full load-bank verification supporting {kw_power} kW Tenant demand.",
        f"ADD-05 End-of-Trip Locker & EV Allocation: Tenant staff receive priority wait-list allocation for EV slow/fast chargers in Basement B1 alongside dedicated helmet drying lockers.",
        f"ADD-06 Pandemic Force Majeure Rent Relief Formula: Where government lock-down orders cut permissible physical building occupancy below 25%, Base Rent abates proportionally to actual legally permitted capacity.",
        f"ADD-07 Green Fit-Out Material Passport: Timber joinery carries FSC certification, paints/adhesives meet <= 5 g/L VOC limits, and modular carpet tiles contain >= 60% recycled backing.",
        f"ADD-08 Cyber-Physical Access Audit: Tenant security team may audit badge turnstile access logs for {suite_id} doors on demand while Landlord retains anonymised lift dispatch counts.",
        f"ADD-09 Contiguous Expansion Pricing Lock: If ROFO expansion under Clause 9.3 executes within Year 1 or Year 2, initial expansion rent matches {lease_num}'s prevailing escalated {curr}/sqm rate.",
        f"ADD-10 Early Make-Good Election Discount: If {tenant} commits to the {curr} {make_good_amt:,} Cash Settlement >= 120 days prior to {fmt_exp}, Landlord grants a 5% early-settlement reduction.",
        f"ADD-11 Sub-Metering Accuracy Standard: Class-0.5S revenue-grade electrical sub-meters and ultrasonic thermal BTU meters on {floor_label} undergo calibration certification every 36 months.",
        f"ADD-12 Roof & Terrace Shared Event Protocol: Where {bldg} offers a communal podium terrace, {tenant} may reserve exclusive evening client events up to 6 times per Lease Year without venue hire surcharge.",
        f"ADD-13 Independent Expert Valuation Brief: Any valuer appointed in {city_slug} under Clause 9.2 must disregard Tenant's goodwill and Tenant-funded fit-out above standard Landlord allowance ({curr} {fitout_grant:,}).",
        f"ADD-14 Lender Quiet-Enjoyment Step-In Notice: Senior lender agrees to grant {tenant} 30 additional days to cure any technical Landlord default threatening head-title continuity.",
        f"ADD-15 Decommissioning & IT Waste Stewardship: At Lease Expiry ({fmt_exp}), all redundant network cabling and UPS batteries removed from {suite_id} must be certified recycled via accredited e-waste processors.",
        f"ADD-16 Multi-Currency Treasury Remittance: Where Group Treasury remits rent from offshore accounts, {tenant} covers intermediary SWIFT fees so {landlord} receives net {curr} {monthly_rent:,}.00.",
        f"ADD-17 Noise & Structural Acoustic Certification: Executive boardroom demising partitions undergo pre-occupation ASTM E90 field sound transmission verification targeting >= STC 50.",
        f"ADD-18 Disaster Recovery & Alternate Entry: In the event main {street} entrance closes for civic security, {landlord} keeps secondary rear street lobby manned with temporary Tenant concierge.",
        f"ADD-19 Annual Tenant Satisfaction & ESG Summit: Asset managers from {landlord} and {tenant} meet annually each {start_date.strftime('%B')} to review {arch['rating_scheme']} metrics and capital upgrades.",
        f"ADD-20 Electronic Document & Hash Archival: Signed PDF versions of {lease_num} are hashed (MD5/SHA-256) and cataloged inside WORKPLACE_DEV manifest storage for auditable clause retrieval.",
        f"ADD-21 Tax Withholding & Gross-Up Exemption: Both entities exchange valid tax residency certificates annually to avoid statutory cross-border rent withholding deductions.",
        f"ADD-22 Public Holiday Security Posture: Building turnstiles switch automatically to strict card-plus-PIN security during gazetted {country} public holidays.",
        f"ADD-23 Sprinkler Head Clearance & Partition Changes: Whenever {tenant} modifies meeting pods inside {suite_id}, Tenant fire engineer certifies unobstructed sprinkler coverage within 14 days.",
        f"ADD-24 Final Pre-Expiry Walk-Through Schedule: Joint Condition Inspection occurs 90 days and 14 days prior to {fmt_exp} to agree any final repair items transparently.",
        f"ADD-25 Archetype-Specific Operational Covenant ({arch['code']}): {landlord} warrants {bldg} zoning remains continuously approved for {arch['use_focus']} throughout the {term_years}-year Term.",
        f"ADD-26 Escalation Notice Verification Window: Tenant holds 30 Business Days following receipt of any {rev_kind} review calculation to raise mathematical objections.",
        f"ADD-27 Shared Lobby Concierge Protocols: All client guests arriving for {tenant} at {bldg} receive digital QR pre-registration passes valid exclusively for {floor_label} turnstiles.",
        f"ADD-28 Comms Riser Physical Key Control: Both MDF closet locks inside {suite_id} operate on restricted Tenant-only key cylinders with tamper contact alarms wired to security desk.",
        f"ADD-29 Sustainable Procurement & Cleaning Chemicals: Base-building janitorial contractors must use non-toxic biodegradable cleaning agents certified under {country} ecolabel guidelines.",
        f"ADD-30 Holding Over Guarantee Continuity: During any authorized month-to-month holding over at {curr} {int(monthly_rent * 1.05):,}/mo, existing insurance and indemnity rules continue unchanged.",
        f"ADD-31 Capital Expenditure Reserve Prohibition: Landlord may not charge general sinking-fund capital reserves into Schedule 3 Outgoings without documented energy-payback benefit.",
        f"ADD-32 Window Film & Glare Mitigation: Solar-control low-E glazing film may be installed on west-facing facades of {floor_label} at Tenant cost without Make-Good removal obligation.",
        f"ADD-33 Emergency Medical & Defibrillator Station: {bldg} concierge maintains automated external defibrillators (AEDs) at ground lobby and trained first-aid responders on duty during core hours.",
        f"ADD-34 Courier Room & Smart Parcel Lockers: Ground-floor mailroom accommodates automated chilled/ambient parcel lockers allocated proportionally to {outgoings_share:.2f}% Building Share.",
        f"ADD-35 Digital Twin & BIM As-Built Handover: Upon completing fit-out works under Schedule 9, {tenant} delivers updated Revit/CAD as-built drawings within 45 days.",
        f"ADD-36 Anti-Modern Slavery Supply Chain Warranty: Both {landlord} and {tenant} warrant adherence to ethical labour procurement standards across building cleaning and security vendors.",
        f"ADD-37 Sub-Tenant Direct Attornment Right: Upon approved sublease exceeding 40% of {suite_id}, Landlord offers a non-disturbance attornment deed on matching commercial rent.",
        f"ADD-38 Acoustic White-Noise Masking Support: Low-voltage plenum sound-masking emitters may be suspended above open-plan workstations ({bookable_desks} desks) subject to sprinkler clearance.",
        f"ADD-39 Water Efficiency & Leak Detection Sensors: Wireless moisture-detection probes sit beneath every pantry sink and CRAC drip tray on {floor_label} wired to 24/7 BMS alerts.",
        f"ADD-40 End-of-Term Early Vacation Credit: If {tenant} delivers vacant Make-Good completion >= 15 days before {fmt_exp}, Landlord waives daily pro-rata Outgoings for unused handover days.",
        f"ADD-41 Chilled Water Sub-Cooling Guarantee: Supplementary MDF AC loops maintain inlet condenser water <= 29.0 C year-round across peak summer ambient peaks in {city_slug}.",
        f"ADD-42 Acoustic Door Sweep & Drop-Seal Maintenance: Landlord services inter-tenancy fire and acoustic door drop-seals annually to preserve STC 50 sound isolation.",
        f"ADD-43 Rooftop Photovoltaic Credit Allocation: Net renewable electricity generated by {bldg} rooftop arrays credits Tenant's Schedule 3 common-area electricity line pro-rata.",
        f"ADD-44 Lift Cabin Exclusive VIP Mode: Upon 48h request, concierge assigns one passenger lift in exclusive card-lock express mode for {tenant} executive board arrivals.",
        f"ADD-45 Pantry Exhaust & Commercial Dishwasher Venting: Dedicated kitchen exhaust risers maintain >= 15 Pa negative pressure so culinary aromas never enter open-plan zones.",
        f"ADD-46 Furniture & IT Asset Encumbrance Release: Landlord waives statutory distraint or lien over leased workstations, servers, and modular audio-visual racks inside {suite_id}.",
        f"ADD-47 External Audit Certificate Delivery Window: If Landlord misses the 90-day audited Outgoings delivery deadline, Tenant may withhold estimated balancing adjustments until delivered.",
        f"ADD-48 Window-Washing & Facade Rope Access Notice: Building maintenance units notify {floor_label} occupants 5 Business Days before exterior facade cleaning drops.",
        f"ADD-49 End-of-Term Retention List Election Timing: Notice from {landlord} designating partitions to remain intact under Clause 8 must specify exact Schedule 2 Zone numbers.",
        f"ADD-50 Dedicated Loading Dock Overnight Staging: Fit-out contractors may stage palette materials overnight inside Dock Bay 2 during approved weekend works without extra surcharge.",
        f"ADD-51 Uninterruptible Power Monitoring Interface: Tenant engineers receive Modbus/SNMP read-only visibility into building generator run status and ATS switch state.",
        f"ADD-52 Acoustic Carpet Underlay Standard: Replacement floor finishes installed during mid-term refresh must achieve minimum Delta-Lw 24 dB impact sound reduction.",
        f"ADD-53 Bicycle Repair & E-Bike Charging Safety Zone: Ground-level bike hub includes fire-isolated charging lockers with automatic thermal shut-off relays.",
        f"ADD-54 Force Majeure Rent Escrow Release: Once physical occupation resumes cleanly after Force Majeure abatement, prorated rent reconciles within 14 Business Days.",
        f"ADD-55 Landlord Capital Upgrade Consent Rule: Base-building lift modernization or lobby refurbishment must preserve equal or improved access capacity to {floor_label}.",
        f"ADD-56 Zero-Waste Event Catering Guidelines: Client functions inside {bldg} auditorium suites utilize reusable glassware and certified compostable serviceware.",
        f"ADD-57 Tenant Fit-Out Depreciation Ownership: Only {tenant} claims statutory capital depreciation tax allowances on Tenant-funded fit-out exceeding {curr} {fitout_grant:,}.",
        f"ADD-58 After-Hours Security Escort Service: {bldg} night concierge provides escorted walk-to-car service to {parking_bays} basement bays after 21:00 upon request.",
        f"ADD-59 Quarterly Joint Operations Review: Facilities leads from {landlord} and {tenant} hold a brief 30-minute review covering SLA credits, HVAC performance, and energy intensity.",
        f"ADD-60 Final Lease Closeout & Guarantee Release Protocol: Within 10 Business Days of satisfactory Make-Good inspection or {curr} {make_good_amt:,} payment, {landlord} issues formal Release Deed.",
    ]

    desired_pts = (target_pages - 0.12) * 705.0
    cur_pts = _estimate_lines(blocks)
    add_idx = 0
    while cur_pts < desired_pts - 90 and add_idx < len(addenda_clauses):
        c_blk = ("BODY", addenda_clauses[(add_idx + index) % len(addenda_clauses)])
        blocks.append(c_blk)
        cur_pts += _estimate_lines([c_blk])
        add_idx += 1

    blocks.append(("H1", f"EXECUTION & ATTESTATION BLOCK ({lease_num})"))
    blocks.append(("BODY", f"IN WITNESS WHEREOF {landlord} and {tenant} have executed this Commercial Agreement ({lease_num} | {arch['code']}) prepared by {counsel}, effective {fmt_start}."))
    blocks.append(("KV", f"Landlord Signatory: Authorised Officer, {landlord} | Date: {fmt_start}"))
    blocks.append(("KV", f"Tenant Signatory: Authorised Officer, {tenant} | Date: {fmt_start}"))
    blocks.append(("KV", f"Witness & Drafting Legal Counsel: {counsel} ({city_slug}, {country})"))

    fname = f"lease_{lease_num.lower()}_{city_slug.lower()}_{arch['code'].lower()}.pdf"
    meta = {
        "file_name": fname,
        "lease_number": lease_num,
        "document_version": "1",
        "uploaded_at": "2026-12-22",
        "source_folder": f"/incoming/{'bulk_leases' if index <= 50 else 'bulk_leases_batch2'}/",
    }
    header_tag = f"NORTHSTAR PORTFOLIO [{arch['code']}] - {lease_num} | {city_slug.upper()} | SYNTHETIC LEASE"
    footer_lbl = f"Lease Reference: {lease_num} | {premises_str} | {curr} {monthly_rent:,}/mo"
    return fname, header_tag, footer_lbl, blocks, meta


def generate_batch2(out_dir: Path, start_idx: int = 51, count: int = 50) -> None:
    out_dir.mkdir(parents=True, exist_ok=True)
    manifest_rows: list[dict[str, str]] = []
    page_counts: list[int] = []
    last_fills: list[float] = []

    for offset in range(count):
        idx = start_idx + offset
        target_pages = 20 + (offset % 6)  # 20..25 pages varied evenly across 50 PDFs
        fname, htag, flbl, blocks, meta = _build_diverse_lease(idx, target_pages)
        pages, last_fill = _paginate_dense_pdf(blocks, out_dir / fname, meta["lease_number"], htag, flbl)
        page_counts.append(pages)
        last_fills.append(last_fill)
        manifest_rows.append(meta)

    manifest_path = out_dir / "bulk_manifest.csv"
    with manifest_path.open("w", newline="", encoding="utf-8") as fh:
        writer = csv.DictWriter(
            fh,
            fieldnames=["file_name", "lease_number", "document_version", "uploaded_at", "source_folder"],
        )
        writer.writeheader()
        writer.writerows(manifest_rows)

    print(
        f"BATCH2_GENERATED_OK count={len(manifest_rows)} dir={out_dir} "
        f"pages_min={min(page_counts)} pages_max={max(page_counts)} total_pages={sum(page_counts)} "
        f"avg_last_page_fill={round(100.0 * sum(last_fills) / len(last_fills), 1)}%"
    )


def main() -> None:
    parser = argparse.ArgumentParser(description="Generate 50 diverse dense 20-25 page lease PDFs (Batch 2).")
    parser.add_argument("--out-dir", default=r"sample_data\bulk_leases_batch2", help="Output folder")
    parser.add_argument("--start", type=int, default=51, help="Start index (51 => LEASE-6051)")
    parser.add_argument("--count", type=int, default=50, help="Count of PDFs to generate")
    args = parser.parse_args()
    generate_batch2(Path(args.out_dir), args.start, args.count)


if __name__ == "__main__":
    main()
