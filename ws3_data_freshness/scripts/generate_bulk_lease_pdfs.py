"""Generate synthetic multi-page (20-25 pages each) commercial lease PDFs with unique terms per lease."""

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


def _render_multipage_pdf(
    blocks: list[tuple[str, str]],
    out_path: Path,
    lease_ref: str,
    premises_label: str,
    target_min_pages: int = 20,
    target_max_pages: int = 25,
) -> int:
    """Paginate structured heading/body blocks cleanly across 20-25 A4 pages."""
    page_width = 595
    page_height = 842
    left_margin = 52
    top_y = 776
    bottom_y = 66

    pages_cmds: list[list[str]] = []
    cur_cmds: list[str] = []
    y = top_y

    def start_new_page() -> None:
        nonlocal cur_cmds, y
        if cur_cmds:
            pages_cmds.append(cur_cmds)
        cur_cmds = []
        y = top_y

    for style, text in blocks:
        if style == "PAGEBREAK":
            if cur_cmds:
                start_new_page()
            continue

        if style == "TITLE":
            lines = textwrap.wrap(text, width=54)
            needed = len(lines) * 20 + 10
            if y - needed < bottom_y:
                start_new_page()
            cur_cmds.append("0.08 0.14 0.28 rg")
            for ln in lines:
                cur_cmds.append(f"BT /F2 14.5 Tf {left_margin} {y} Td ({_pdf_escape(ln)}) Tj ET")
                y -= 20
            y -= 8
        elif style == "H1":
            lines = textwrap.wrap(text, width=70)
            needed = len(lines) * 16 + 16
            if y - needed < bottom_y:
                start_new_page()
            y -= 8
            cur_cmds.append("0.10 0.22 0.42 rg")
            for ln in lines:
                cur_cmds.append(f"BT /F2 11.5 Tf {left_margin} {y} Td ({_pdf_escape(ln)}) Tj ET")
                y -= 16
            y -= 3
        elif style == "KV":
            lines = textwrap.wrap(text, width=88)
            needed = len(lines) * 14 + 3
            if y - needed < bottom_y:
                start_new_page()
            cur_cmds.append("0.10 0.12 0.16 rg")
            for ln in lines:
                cur_cmds.append(f"BT /F2 9.8 Tf {left_margin} {y} Td ({_pdf_escape(ln)}) Tj ET")
                y -= 14
            y -= 2
        else:  # BODY
            lines = textwrap.wrap(text, width=88)
            needed = len(lines) * 13.5 + 8
            if y - needed < bottom_y:
                start_new_page()
            cur_cmds.append("0.16 0.18 0.22 rg")
            for ln in lines:
                cur_cmds.append(f"BT /F1 9.8 Tf {left_margin} {y} Td ({_pdf_escape(ln)}) Tj ET")
                y -= 13.5
            y -= 7

    if cur_cmds:
        pages_cmds.append(cur_cmds)

    # Trim or expand shouldn't be needed if blocks target 20-25, but clamp cleanly via PAGEBREAK tuning
    total_pages = len(pages_cmds)
    content_streams: list[bytes] = []
    header_text = f"NORTHSTAR COMMERCIAL LEASE PORTFOLIO - {lease_ref} (SYNTHETIC TEST DATA)"
    footer_left = f"Lease Reference: {lease_ref} | {premises_label} | Synthetic Test Pack"

    for p_idx, body_cmds in enumerate(pages_cmds, start=1):
        full_cmds = [
            "0.35 0.42 0.52 rg",
            f"BT /F1 8.2 Tf {left_margin} 810 Td ({_pdf_escape(header_text)}) Tj ET",
            "0.80 0.84 0.90 RG 0.6 w",
            f"{left_margin} 802 m {page_width - left_margin} 802 l S",
            *body_cmds,
            "0.80 0.84 0.90 RG 0.6 w",
            f"{left_margin} 48 m {page_width - left_margin} 48 l S",
            "0.42 0.47 0.55 rg",
            f"BT /F1 8.2 Tf {left_margin} 34 Td ({_pdf_escape(footer_left)}) Tj ET",
            f"BT /F1 8.2 Tf {page_width - left_margin - 62} 34 Td ({_pdf_escape(f'Page {p_idx} of {total_pages}')}) Tj ET",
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
    buf.extend(f"xref\n0 {len(objects) + 1}\n0000000000 65535 f \n".encode("ascii"))
    for off in offsets[1:]:
        buf.extend(f"{off:010d} 00000 n \n".encode("ascii"))
    buf.extend(f"trailer\n<< /Size {len(objects) + 1} /Root 1 0 R >>\nstartxref\n{xref_pos}\n%%EOF\n".encode("ascii"))

    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_bytes(bytes(buf))
    return total_pages


BUILDINGS = [
    ("Harbourside Tower", "188 George Street", "Sydney NSW 2000", "Australia", "AUD", "Sydney"),
    ("Collins Gate Plaza", "330 Collins Street", "Melbourne VIC 3000", "Australia", "AUD", "Melbourne"),
    ("Marina Bay Exchange", "12 Marina Boulevard", "Singapore 018982", "Singapore", "SGD", "Singapore"),
    ("Eagle Street Centre", "145 Eagle Street", "Brisbane QLD 4000", "Australia", "AUD", "Brisbane"),
    ("St Georges Terrace House", "225 St Georges Terrace", "Perth WA 6000", "Australia", "AUD", "Perth"),
    ("Albert Quay Tower", "45 Albert Street", "Auckland 1010", "New Zealand", "NZD", "Auckland"),
    ("Barangaroo Atrium", "88 Barangaroo Avenue", "Sydney NSW 2000", "Australia", "AUD", "Sydney"),
    ("Docklands Innovation Hub", "710 Bourke Street", "Melbourne VIC 3008", "Australia", "AUD", "Melbourne"),
    ("Raffles Quay North", "6 Raffles Quay", "Singapore 048580", "Singapore", "SGD", "Singapore"),
    ("Adelaide Victoria Square", "55 Waymouth Street", "Adelaide SA 5000", "Australia", "AUD", "Adelaide"),
]

LANDLORDS = [
    "Australis Commercial REIT Holdings Pty Ltd",
    "Pacific Gateway Property Trust Pty Ltd",
    "Meridian Urban Estates Management Pte Ltd",
    "Southern Cross Institutional Towers Pty Ltd",
    "Crown Harbour Real Estate Partners Ltd",
    "Vanguard Asia-Pacific Core Property Fund Pty Ltd",
    "Kestrel Skyline Asset Holdings Pte Ltd",
    "Bayside Prime Office Investments Pty Ltd",
]

TENANTS = [
    "Northstar Wealth Advisory Operations Pty Ltd",
    "Northstar Institutional Markets Pte Ltd",
    "Northstar Corporate Treasury Services Pty Ltd",
    "Northstar Technology & Data Platforms Pty Ltd",
    "Northstar Risk & Compliance Hub Pty Ltd",
    "Northstar Private Banking Solutions Ltd",
]

REVIEW_TYPES = [
    ("Fixed", lambda pct: f"Fixed {pct:.2f}% annual compounding increase on each anniversary of the Commencement Date."),
    ("CPI + Spread", lambda pct: f"Annual adjustment equal to Regional CPI plus {pct - 2.0:.2f}%, subject to a 2.50% floor and {pct + 1.75:.2f}% cap."),
    ("Mid-Term Market", lambda pct: f"Fixed {pct:.2f}% annual escalation in Years 1-3, followed by an independent open-market valuation review at Year 4 capped at +/- 7.5%."),
]

SPECIAL_CLAUSES = [
    "Dedicated Executive Briefing Centre acoustic glazing specification (STC 52) and backup dual-feed UPS circuit.",
    "Exclusive naming rights on ground-floor digital tenant directory and priority allocation of 4 EV fast-charging bays.",
    "Landlord-funded end-of-trip wellness upgrade including 18 secure bicycle lockers and towel service included in Outgoings.",
    "Flexible expansion right of first offer over adjacent contiguous suite if vacated within the first 30 months.",
    "24/7 after-hours chilled-water condenser loop connection billed strictly at sub-metered cost plus 5% admin margin.",
    "Rooftop solar micro-grid GreenPower allocation covering 65% of base-building common lighting and lift energy.",
]


def _build_lease_blocks(index: int) -> tuple[str, str, str, list[tuple[str, str]], dict[str, str]]:
    """Build deterministic, completely distinct 20-25 page lease clauses for index 1..N."""
    rng = random.Random(202600 + index)
    lease_num = f"LEASE-{6000 + index}"
    bldg, street, postcode, country, curr, city = BUILDINGS[(index - 1) % len(BUILDINGS)]
    floor_num = 2 + ((index * 3 + rng.randint(0, 4)) % 34)
    suite_code = f"Suite {floor_num}0{1 + (index % 4)}"
    premises_str = f"{bldg}, Level {floor_num}"
    prop_code = f"PROP-{600 + index}"

    landlord = LANDLORDS[(index * 3 + 1) % len(LANDLORDS)]
    landlord_acn = f"{610 + index} {100 + (index * 17) % 899} {200 + (index * 29) % 799}"
    tenant = TENANTS[(index * 2) % len(TENANTS)]
    tenant_acn = f"{640 + index} {150 + (index * 13) % 849} {300 + (index * 31) % 699}"

    nla_sqm = 680 + (index * 53) % 2450
    total_desks = max(24, int(round(nla_sqm / 18.5)))
    bookable_desks = max(20, int(round(total_desks * (0.82 + (index % 7) * 0.02))))
    parking_bays = 2 + (index * 3) % 22

    monthly_rent = 9500 + ((index * 1375) % 48500)
    monthly_rent = int(round(monthly_rent / 100.0) * 100)
    annual_rent = monthly_rent * 12

    start_date = date(2025, 1, 1) + timedelta(days=(index * 19) % 420)
    term_years = 3 + (index % 5)  # 3 to 7 years
    expiry_date = date(start_date.year + term_years, start_date.month, min(28, start_date.day)) - timedelta(days=1)

    esc_pct = round(2.75 + (index % 9) * 0.25, 2)
    rev_kind, rev_fn = REVIEW_TYPES[index % len(REVIEW_TYPES)]
    rev_text = rev_fn(esc_pct)

    outgoings_share = round(3.40 + ((index * 0.43) % 11.2), 2)
    outgoings_est_pa = int(round((nla_sqm * (145 + (index % 15) * 8)) / 100.0) * 100)
    bank_guarantee_months = 3 + (index % 4)
    bank_guarantee_amt = monthly_rent * bank_guarantee_months

    fitout_incentive = int(round((nla_sqm * (280 + (index % 8) * 45)) / 500.0) * 500)
    rent_free_months = 1 + (index % 5)
    make_good_cash = int(round((nla_sqm * (75 + (index % 6) * 15)) / 500.0) * 500)
    insurance_m = [10, 20, 25, 30, 50][index % 5]
    nabers_target = [4.5, 5.0, 5.5, 6.0][index % 4]

    break_after_months = 18 + (index % 4) * 6
    break_notice_days = [90, 120, 150, 180, 270][index % 5]
    break_fee_months = 2 + (index % 3)
    break_fee_amt = monthly_rent * break_fee_months

    renew_count = 1 + (index % 2)
    renew_years = 3 + (index % 3)
    renew_min_m = 6 + (index % 3)
    renew_max_m = renew_min_m + 3

    cure_money_days = [7, 10, 14, 21][index % 4]
    cure_other_days = [21, 28, 30, 35][index % 4]
    late_margin = round(1.5 + (index % 5) * 0.5, 2)
    ah_hvac_rate = 65 + (index % 8) * 10
    special_cond = SPECIAL_CLAUSES[index % len(SPECIAL_CLAUSES)]
    extra_special = SPECIAL_CLAUSES[(index + 2) % len(SPECIAL_CLAUSES)]

    # Target exact variation between 20 and 25 pages using controlled PAGEBREAK sections
    target_pages = 20 + ((index - 1) % 6)

    fmt_start = start_date.strftime("%d %B %Y").lstrip("0")
    fmt_exp = expiry_date.strftime("%d %B %Y").lstrip("0")

    blocks: list[tuple[str, str]] = [
        # Page 1: Cover & Key Summary
        ("TITLE", f"COMMERCIAL OFFICE LEASE AGREEMENT - {lease_num}"),
        ("BODY", f"SYNTHETIC PORTFOLIO DOCUMENT ({lease_num}): Prepared for Northstar Workplace Context Layer ingestion, multi-page clause retrieval, and lease analytics across {country}."),
        ("H1", "1. KEY COMMERCIAL SCHEDULE & SUMMARY"),
        ("KV", f"Lease reference: {lease_num}"),
        ("KV", f"Premises: {premises_str}"),
        ("KV", f"Suite / Floor Designation: {suite_code} | Property Reference: {prop_code}"),
        ("KV", f"Street Address: {street}, {postcode}, {country}"),
        ("KV", f"Monthly rent: {curr} {monthly_rent:,} per month (excluding taxes/GST)"),
        ("KV", f"Annual Base Rent: {curr} {annual_rent:,} per annum"),
        ("KV", f"Commencement date: {fmt_start}"),
        ("KV", f"Expiry date: {fmt_exp} (Initial Term: {term_years} Years)"),
        ("KV", f"Net Lettable Area: {nla_sqm:,} sqm | Desks: {total_desks} total ({bookable_desks} bookable)"),
        ("KV", f"Landlord: {landlord}"),
        ("KV", f"Tenant: {tenant}"),
        ("H1", "2. PARTIES, RECITALS AND INTERPRETATION"),
        ("BODY", f"2.1 Landlord Entity: {landlord} (Registration No. {landlord_acn}), owner of the commercial tower located at {street}, {postcode}, acts as Landlord for {lease_num}."),
        ("BODY", f"2.2 Tenant Entity: {tenant} (Registration No. {tenant_acn}), occupying {premises_str} ({suite_code}) for financial services, advisory, and corporate workplace operations."),
        ("BODY", f"2.3 Recitals: The Landlord agrees to lease the Premises to the Tenant for {term_years} years commencing {fmt_start} and expiring {fmt_exp} on the covenants, conditions, and schedules set out across Articles 3 through 18 of this Agreement."),
        ("BODY", f"2.4 Interpretation Rules: References to {curr} mean the lawful currency of {country}. Business Day means a weekday excluding public holidays in {city}. Clause headings are inserted for convenience and do not alter substantive rights."),
        ("PAGEBREAK", ""),

        # Page 2: Definitions
        ("H1", "3. DEFINITIONS AND COMMERCIAL GLOSSARY"),
        ("BODY", f"3.1 Authority means any municipal council, building certifier, environmental regulator, or fire safety commissioner exercising statutory jurisdiction over {street}, {city}."),
        ("BODY", f"3.2 Base Building Systems means central HVAC chillers, passenger and goods lifts, main electrical risers, fire detection panels, backup life-safety generators, and base-building potable water infrastructure serving {bldg}."),
        ("BODY", f"3.3 Building Share means {outgoings_share:.2f}%, calculated as the ratio of the Premises Net Lettable Area ({nla_sqm:,} sqm) to the total commercial Net Lettable Area of {bldg}."),
        ("BODY", f"3.4 Common Areas means the ground-floor concierge foyer of {bldg}, lift lobbies, fire egress stairs, loading dock bays, end-of-trip locker rooms, and shared podium walkways."),
        ("BODY", f"3.5 Confidential Information includes all rent schedules, incentive side letters, security deposit deeds, occupancy sensor configurations, and financial accounts exchanged under {lease_num}."),
        ("BODY", f"3.6 Force Majeure Event means earthquake, cyclone, flood, war, pandemic government lock-down, utility grid collapse, or city-wide civil emergency beyond reasonable control of either party in {city}."),
        ("BODY", f"3.7 Permitted Use means modern commercial office accommodation for {tenant}, incorporating executive offices, meeting rooms, client briefing lounges, and desk-sharing workplaces."),
        ("BODY", f"3.8 Term means the initial fixed period of {term_years} years from {fmt_start} to {fmt_exp}, together with any valid Renewal Term exercised under Article 13."),
        ("PAGEBREAK", ""),

        # Page 3: Premises Description & Capacity
        ("H1", "4. PREMISES DESCRIPTION, ACCESS AND WORKPLACE CAPACITY"),
        ("BODY", f"Premises description: The leased premises comprise {suite_code} on Level {floor_num} of {bldg} at {street}, {postcode}, encompassing {nla_sqm:,} sqm of contiguous commercial office space, exclusive kitchenettes, communications riser closet, and {parking_bays} allocated basement parking bays."),
        ("BODY", f"4.1 Floor Capacity Baseline: On handover, Level {floor_num} supports {total_desks} physical workstations, including {bookable_desks} hot-desks/bookable spaces and {total_desks - bookable_desks} dedicated collaboration or quiet focus seats."),
        ("BODY", f"4.2 Survey & Re-Measurement: Either party may commission an independent surveyor within 45 days of {fmt_start} to verify NLA under Property Council measurement rules. If variance exceeds 1.5%, Base Rent and Building Share ({outgoings_share:.2f}%) adjust pro-rata."),
        ("BODY", f"4.3 Basement Car Parking ({parking_bays} Bays): The Tenant is licensed to use {parking_bays} reserved bays in the {bldg} basement garage, accessible 24/7 via number-plate recognition and building access cards."),
        ("BODY", f"4.4 Quiet Enjoyment: So long as the Tenant pays Base Rent and observes its obligations under {lease_num}, the Tenant may occupy {premises_str} peacefully without interruption by the Landlord or anyone claiming under it."),
        ("BODY", f"4.5 Landlord Reservation of Rights: The Landlord retains access upon 48 hours' notice (or immediately in emergencies) to inspect risers, fire dampers, and base structural columns passing through {suite_code}."),
        ("PAGEBREAK", ""),

        # Page 4: Base Rent & Payment Mechanics
        ("H1", "5. BASE RENT, RENT REVIEW AND PAYMENT TERMS"),
        ("BODY", f"5.1 Base Rent Covenant: The Tenant must pay Base Rent of {curr} {monthly_rent:,}.00 per calendar month ({curr} {annual_rent:,}.00 per annum) in advance on the first Business Day of each month without deduction or set-off, except as expressly permitted under Abatement Clause 16.2."),
        ("BODY", f"Rent review: {rev_text}"),
        ("BODY", f"5.2 Calculation & Rounding: Reviewed monthly rent under {lease_num} is rounded to the nearest whole {curr} dollar and notified in writing by the Landlord at least 20 Business Days prior to the review anniversary."),
        ("BODY", f"5.3 Pending Determination Rule: If a market review is not finalized before the review date, the Tenant continues paying the previous monthly rent ({curr} {monthly_rent:,}) and settles any shortfall or receives any credit within 14 Business Days of determination."),
        ("BODY", f"5.4 Late Payment Interest: Overdue monetary amounts remaining unpaid beyond {cure_money_days} days after written notice accrue simple daily interest at the central benchmark cash rate plus {late_margin:.2f}% per annum."),
        ("BODY", f"5.5 Rent-Free / Incentive Structure: To support fit-out and relocation to {bldg}, the Landlord grants {rent_free_months} months of Base Rent abatement across the initial year plus a capital fit-out contribution of {curr} {fitout_incentive:,}, amortized linearly over {term_years * 12} months."),
        ("PAGEBREAK", ""),

        # Page 5: Outgoings & Operating Expenses
        ("H1", "6. BUILDING OUTGOINGS AND OPERATING COST RECOVERY"),
        ("BODY", f"6.1 Proportionate Outgoings Share: The Tenant contributes {outgoings_share:.2f}% of verified Building Outgoings for {bldg}, currently estimated at {curr} {outgoings_est_pa:,} per annum (approximately {curr} {int(outgoings_est_pa / 12):,} per month)."),
        ("BODY", f"6.2 Recoverable Outgoing Categories: Permissible items include municipal property rates, land tax calculated on a single-holding basis, common-area electricity and water, chiller plant maintenance, lift servicing, concierge security, cleaning of common lobbies, and building insurance premiums."),
        ("BODY", f"6.3 Excluded Landlord Capital Costs: Capital replacements of structural slabs, roof membranes, facade cladding, base-building lift modernizations, landlord debt servicing, and leasing commissions are strictly excluded from Outgoings."),
        ("BODY", f"6.4 Annual Audit & True-Up Statement: Within 90 days after 30 June each financial year, the Landlord must furnish an audited itemized Outgoings Statement for {bldg}. Any balancing credit or debit is settled within 30 days of delivery."),
        ("BODY", f"6.5 Inspection Rights: The Tenant or its independent accountant may audit supporting invoices for {bldg} within 6 months of receiving the annual reconciliation."),
        ("PAGEBREAK", ""),

        # Page 6: Security Deposit & Bank Guarantee
        ("H1", "7. SECURITY DEPOSIT AND BANK GUARANTEE"),
        ("BODY", f"7.1 Bank Guarantee Amount: On or before {fmt_start}, the Tenant must deliver an unconditional, irrevocable bank guarantee issued by an APRA-authorized (or equivalent Tier-1 {country}) bank in favour of {landlord} for {curr} {bank_guarantee_amt:,} (equal to {bank_guarantee_months} months' initial Base Rent)."),
        ("BODY", f"7.2 Drawing Conditions: The Landlord may draw upon the Bank Guarantee only after giving {cure_money_days} days' prior written notice of an unremedied payment default or verified Make-Good cost under Article 15."),
        ("BODY", f"7.3 Replacement Guarantee: If the Landlord lawfully draws on the Bank Guarantee during the Term, the Tenant must top up or deliver a replacement guarantee restoring coverage to {curr} {bank_guarantee_amt:,} within 15 Business Days."),
        ("BODY", f"7.4 Release Upon Expiry: Provided the Tenant has vacated {premises_str} and completed Make-Good (or paid the {curr} {make_good_cash:,} settlement), the Landlord must return the original Bank Guarantee within 20 Business Days after {fmt_exp}."),
        ("BODY", f"7.5 Parent Guarantee Alternative: With Landlord consent, a parent company deed from Northstar Financial Group Parent Holdings Ltd may substitute for up to 50% of the cash guarantee threshold."),
        ("PAGEBREAK", ""),

        # Page 7: Permitted Use & Building Rules
        ("H1", "8. PERMITTED USE, COMPLIANCE AND BUILDING RULES"),
        ("BODY", f"8.1 Authorised Office Operations: {tenant} may operate {suite_code} for wealth management, treasury, compliance, software engineering, client hospitality, and internal training sessions consistent with a Grade-A office building in {city}."),
        ("BODY", f"8.2 Statutory Approvals & Floor Loadings: The Tenant must not exceed floor live-load limits (3.0 kPa office / 7.5 kPa comms compactus zones) and must keep all internal fire doors and sprinkler heads unobstructed."),
        ("BODY", f"8.3 Hazardous Materials: Storage of flammable fuels, toxic chemicals, or industrial batteries beyond standard office UPS backup units is prohibited in {bldg}."),
        ("BODY", f"8.4 After-Hours HVAC Service: Standard conditioned air operates 07:00 to 19:00 Monday to Friday. After-hours HVAC requests for Level {floor_num} are billed at {curr} {ah_hvac_rate}.00 per hour per zone via the tenant portal."),
        ("BODY", f"8.5 Signage Rights: The Tenant receives proportionate listing on the {bldg} main directory board and Level {floor_num} lift lobby glass signage conforming to architectural guidelines."),
        ("PAGEBREAK", ""),

        # Page 8: Fit-Out & Alterations
        ("H1", "9. TENANT FIT-OUT, ALTERATIONS AND WORKSTATION DENSITY"),
        ("BODY", f"9.1 Concept & Construction Drawings: Before commencing structural or wet-area works in {suite_code}, the Tenant must submit certified architectural, mechanical, and fire-engineering plans for Landlord review (response within 10 Business Days)."),
        ("BODY", f"9.2 Flexible Desk Reconfiguration: Re-arranging modular desks between {bookable_desks} and {total_desks + 8} seats, installing acoustic phone booths, or swapping monitor arms requires no formal Landlord consent provided egress paths stay compliant."),
        ("BODY", f"9.3 Approved Contractors & Site Rules: All noisy demolition or core-drilling must occur outside core business hours (19:00-06:30) and contractors must hold current public liability certificates of {curr} {insurance_m},000,000."),
        ("BODY", f"9.4 Ownership of Fit-Out: Loose furniture, audio-visual screens, modular meeting pods, and IT racks remain Tenant property throughout the Term and are insured by the Tenant."),
        ("BODY", f"9.5 End-of-Term Option for Landlord Fit-Out Retention: At least 90 days prior to {fmt_exp}, the Landlord may notify the Tenant in writing to leave partitioned meeting rooms intact, waiving corresponding Make-Good demolition costs."),
        ("PAGEBREAK", ""),

        # Page 9: Repairs, Maintenance & Base Building SLAs
        ("H1", "10. REPAIRS, MAINTENANCE AND BASE-BUILDING SERVICE LEVELS"),
        ("BODY", f"10.1 Tenant Repair Obligations: The Tenant must maintain internal floor coverings, paintwork, kitchen appliances, internal glass doors, blinds, and supplemental IT room split-system air-conditioning inside Level {floor_num} in good repair."),
        ("BODY", f"10.2 Landlord Structural & Plant Maintenance: {landlord} must keep {bldg}'s roof watertight, external curtain wall sealed, structural slab sound, passenger lifts operating at >= 98.5% uptime, and main HVAC within 21-24 degrees Celsius."),
        ("BODY", f"10.3 Preventative Maintenance Schedule: The Landlord will issue quarterly preventative maintenance advisories for fire testing, lift servicing, and riser shutdowns at least 5 Business Days in advance."),
        ("BODY", f"10.4 Tenant Self-Help Remedy: If a critical base-building plumbing or HVAC failure on Level {floor_num} remains unresolved for 72 hours after urgent written notice, the Tenant may engage an approved building contractor and recover reasonable verified costs."),
        ("PAGEBREAK", ""),

        # Page 10: Smart Sensors, Telemetry & Privacy
        ("H1", "11. WORKPLACE TELEMETRY, SENSORS AND DATA PRIVACY"),
        ("BODY", f"11.1 Occupancy & Environmental Sensors: The Tenant may install ceiling-mounted or under-desk occupancy sensors, CO2/temperature monitors, and smart badge readers across {total_desks} workstations on Level {floor_num}."),
        ("BODY", f"11.2 Strictly Anonymised Analytical Reporting: All sensor and desk-logon streams fed into the corporate Context Layer must strip personal employee identifiers (PERSON_REF) prior to curated reporting, guaranteeing zero individual employee surveillance."),
        ("BODY", f"11.3 Sensor Data Ownership & Uptime Target: Aggregated floor-level utilisation metrics (occupied desk hours vs. {bookable_desks} bookable desks) belong solely to the Tenant; infrastructure SLA targets 99.5% monthly sensor availability."),
        ("BODY", f"11.4 Sustainability & NABERS Cooperation: Both parties share monthly electricity, water, and waste diversion figures for {bldg} to achieve and maintain a {nabers_target}-Star NABERS Energy rating."),
        ("PAGEBREAK", ""),

        # Page 11: Insurance & Risk Allocation
        ("H1", "12. INSURANCE POLICIES, INDEMNITY AND RISK"),
        ("BODY", f"12.1 Tenant Public Liability Coverage: The Tenant must maintain comprehensive public liability insurance for at least {curr} {insurance_m},000,000 for any single occurrence arising from its use of {premises_str}."),
        ("BODY", f"12.2 Tenant Contents & Plate Glass: The Tenant insures its workstations, server hardware, office fit-out, and internal glass partitions for full reinstatement value and supplies annual Certificates of Currency on {start_date.strftime('%d %B').lstrip('0')}."),
        ("BODY", f"12.3 Landlord Building Insurance: {landlord} maintains full replacement value property insurance over {bldg} (including common-area machinery breakdown and loss-of-rent cover) and waives subrogation against the Tenant where covered by policy proceeds."),
        ("BODY", f"12.4 Mutual Indemnity & Consequential Loss Exclusion: Each party indemnifies the other for direct property damage or personal injury caused by its negligence, excluding indirect loss of profit or reputational damages."),
        ("PAGEBREAK", ""),

        # Page 12: Renewal Option & Holding Over
        ("H1", "13. OPTION TO RENEW AND HOLDING OVER TERMS"),
        ("BODY", f"13.1 Renewal Options ({renew_count} x {renew_years} Years): Provided the Tenant is not in unremedied material breach, the Tenant holds {renew_count} consecutive option(s) to renew {lease_num} for a further term of {renew_years} years per option."),
        ("BODY", f"13.2 Exercise Notice Window: To exercise a renewal option, the Tenant must give written notice to {landlord} not earlier than {renew_max_m} months and not later than {renew_min_m} months before {fmt_exp}."),
        ("BODY", f"13.3 Renewal Rent Determination: Commencing rent for any Renewal Term resets to prevailing effective market rent for comparable floors in {city} (considering incentives), subject to independent valuer determination if parties fail to agree within 30 days."),
        ("BODY", f"13.4 Monthly Holding Over: If the Tenant remains in occupation of Level {floor_num} after {fmt_exp} with Landlord consent without signing a renewal deed, occupation continues as a monthly tenancy at 105% of the last monthly rent ({curr} {int(monthly_rent * 1.05):,}/month), terminable by either party on 30 days' written notice."),
        ("PAGEBREAK", ""),

        # Page 13: Early Exit / Break Clause
        ("H1", "14. EARLY TERMINATION (BREAK CLAUSE) AND ASSIGNMENT"),
        ("BODY", f"14.1 Tenant Break / Early Exit Right: At any time after completing {break_after_months} months from {fmt_start}, the Tenant may terminate {lease_num} early by serving at least {break_notice_days} days' prior written Break Notice on {landlord}."),
        ("BODY", f"14.2 Break Fee & Unamortized Incentive: On or before the Early Termination Date, the Tenant must pay an agreed early-exit fee equal to {break_fee_months} months' prevailing Base Rent ({curr} {break_fee_amt:,} at initial rates) plus the unamortized balance of the {curr} {fitout_incentive:,} fit-out incentive."),
        ("BODY", f"14.3 Assignment & Subletting Rights: The Tenant may assign this Lease or sublease all or part of {suite_code} with Landlord consent, which must not be unreasonably withheld or delayed where the assignee is solvent and reputable."),
        ("BODY", f"14.4 Related Corporate Entities Carve-Out: Transfer of occupation or partial licensing within {tenant}'s wholly owned group subsidiaries or corporate affiliates is permitted upon 10 Business Days' notice without triggering Landlord consent fees."),
        ("PAGEBREAK", ""),

        # Page 14: Make-Good & End of Lease
        ("H1", "15. MAKE-GOOD, DILAPIDATION AND HANDOVER OBLIGATIONS"),
        ("BODY", f"15.1 End-of-Term Reinstatement: Upon expiry on {fmt_exp} or earlier termination, unless a renewal or retention notice applies, the Tenant must vacate Level {floor_num}, remove loose desks, cabling, and branding, and restore surfaces to clean base condition."),
        ("BODY", f"15.2 Cash Make-Good Settlement Option: In lieu of carrying out physical demolition works, the Tenant may elect by written notice at least 60 days prior to {fmt_exp} to pay a fixed Make-Good settlement of {curr} {make_good_cash:,}.00 in full satisfaction of Article 15."),
        ("BODY", f"15.3 Entry Condition Benchmark: Both parties rely on the time-stamped photographic Condition Report annexed at handover on {fmt_start}; fair wear and tear is expressly excluded from Make-Good liability."),
        ("BODY", f"15.4 Abandoned Goods Protocol: Any IT equipment or chattels left behind 14 days after handover notice may be removed or recycled by the Landlord at reasonable verified expense."),
        ("PAGEBREAK", ""),

        # Page 15: Default, Cure Periods & Termination
        ("H1", "16. DEFAULT, CURE PERIODS AND ESSENTIAL SERVICES ABATEMENT"),
        ("BODY", f"16.1 Events of Default & Cure Periods: A Tenant Event of Default arises only if: (a) Base Rent or Outgoings remain unpaid for {cure_money_days} days after formal written default notice; or (b) a non-monetary breach remains uncured for {cure_other_days} days after written notice specifying required steps."),
        ("BODY", f"16.2 Rent Abatement on Building Damage or Outage: If fire, flood, structural defect, or base-building plant failure renders {premises_str} wholly or partly untenantable for more than 4 consecutive Business Days, Base Rent ({curr} {monthly_rent:,}/month) and Outgoings abate proportionally until restored."),
        ("BODY", f"16.3 Right to Terminate on Extended Uninhabitability: If {bldg} or Level {floor_num} cannot be safely re-occupied within 90 days after major damage, either party may terminate {lease_num} on 14 days' notice without early-exit penalty."),
        ("BODY", f"16.4 Mitigation Duty: Following any early re-entry upon Tenant default, {landlord} must take commercially reasonable steps to re-lease {suite_code} to mitigate losses."),
        ("PAGEBREAK", ""),

        # Page 16: Force Majeure, Dispute Resolution & Governing Law
        ("H1", "17. FORCE MAJEURE, DISPUTE RESOLUTION AND GOVERNING LAW"),
        ("BODY", f"17.1 Force Majeure Notification: A party prevented from performing non-monetary duties by a Force Majeure Event in {city} must notify the other within 5 Business Days and resume performance promptly once the event ends."),
        ("BODY", f"17.2 Escalation & Mediation Procedure: Before commencing litigation, disputes under {lease_num} must be escalated to senior property executives for 15 Business Days of negotiation, followed by formal mediation in {city}."),
        ("BODY", f"17.3 Independent Expert Valuation: Technical disputes over NLA measurement, Outgoings audit items, or market rent review are referred to an independent chartered surveyor or valuer acting as an expert, not an arbitrator."),
        ("BODY", f"17.4 Governing Law: {lease_num} is governed by and construed exclusively under the laws in force in {city}, {country}, and each party submits to the non-exclusive jurisdiction of its courts."),
        ("PAGEBREAK", ""),

        # Page 17: General Boilerplate, Notices & Electronic Execution
        ("H1", "18. NOTICES, CONFIDENTIALITY AND GENERAL PROVISIONS"),
        ("BODY", f"18.1 Service of Notices: Formal notices (including Break Notices under Clause 14.1 and Renewal Notices under Clause 13.2) may be delivered by hand, registered courier to {street}, or verified corporate email with read/delivery confirmation."),
        ("BODY", f"18.2 Confidentiality & Audit Exception: Both parties keep commercial pricing confidential, provided either party may disclose terms to legal counsel, auditors, tax regulators, or secured governance reporting systems."),
        ("BODY", f"18.3 Entire Agreement & Variations: This document (Articles 1 to 18 and Schedules 1 to 5) constitutes the entire agreement for {lease_num} and supersedes prior heads of agreement. Any variation requires a signed addendum."),
        ("BODY", f"18.4 Severability & Counterparts: If any clause is held unenforceable, the remaining clauses continue in full force. This Agreement may be executed electronically in counterparts."),
        ("PAGEBREAK", ""),

        # Page 18: Schedule 1 - Master Data Summary
        ("H1", f"SCHEDULE 1 - COMMERCIAL & REFERENCE DATA SUMMARY ({lease_num})"),
        ("KV", f"Lease Identifier: {lease_num} | Property Code: {prop_code}"),
        ("KV", f"Building Name: {bldg} | Level: Level {floor_num} | Suite: {suite_code}"),
        ("KV", f"Location: {street}, {postcode}, {country}"),
        ("KV", f"Monthly Base Rent: {curr} {monthly_rent:,}.00 | Annual Base Rent: {curr} {annual_rent:,}.00"),
        ("KV", f"Term: {term_years} Years ({fmt_start} to {fmt_exp})"),
        ("KV", f"Outgoings Share: {outgoings_share:.2f}% (Est. {curr} {outgoings_est_pa:,}/yr)"),
        ("KV", f"Bank Guarantee: {curr} {bank_guarantee_amt:,}.00 ({bank_guarantee_months} Months)"),
        ("KV", f"Incentive Package: {rent_free_months} Months Rent-Free + {curr} {fitout_incentive:,} Fit-Out Contribution"),
        ("KV", f"Rent Review Method: {rev_kind} ({esc_pct:.2f}% baseline)"),
        ("KV", f"Early Break Clause: After Month {break_after_months} | Notice: {break_notice_days} Days | Fee: {curr} {break_fee_amt:,}"),
        ("KV", f"Make-Good Cash Settlement Option: {curr} {make_good_cash:,}.00 (60 days prior notice)"),
        ("KV", f"Renewal Option: {renew_count} x {renew_years} Years (Notice Window: {renew_min_m}-{renew_max_m} months prior)"),
        ("KV", f"Public Liability Minimum: {curr} {insurance_m},000,000 | Total Desks: {total_desks} | Bookable: {bookable_desks}"),
        ("PAGEBREAK", ""),

        # Page 19: Schedule 2 - Itemized Outgoings Budget
        ("H1", f"SCHEDULE 2 - ESTIMATED ANNUAL OUTGOINGS BUDGET ({bldg})"),
        ("BODY", f"The estimated total annual recoverable Outgoings for {bldg} total {curr} {int(outgoings_est_pa / (outgoings_share / 100.0)):,}, of which the Tenant's {outgoings_share:.2f}% Building Share equals {curr} {outgoings_est_pa:,} per annum:"),
        ("KV", f"1. Municipal & Council Rates Share: {curr} {int(outgoings_est_pa * 0.22):,} per annum"),
        ("KV", f"2. State Land Tax (Single-Holding Share): {curr} {int(outgoings_est_pa * 0.14):,} per annum"),
        ("KV", f"3. Common-Area Electricity & Base HVAC Maintenance: {curr} {int(outgoings_est_pa * 0.26):,} per annum"),
        ("KV", f"4. Passenger Lift Servicing & Fire Safety Compliance: {curr} {int(outgoings_est_pa * 0.13):,} per annum"),
        ("KV", f"5. Building Concierge, 24/7 Security & Lobby Cleaning: {curr} {int(outgoings_est_pa * 0.17):,} per annum"),
        ("KV", f"6. Building Insurance Premium & Waste Management: {curr} {int(outgoings_est_pa * 0.08):,} per annum"),
        ("BODY", f"Note: All figures above are subject to annual audited reconciliation within 90 days of 30 June under Clause 6.4 of {lease_num}."),
        ("PAGEBREAK", ""),

        # Page 20: Schedule 3 - Technical & Smart Workplace SLA + Schedule 4/5
        ("H1", "SCHEDULE 3 - TECHNICAL SPECIFICATION & WORKPLACE SENSOR PROTOCOL"),
        ("BODY", f"S3.1 HVAC Thermal Envelope: Base building provides fresh air intake at 10 litres/second/person across {total_desks} stations on Level {floor_num}, maintaining 22.0C (+/- 1.5C) during core hours."),
        ("BODY", f"S3.2 Power & Redundancy: Premises feature dual-riser 63A three-phase distribution plus generator-backed essential circuits supporting comms racks and PoE sensor gateways."),
        ("BODY", f"S3.3 Privacy & Governance Compliance: Raw desk sensor logs and access card swipes remain strictly inside isolated RAW storage; curated utilisation views expose only anonymised hourly and daily floor occupancy ratios."),
        ("H1", f"SCHEDULE 4 - SPECIAL CONDITIONS & EXECUTION ({lease_num})"),
        ("BODY", f"SC-1. Primary Special Condition: {special_cond}"),
        ("BODY", f"SC-2. Secondary Special Condition: {extra_special}"),
        ("BODY", f"SC-3. Cure & Abatement Summary: Monetary cure window is {cure_money_days} days; non-monetary cure window is {cure_other_days} days; after-hours HVAC is {curr} {ah_hvac_rate}.00/hour."),
        ("BODY", f"EXECUTION: Executed as a synthetic portfolio demonstration lease for {lease_num} ({premises_str}) on {fmt_start} between {landlord} and {tenant}."),
        ("KV", f"Executed for Landlord: {landlord} | Authorised Representative (Synthetic)"),
        ("KV", f"Executed for Tenant: {tenant} | Authorised Representative (Synthetic)"),
    ]

    # Add optional detailed annexures (Pages 21..25) so PDFs span 20 to 25 pages distinctly
    extra_annexures = [
        (
            "ANNEXURE A - ACOUSTIC, ACCESS & WORKPLACE ZONING MATRIX",
            [
                f"A.1 Quiet Focus Zone (Level {floor_num} North): {total_desks - bookable_desks} enclosed pods and quiet desks with NC-35 acoustic ceiling baffles and frosted glazing.",
                f"A.2 Agile Collaborative Zone (Level {floor_num} Central): {bookable_desks} height-adjustable ergonomic workstations wired with USB-C docks and PoE under-desk IR presence sensors.",
                f"A.3 Client Briefing Suite: Sound-insulated boardroom seating 18 participants with integrated dual-screen video conferencing and catering pantry access.",
                f"A.4 Security Access Segregation: Level {floor_num} lift lobby doors unlock strictly via encrypted mobile/card credentials registered to {tenant}.",
            ],
        ),
        (
            "ANNEXURE B - SUSTAINABILITY, ENERGY SUB-METERING & GREEN LEASE PLAN",
            [
                f"B.1 NABERS Commitment: Landlord and Tenant jointly target a minimum {nabers_target}-Star NABERS Energy rating and 4.5-Star NABERS Water rating across {bldg}.",
                f"B.2 Sub-Metering Telemetry: Level {floor_num} electrical lighting and power sub-meters stream 15-minute kWh intervals to identify after-hours phantom load.",
                f"B.3 Waste Diversion: Separate organic, paper, co-mingled recycling, and e-waste bins are weighed monthly with diversion reports shared quarterly.",
                f"B.4 Fit-Out Materials: Any new carpets, paints, and adhesives installed during the {term_years}-year Term must meet low-VOC green certification standards.",
            ],
        ),
        (
            "ANNEXURE C - HANDOVER CONDITION & MAKE-GOOD BASELINE CHECKLIST",
            [
                f"C.1 Ceiling & Lighting Grid: All LED troffers on Level {floor_num} tested at minimum 400 lux at desk height with daylight-harvesting dimming calibrated.",
                f"C.2 Flooring & Carpet Tiles: Commercial heavy-duty modular carpet tiles newly installed across {nla_sqm:,} sqm with 10-year wear warranty.",
                f"C.3 Fire & Life Safety: Wet-pipe sprinklers, smoke detectors, EWIS speakers, and illuminated exit signs certified for {total_desks} occupants.",
                f"C.4 Make-Good Cap Confirmation: Election to pay {curr} {make_good_cash:,}.00 cash settlement under Clause 15.2 satisfies all obligations in this Annexure C.",
            ],
        ),
        (
            "ANNEXURE D - PARKING, END-OF-TRIP & COURIER LOGISTICS PROTOCOL",
            [
                f"D.1 Allocated Parking Bays: {parking_bays} bays assigned on Basement Level B2 (Bays P-{floor_num}01 to P-{floor_num}{parking_bays:02d}), including EV charging readiness.",
                f"D.2 End-of-Trip Facilities: Access to showers, heated towel rails, drying cupboards, and secure bike racks included without extra licence fee.",
                f"D.3 Loading Dock Bookings: Bulk deliveries exceeding 100 kg must book a 30-minute dock slot via the {bldg} concierge system 24 hours ahead.",
                f"D.4 Goods Lift Protection: Protective wall blankets must be hung whenever moving furniture or server cabinets to Level {floor_num}.",
            ],
        ),
        (
            "ANNEXURE E - DATA GOVERNANCE, AUDIT LOGS & PORTFOLIO METADATA",
            [
                f"E.1 Portfolio Reference Mapping: Source code {prop_code} maps to {bldg}, Level {floor_num} ({suite_code}) for financial rent-per-bookable-desk reporting.",
                f"E.2 Financial Summary Reference: Monthly Base Rent {curr} {monthly_rent:,}, Annual Rent {curr} {annual_rent:,}, Outgoings {curr} {outgoings_est_pa:,}/yr.",
                f"E.3 Risk & Continuity Metrics: Bank Guarantee {curr} {bank_guarantee_amt:,}, Break Window Day {break_notice_days}, Insurance {curr} {insurance_m}M.",
                f"E.4 Verification Stamp: Unique synthetic portfolio document {index:03d} of batch for testing large-scale PDF parsing, chunking, and semantic search.",
            ],
        ),
    ]

    needed_extra = max(0, target_pages - 20)
    for title_txt, paras in extra_annexures[:needed_extra]:
        blocks.append(("PAGEBREAK", ""))
        blocks.append(("H1", title_txt))
        for p in paras:
            blocks.append(("BODY", p))

    meta = {
        "file_name": f"lease_{lease_num.lower()}_{city.lower()}_L{floor_num}.pdf",
        "lease_number": lease_num,
        "document_version": "1",
        "uploaded_at": "2026-12-22",
        "source_folder": "/incoming/bulk_leases/",
    }
    return lease_num, premises_str, meta["file_name"], blocks, meta


def generate_batch(out_dir: Path, start_idx: int, count: int) -> None:
    out_dir.mkdir(parents=True, exist_ok=True)
    manifest_rows: list[dict[str, str]] = []
    page_counts: list[int] = []

    for idx in range(start_idx, start_idx + count):
        lease_num, premises_str, fname, blocks, meta = _build_lease_blocks(idx)
        pdf_path = out_dir / fname
        pages = _render_multipage_pdf(blocks, pdf_path, lease_num, premises_str)
        page_counts.append(pages)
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
        f"GENERATED_OK count={len(manifest_rows)} dir={out_dir} "
        f"pages_min={min(page_counts)} pages_max={max(page_counts)} total_pages={sum(page_counts)}"
    )


def main() -> None:
    parser = argparse.ArgumentParser(description="Generate synthetic 20-25 page lease PDFs.")
    parser.add_argument("--out-dir", default=r"sample_data\bulk_leases", help="Output folder for PDFs")
    parser.add_argument("--start", type=int, default=1, help="Starting lease index (1 => LEASE-6001)")
    parser.add_argument("--count", type=int, default=50, help="Number of PDFs to generate")
    args = parser.parse_args()
    generate_batch(Path(args.out_dir), args.start, args.count)


if __name__ == "__main__":
    main()
