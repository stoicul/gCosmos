import React, { useId } from "react";

interface BrandLogoProps {
  size?: number;
  withCard?: boolean;
  className?: string;
}

export const BrandLogo: React.FC<BrandLogoProps> = ({
  size = 28,
  withCard = false,
  className,
}) => {
  const uid = useId().replace(/:/g, "");
  const gradId = `gcosmos-core-${uid}`;

  const ringRx = withCard ? 38 : 44;
  const ringRy = withCard ? 14 : 17;
  const ringStrokeWidth = withCard ? 4.5 : 5.5;
  const coreRadius = withCard ? 22 : 27;
  const coreStrokeWidth = withCard ? 5 : 6.2;
  const innerScale = withCard ? 1 : 1.2;

  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 100 100"
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      className={className}
      aria-label="gCosmos"
      style={{ flexShrink: 0, display: "block" }}
    >
      <defs>
        <radialGradient id={gradId} cx="50%" cy="45%" r="55%">
          <stop offset="0%" stopColor="#5C2410" />
          <stop offset="100%" stopColor="#141A29" />
        </radialGradient>
      </defs>

      {withCard && (
        <rect
          x={6}
          y={6}
          width={88}
          height={88}
          rx={22}
          fill="#121726"
          stroke="#EA580C"
          strokeOpacity={0.82}
          strokeWidth={2}
        />
      )}

      <ellipse
        cx={50}
        cy={50}
        rx={ringRx}
        ry={ringRy}
        stroke="#FBBF24"
        strokeWidth={ringStrokeWidth}
      />

      <circle
        cx={50}
        cy={50}
        r={coreRadius}
        fill={`url(#${gradId})`}
        stroke="#EA580C"
        strokeWidth={coreStrokeWidth}
      />

      <g transform={`translate(50 50) scale(${innerScale}) translate(-50 -50)`}>
        <path
          d="M 55.5 38.2 L 55.5 54.4 C 55.5 59.8, 51.8 63.4, 46.2 63.4 C 43.3 63.4, 41.0 62.6, 39.3 61.3 L 40.9 58.2 C 42.3 59.2, 44.1 59.8, 46.2 59.8 C 49.7 59.8, 51.7 57.7, 51.7 54.2 L 51.7 53.6 C 50.3 54.7, 48.4 55.3, 46.2 55.3 C 41.2 55.3, 37.5 51.5, 37.5 46.5 C 37.5 41.5, 41.2 37.7, 46.2 37.7 C 48.4 37.7, 50.3 38.3, 51.7 39.4 L 51.7 38.2 Z M 46.4 41.5 C 49.22 41.5, 51.5 43.74, 51.5 46.5 C 51.5 49.26, 49.22 51.5, 46.4 51.5 C 43.58 51.5, 41.3 49.26, 41.3 46.5 C 41.3 43.74, 43.58 41.5, 46.4 41.5 Z"
          fill="#F0F9FF"
          fillRule="evenodd"
        />
        <circle cx={59.6} cy={40.8} r={4.4} fill="#FBBF24" fillOpacity={0.22} />
        <circle cx={59.6} cy={40.8} r={2.5} fill="#FBBF24" />
      </g>
    </svg>
  );
};
