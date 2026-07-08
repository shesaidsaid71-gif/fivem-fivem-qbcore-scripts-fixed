// srp_inventory - components/WeightBar.tsx
// Horizontal capacity bar. Fills proportionally to current/max weight and
// turns amber past 75% and red past 90% to warn the player they're near the cap.

interface WeightBarProps {
  weight: number;
  maxWeight: number;
}

function fmtKg(grams: number): string {
  return (grams / 1000).toFixed(1);
}

export default function WeightBar({ weight, maxWeight }: WeightBarProps) {
  const ratio = maxWeight > 0 ? Math.min(weight / maxWeight, 1) : 0;
  const pct = Math.round(ratio * 100);

  // Threshold-based colour state.
  let tone = 'ok';
  if (ratio >= 0.9) tone = 'danger';
  else if (ratio >= 0.75) tone = 'warn';

  return (
    <div className="srp-weight">
      <div className="srp-weight-labels">
        <span>Weight</span>
        <span>
          {fmtKg(weight)} / {fmtKg(maxWeight)} kg
        </span>
      </div>
      <div className="srp-weight-track">
        <div className={`srp-weight-fill srp-weight-${tone}`} style={{ width: `${pct}%` }} />
      </div>
    </div>
  );
}
