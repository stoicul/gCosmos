export function BrandLogo({ size = 28 }: { size?: number }) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 256 256"
      aria-label="gCosmos"
      style={{ flexShrink: 0 }}
    >
      <defs>
        <radialGradient id="gcosmosCore" cx="46%" cy="40%" r="62%">
          <stop offset="0%" stopColor="#3B234A" />
          <stop offset="55%" stopColor="#1E1B38" />
          <stop offset="100%" stopColor="#121726" />
        </radialGradient>
        <linearGradient id="gcosmosRingFront" x1="0%" y1="0%" x2="100%" y2="0%">
          <stop offset="0%" stopColor="#FB923C" />
          <stop offset="55%" stopColor="#F97316" />
          <stop offset="100%" stopColor="#A855F7" />
        </linearGradient>
        <linearGradient id="gcosmosRingBack" x1="0%" y1="0%" x2="100%" y2="0%">
          <stop offset="0%" stopColor="#FB923C" stopOpacity="0.38" />
          <stop offset="100%" stopColor="#A855F7" stopOpacity="0.38" />
        </linearGradient>
      </defs>
      <rect
        x="16"
        y="16"
        width="224"
        height="224"
        rx="52"
        fill="#121726"
        stroke="#F97316"
        strokeOpacity="0.86"
        strokeWidth="6"
      />
      {/* Back arc of horizontal equatorial disc (0 deg) */}
      <path
        d="M 26 134 A 102 30 0 0 1 230 134"
        fill="none"
        stroke="url(#gcosmosRingBack)"
        strokeWidth="10"
        strokeLinecap="round"
      />
      <circle
        cx="128"
        cy="126"
        r="56"
        fill="url(#gcosmosCore)"
        stroke="#FB923C"
        strokeWidth="4"
      />
      <text
        x="128"
        y="143"
        textAnchor="middle"
        fontFamily="Inter, Segoe UI, system-ui, sans-serif"
        fontWeight="800"
        fontSize="82"
        fill="#FFF7ED"
      >
        g
      </text>
      {/* Front equatorial arc */}
      <path
        d="M 26 134 A 102 30 0 0 0 230 134"
        fill="none"
        stroke="url(#gcosmosRingFront)"
        strokeWidth="12"
        strokeLinecap="round"
      />
      <circle cx="228" cy="134" r="11" fill="#A855F7" stroke="#121726" strokeWidth="3" />
      <circle cx="28" cy="134" r="8" fill="#FB923C" stroke="#121726" strokeWidth="2.5" />
    </svg>
  );
}
