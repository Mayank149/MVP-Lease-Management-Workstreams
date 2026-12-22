export function ArchitecturalBackdrop() {
  return (
    <div
      aria-hidden="true"
      className="pointer-events-none select-none absolute inset-0 z-0 overflow-hidden"
    >
      {/* Soft architectural sky gradient & ambient glow */}
      <div
        className="
          absolute inset-0
          bg-gradient-to-b from-sky-100/55 via-slate-50/40 to-sky-100/45
        "
      />
      <div
        className="
          absolute -top-24 right-[6%] w-[560px] h-[560px] rounded-full
          bg-gradient-to-br from-sky-300/30 via-brand-100/25 to-transparent
          blur-3xl
        "
      />
      <div
        className="
          absolute top-[22%] -left-24 w-[440px] h-[440px] rounded-full
          bg-gradient-to-tr from-slate-300/30 via-sky-200/20 to-transparent
          blur-3xl
        "
      />

      {/* Subtle architectural drafting grid */}
      <div
        className="absolute inset-0 opacity-50"
        style={{
          backgroundImage:
            "radial-gradient(circle at 1px 1px, rgba(100, 116, 139, 0.28) 1px, transparent 0)",
          backgroundSize: "28px 28px",
          maskImage:
            "radial-gradient(ellipse 80% 70% at 50% 42%, rgba(0,0,0,0.85) 0%, transparent 100%)",
          WebkitMaskImage:
            "radial-gradient(ellipse 80% 70% at 50% 42%, rgba(0,0,0,0.85) 0%, transparent 100%)",
        }}
      />

      {/* Minimalist Architectural Skyline (anchored above the Composer bar) */}
      <svg
        viewBox="0 0 1440 640"
        preserveAspectRatio="xMidYMax slice"
        className="absolute inset-x-0 bottom-[72px] w-full h-[78%] min-h-[420px] max-h-[760px]"
        fill="none"
        xmlns="http://www.w3.org/2000/svg"
      >
        <defs>
          {/* Left & accent glass tower washes */}
          <linearGradient id="glassLit" x1="0" y1="0" x2="0" y2="1">
            <stop offset="0%" stopColor="#7DD3FC" stopOpacity="0.44" />
            <stop offset="55%" stopColor="#BAE6FD" stopOpacity="0.30" />
            <stop offset="100%" stopColor="#E0F2FE" stopOpacity="0.14" />
          </linearGradient>

          <linearGradient id="glassShade" x1="0" y1="0" x2="1" y2="1">
            <stop offset="0%" stopColor="#38BDF8" stopOpacity="0.36" />
            <stop offset="60%" stopColor="#94A3B8" stopOpacity="0.28" />
            <stop offset="100%" stopColor="#CBD5E1" stopOpacity="0.14" />
          </linearGradient>

          {/* Cool architectural concrete / slate towers */}
          <linearGradient id="slateLit" x1="0" y1="0" x2="0" y2="1">
            <stop offset="0%" stopColor="#94A3B8" stopOpacity="0.34" />
            <stop offset="65%" stopColor="#CBD5E1" stopOpacity="0.24" />
            <stop offset="100%" stopColor="#E2E8F0" stopOpacity="0.10" />
          </linearGradient>

          <linearGradient id="slateFar" x1="0" y1="0" x2="0" y2="1">
            <stop offset="0%" stopColor="#CBD5E1" stopOpacity="0.45" />
            <stop offset="80%" stopColor="#E2E8F0" stopOpacity="0.22" />
            <stop offset="100%" stopColor="#F1F5F9" stopOpacity="0.06" />
          </linearGradient>

          {/* Crisp vertical fading outlines */}
          <linearGradient id="skyStroke" x1="0" y1="0" x2="0" y2="1">
            <stop offset="0%" stopColor="#0284C7" stopOpacity="0.58" />
            <stop offset="70%" stopColor="#0369A1" stopOpacity="0.36" />
            <stop offset="100%" stopColor="#64748B" stopOpacity="0.15" />
          </linearGradient>

          <linearGradient id="slateStroke" x1="0" y1="0" x2="0" y2="1">
            <stop offset="0%" stopColor="#475569" stopOpacity="0.44" />
            <stop offset="75%" stopColor="#64748B" stopOpacity="0.28" />
            <stop offset="100%" stopColor="#94A3B8" stopOpacity="0.12" />
          </linearGradient>

          <linearGradient id="horizonVeil" x1="0" y1="0" x2="0" y2="1">
            <stop offset="0%" stopColor="#F8FAFC" stopOpacity="0" />
            <stop offset="100%" stopColor="#F8FAFC" stopOpacity="0.55" />
          </linearGradient>
        </defs>

        {/* LAYER 1: Distant Skyline Silhouettes */}
        <g>
          <rect
            x="24"
            y="290"
            width="78"
            height="350"
            rx="2"
            fill="url(#slateFar)"
            stroke="#94A3B8"
            strokeOpacity="0.28"
            strokeWidth="1"
          />
          <rect
            x="176"
            y="215"
            width="96"
            height="425"
            rx="2"
            fill="url(#slateFar)"
            stroke="#94A3B8"
            strokeOpacity="0.30"
            strokeWidth="1"
          />
          <path
            d="M342 640V320L416 286V640H342Z"
            fill="url(#slateFar)"
            stroke="#94A3B8"
            strokeOpacity="0.26"
            strokeWidth="1"
          />
          <rect
            x="458"
            y="430"
            width="104"
            height="210"
            rx="2"
            fill="url(#slateFar)"
            stroke="#94A3B8"
            strokeOpacity="0.22"
            strokeWidth="1"
          />
          <rect
            x="874"
            y="410"
            width="110"
            height="230"
            rx="2"
            fill="url(#slateFar)"
            stroke="#94A3B8"
            strokeOpacity="0.24"
            strokeWidth="1"
          />
          <path
            d="M998 640V235L1086 205V640H998Z"
            fill="url(#slateFar)"
            stroke="#94A3B8"
            strokeOpacity="0.30"
            strokeWidth="1"
          />
        </g>

        {/* LAYER 2: Left Minimalist Tower Cluster (3D Two-Tone Architectural Volume) */}
        <g>
          {/* Main Left Slanted Tower */}
          <path
            d="M46 640V145L124 114V640H46Z"
            fill="url(#glassLit)"
            stroke="url(#skyStroke)"
            strokeWidth="1.5"
          />
          {/* Sun-shaded side facet */}
          <path
            d="M124 114L168 134V640H124V114Z"
            fill="url(#glassShade)"
            stroke="url(#skyStroke)"
            strokeWidth="1.35"
          />
          {/* Crisp crown antenna */}
          <line
            x1="124"
            y1="114"
            x2="124"
            y2="72"
            stroke="#0284C7"
            strokeOpacity="0.45"
            strokeWidth="1.4"
          />

          {/* Horizontal floor mullions */}
          <g stroke="#0369A1" strokeOpacity="0.24" strokeWidth="0.9">
            <line x1="52" y1="168" x2="120" y2="148" />
            <line x1="52" y1="202" x2="120" y2="182" />
            <line x1="52" y1="236" x2="120" y2="216" />
            <line x1="52" y1="270" x2="120" y2="250" />
            <line x1="52" y1="304" x2="120" y2="284" />
            <line x1="52" y1="338" x2="120" y2="318" />
            <line x1="52" y1="372" x2="120" y2="352" />
            <line x1="52" y1="406" x2="120" y2="386" />
            <line x1="52" y1="440" x2="120" y2="420" />
          </g>
          {/* Vertical mullions */}
          <g stroke="#0284C7" strokeOpacity="0.22" strokeWidth="0.9">
            <line x1="72" y1="135" x2="72" y2="590" />
            <line x1="98" y1="125" x2="98" y2="590" />
            <line x1="146" y1="125" x2="146" y2="590" />
          </g>

          {/* Left Mid-Rise Stepped Building */}
          <rect
            x="184"
            y="296"
            width="98"
            height="344"
            rx="1.5"
            fill="url(#slateLit)"
            stroke="url(#slateStroke)"
            strokeWidth="1.35"
          />
          <rect
            x="282"
            y="314"
            width="38"
            height="326"
            fill="#94A3B8"
            fillOpacity="0.24"
            stroke="url(#slateStroke)"
            strokeWidth="1.2"
          />
          <rect
            x="198"
            y="280"
            width="56"
            height="16"
            fill="#BAE6FD"
            fillOpacity="0.45"
            stroke="url(#skyStroke)"
            strokeWidth="1.15"
          />
          {/* Minimalist vertical fins */}
          <g stroke="#475569" strokeOpacity="0.22" strokeWidth="0.95">
            <line x1="204" y1="312" x2="204" y2="610" />
            <line x1="224" y1="312" x2="224" y2="610" />
            <line x1="244" y1="312" x2="244" y2="610" />
            <line x1="264" y1="312" x2="264" y2="610" />
          </g>

          {/* Low Commercial Annex */}
          <rect
            x="320"
            y="452"
            width="112"
            height="188"
            fill="url(#slateLit)"
            stroke="url(#slateStroke)"
            strokeWidth="1.2"
          />
          <line
            x1="330"
            y1="478"
            x2="422"
            y2="478"
            stroke="#0284C7"
            strokeOpacity="0.34"
            strokeWidth="1.2"
          />
        </g>

        {/* LAYER 3: Right Hero Signature Landmark (Twin-Faceted Minimalist Glass Towers) */}
        <g>
          {/* Left Stepped Wing */}
          <path
            d="M1078 640V212L1154 182V640H1078Z"
            fill="url(#slateLit)"
            stroke="url(#slateStroke)"
            strokeWidth="1.35"
          />
          <g stroke="#475569" strokeOpacity="0.22" strokeWidth="0.9">
            <line x1="1086" y1="238" x2="1146" y2="218" />
            <line x1="1086" y1="272" x2="1146" y2="252" />
            <line x1="1086" y1="306" x2="1146" y2="286" />
            <line x1="1086" y1="340" x2="1146" y2="320" />
            <line x1="1086" y1="374" x2="1146" y2="354" />
            <line x1="1086" y1="408" x2="1146" y2="388" />
          </g>

          {/* Main Hero Skyscraper (Left Lit Face + Right Angled Facet) */}
          <path
            d="M1154 640V92L1264 52V640H1154Z"
            fill="url(#glassLit)"
            stroke="url(#skyStroke)"
            strokeWidth="1.65"
          />
          <path
            d="M1264 52L1324 88V640H1264V52Z"
            fill="url(#glassShade)"
            stroke="url(#skyStroke)"
            strokeWidth="1.5"
          />

          {/* Architectural Spire */}
          <line
            x1="1264"
            y1="52"
            x2="1264"
            y2="10"
            stroke="#0284C7"
            strokeOpacity="0.55"
            strokeWidth="1.6"
          />
          <circle
            cx="1264"
            cy="10"
            r="2.5"
            fill="#0EA5E9"
            fillOpacity="0.65"
          />

          {/* Curtain Wall Vertical Ribs */}
          <g stroke="#0284C7" strokeOpacity="0.26" strokeWidth="0.95">
            <line x1="1180" y1="83" x2="1180" y2="610" />
            <line x1="1208" y1="73" x2="1208" y2="610" />
            <line x1="1236" y1="63" x2="1236" y2="610" />
            <line x1="1284" y1="65" x2="1284" y2="610" />
            <line x1="1304" y1="76" x2="1304" y2="610" />
          </g>

          {/* Diagonal Structural Floor Lines */}
          <g stroke="#0369A1" strokeOpacity="0.22" strokeWidth="0.85">
            <line x1="1158" y1="126" x2="1260" y2="92" />
            <line x1="1158" y1="162" x2="1260" y2="128" />
            <line x1="1158" y1="198" x2="1260" y2="164" />
            <line x1="1158" y1="234" x2="1260" y2="200" />
            <line x1="1158" y1="270" x2="1260" y2="236" />
            <line x1="1158" y1="306" x2="1260" y2="272" />
            <line x1="1158" y1="342" x2="1260" y2="308" />
            <line x1="1158" y1="378" x2="1260" y2="344" />
            <line x1="1158" y1="414" x2="1260" y2="380" />
            <line x1="1158" y1="450" x2="1260" y2="416" />
          </g>

          {/* Crisp Right Commercial Tower */}
          <rect
            x="1324"
            y="246"
            width="92"
            height="394"
            fill="url(#slateLit)"
            stroke="url(#slateStroke)"
            strokeWidth="1.35"
          />
          <rect
            x="1340"
            y="228"
            width="48"
            height="18"
            fill="#BAE6FD"
            fillOpacity="0.38"
            stroke="url(#skyStroke)"
            strokeWidth="1.1"
          />
          <g stroke="#475569" strokeOpacity="0.22" strokeWidth="0.9">
            <line x1="1344" y1="264" x2="1344" y2="610" />
            <line x1="1366" y1="264" x2="1366" y2="610" />
            <line x1="1388" y1="264" x2="1388" y2="610" />
          </g>

          {/* Minimalist Lit Glass Window Accents */}
          <g fill="#0284C7" fillOpacity="0.34">
            <rect x="1185" y="138" width="18" height="5" rx="1" />
            <rect x="1213" y="128" width="18" height="5" rx="1" />
            <rect x="1213" y="200" width="18" height="5" rx="1" />
            <rect x="1185" y="282" width="18" height="5" rx="1" />
            <rect x="1104" y="248" width="20" height="5" rx="1" />
            <rect x="77" y="182" width="16" height="5" rx="1" />
            <rect x="103" y="242" width="16" height="5" rx="1" />
            <rect x="209" y="338" width="12" height="5" rx="1" />
          </g>
        </g>

        {/* Ground Horizon & Subtle Soft Fade */}
        <line
          x1="0"
          y1="638"
          x2="1440"
          y2="638"
          stroke="#94A3B8"
          strokeOpacity="0.5"
          strokeWidth="1.25"
        />
        <rect x="0" y="545" width="1440" height="95" fill="url(#horizonVeil)" />
      </svg>
    </div>
  );
}
